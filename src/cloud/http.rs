//! All authentication is bound to fixed provider origins. Signed media URLs
//! always get a fresh handle, with no credentials, cookies or referer.
use super::{Key, Provider};
use crate::engine::Report;
use anyhow::{Context, Result, bail, ensure};
use curl::easy::{Easy, List};
use serde_json::Value;
use std::{
    net::{IpAddr, ToSocketAddrs},
    time::{Duration, Instant},
};

const ACE: &str = "https://api.acemusic.ai/v1/tasks";
const GOOGLE: &str = "https://generativelanguage.googleapis.com/v1beta";
const ELEVEN: &str = "https://api.elevenlabs.io/v1";
const ROUTER: &str = "https://openrouter.ai/api/v1";
const MIB: usize = 1024 * 1024;

#[derive(Clone, Copy)]
pub(super) enum Endpoint<'a> {
    Test(Provider),
    AceStart(&'a str),
    AceTask(&'a str),
    Google(Option<&'a str>),
    Eleven,
    RouterModels,
    Chat,
    Audio(&'a str),
}

pub(super) fn valid_id(s: &str) -> bool {
    !s.is_empty()
        && s.len() <= 256
        && s.bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_'))
}

impl Endpoint<'_> {
    fn target(self) -> Result<(String, Option<Provider>)> {
        use Endpoint::*;
        let (url, provider) = match self {
            Test(Provider::Ace) => (format!("{ACE}?limit=1"), Provider::Ace),
            Test(Provider::Lyria) => (format!("{GOOGLE}/models/lyria-4"), Provider::Lyria),
            Test(Provider::Elevenlabs) => {
                (format!("{ELEVEN}/user/subscription"), Provider::Elevenlabs)
            }
            Test(Provider::Openrouter) => (format!("{ROUTER}/key"), Provider::Openrouter),
            Chat => (format!("{ROUTER}/chat/completions"), Provider::Openrouter),
            RouterModels => return Ok((format!("{ROUTER}/models"), None)),
            Test(Provider::Hermes) => bail!("Use the Agent DJ connection check."),
            AceStart(nonce) => {
                ensure!(valid_id(nonce), "Invalid request identifier.");
                (ACE.to_owned(), Provider::Ace)
            }
            AceTask(id) => {
                ensure!(valid_id(id), "Invalid ACE task identifier.");
                (format!("{ACE}/{id}"), Provider::Ace)
            }
            Google(None) => (format!("{GOOGLE}/interactions"), Provider::Lyria),
            Google(Some(id)) => {
                ensure!(valid_id(id), "Invalid Google interaction identifier.");
                (format!("{GOOGLE}/interactions/{id}"), Provider::Lyria)
            }
            Eleven => (
                format!("{ELEVEN}/music?output_format=auto"),
                Provider::Elevenlabs,
            ),
            Audio(url) => return Ok((url.to_owned(), None)),
        };
        Ok((url, Some(provider)))
    }

    fn limit(self) -> usize {
        match self {
            Self::Google(_) => 160 * MIB,
            Self::RouterModels => 8 * MIB,
            Self::Audio(_) | Self::Eleven => 192 * MIB,
            _ => 2 * MIB,
        }
    }
}

pub(super) trait Transport {
    fn credits(&self) -> Option<f64> {
        None
    }
    fn request(
        &mut self,
        endpoint: Endpoint<'_>,
        body: Option<&Value>,
        report: &mut Report<'_>,
    ) -> Result<Vec<u8>>;
    fn wait(&self, seconds: u64, report: &mut Report<'_>) -> Result<()> {
        for _ in 0..seconds * 4 {
            report("", 0.)?;
            std::thread::sleep(Duration::from_millis(250));
        }
        Ok(())
    }
}

pub(super) struct Https {
    pub provider: Provider,
    pub key: Option<Key>,
    pub credits: std::cell::Cell<Option<f64>>,
}

pub(super) fn probe(provider: Provider, key: Key) -> Result<Value> {
    let mut http = Https {
        provider,
        key: Some(key),
        credits: Default::default(),
    };
    let bytes = http.request(Endpoint::Test(provider), None, &mut |_, _| Ok(()))?;
    let v: Value = serde_json::from_slice(&bytes)
        .ok()
        .context("The service returned an unexpected response.")?;
    ensure!(
        v.is_object() && v.get("error").is_none(),
        "The service did not confirm this key."
    );
    Ok(super::usage::quota(provider, &v))
}

fn public(ip: IpAddr) -> bool {
    match ip.to_canonical() {
        IpAddr::V4(ip) => {
            let [a, b, ..] = ip.octets();
            !ip.is_loopback()
                && !ip.is_link_local()
                && !ip.is_private()
                && !ip.is_documentation()
                && a != 0
                && a < 224
                && !(a == 100 && (64..=127).contains(&b))
                && !(a == 198 && (18..=19).contains(&b))
                && !(a == 192 && b == 0)
        }
        IpAddr::V6(ip) => {
            ip.segments()[0] & 0xe000 == 0x2000
                && ip.segments()[..2] != [0x2001, 0xdb8]
                && ip.segments()[0] != 0x2002
        }
    }
}

fn download_host(url: &str) -> Result<&str> {
    const INVALID: &str = "The provider returned an invalid audio download address.";
    ensure!(url.len() < 16384 && !url.contains('\\'), "{INVALID}");
    let host = url
        .strip_prefix("https://")
        .and_then(|s| s.split_once('/'))
        .map(|a| a.0)
        .context(INVALID)?;
    ensure!(
        host.contains('.')
            && host.len() <= 253
            && host.split('.').all(|part| !part.is_empty()
                && part.len() <= 63
                && part.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'-'))
            && host
                .rsplit('.')
                .next()
                .is_some_and(|s| s.bytes().any(|b| b.is_ascii_alphabetic())),
        "{INVALID}"
    );
    Ok(host)
}

fn pin_download(handle: &mut Easy, url: &str) -> Result<()> {
    let host = download_host(url)?;
    let mut ips: Vec<_> = (host, 443)
        .to_socket_addrs()
        .ok()
        .into_iter()
        .flatten()
        .map(|addr| addr.ip())
        .filter(|ip| public(*ip))
        .map(|ip| match ip {
            IpAddr::V4(ip) => ip.to_string(),
            IpAddr::V6(ip) => format!("[{ip}]"),
        })
        .collect();
    ensure!(
        !ips.is_empty(),
        "Could not resolve a public audio download address."
    );
    ips.truncate(12);
    let mut dns = List::new();
    dns.append(&format!("{host}:443:{}", ips.join(",")))?;
    handle.resolve(dns)?;
    Ok(())
}

fn check_response(status: u32, bytes: &[u8], target: Endpoint<'_>) -> Result<()> {
    if (200..300).contains(&status) {
        return Ok(());
    }
    // Never relay the server response, which could contain keys, signed
    // downloads, uploaded media, a prompt, or personal account information.
    let body = if bytes.len() < 65536 {
        serde_json::from_slice::<Value>(bytes).unwrap_or_default()
    } else {
        Value::Null
    };
    let code = body["error"]["code"]
        .as_str()
        .or_else(|| body["detail"]["status"].as_str())
        .or_else(|| body["error"]["details"][0]["reason"].as_str())
        .or_else(|| body["error"]["type"].as_str())
        .unwrap_or("");
    match (status, code) {
        (_, "API_KEY_INVALID" | "API_KEY_EXPIRED" | "invalid_api_key" | "unauthorized") => {
            bail!("The provider rejected this API key. Replace it under Settings → Cloud.")
        }
        (400 | 422, _) if matches!(target, Endpoint::Test(_)) => bail!(
            "The provider rejected the connection check. Verify this service's API key in Settings → Cloud."
        ),
        (400 | 422, _) if matches!(target, Endpoint::Chat) => bail!(
            "OpenRouter rejected the text request. Check the model ID, permissions and prompt length."
        ),
        (_, "prohibited_content" | "content_policy_violation") => bail!(
            "The provider declined this content. Review the prompt and use a purely instrumental reference."
        ),
        (401 | 403, "missing_permissions" | "permission_denied")
            if matches!(target, Endpoint::Test(Provider::Elevenlabs)) =>
        {
            bail!(
                "This check needs User read permission. A music-only ElevenLabs key can still generate."
            )
        }
        (401 | 403, _) => bail!(
            "Access denied. Check your API key, model permissions and billing in Settings → Cloud."
        ),
        (402, _) => bail!("The provider requires a paid plan or more credits."),
        (429, _) => bail!("Provider limit reached. Check credits or wait before retrying."),
        (400 | 422, _) => bail!(
            "The provider rejected the request. Check lyrics, duration, style and reference requirements."
        ),
        (404 | 410, _) => {
            bail!("Model or saved cloud result unavailable. Check your provider account.")
        }
        (413, _) => bail!("The provider could not accept a request this large."),
        (500..=599, _) => bail!(
            "Provider temporarily unavailable (HTTP {status}). Check your account before retrying."
        ),
        _ => bail!("Cloud request failed (HTTP {status})."),
    }
}

impl Https {
    fn send(
        &self,
        endpoint: Endpoint<'_>,
        body: Option<&Value>,
        report: &mut Report<'_>,
    ) -> Result<(Vec<u8>, Option<String>)> {
        let (url, provider) = endpoint.target()?;
        let mut handle = Easy::new();
        handle.proxy("")?;
        handle.follow_location(false)?;
        handle.signal(false)?;
        handle.connect_timeout(Duration::from_secs(12))?;
        let seconds = match endpoint {
            Endpoint::Test(_) | Endpoint::RouterModels => 18,
            Endpoint::Chat => 150,
            Endpoint::AceTask(_) | Endpoint::AceStart(_) => 45,
            Endpoint::Audio(_) => 300,
            _ => 900,
        };
        handle.timeout(Duration::from_secs(seconds))?;
        handle.useragent(concat!("Gen-Tracks/", env!("CARGO_PKG_VERSION")))?;
        handle.progress(true)?;
        let mut headers = List::new();
        if let Some(p) = provider {
            ensure!(p == self.provider, "Incorrect provider for this request.");
            let v = self.key.as_ref().context("Missing API key.")?.value()?;
            match p {
                Provider::Ace => {
                    headers.append(&format!("Authorization: Bearer {v}"))?;
                    if let Endpoint::AceStart(nonce) = endpoint {
                        headers.append(&format!("Idempotency-Key: {nonce}"))?;
                    }
                }
                Provider::Lyria => {
                    headers.append(&format!("x-goog-api-key: {v}"))?;
                    if matches!(endpoint, Endpoint::Google(_)) {
                        headers.append("Api-Revision: 2026-05-20")?;
                    }
                }
                Provider::Openrouter => {
                    headers.append(&format!("Authorization: Bearer {v}"))?;
                    headers.append("X-OpenRouter-Title: Gen Tracks")?;
                }
                Provider::Elevenlabs => headers.append(&format!("xi-api-key: {v}"))?,
                Provider::Hermes => bail!("Agent DJ uses an SSH connection."),
            }
        } else {
            ensure!(body.is_none(), "Refusing to send data to a media server.");
            if matches!(endpoint, Endpoint::Audio(_)) {
                pin_download(&mut handle, &url)?;
            }
        }
        if let Some(data) = body {
            headers.append("Content-Type: application/json")?;
            handle.post(true)?;
            handle.post_fields_copy(&serde_json::to_vec(data)?)?;
        }
        handle.http_headers(headers)?;
        handle.url(&url).ok().context("Invalid provider address.")?;
        let mut bytes = Vec::new();
        let mut overflow = false;
        let mut canceled = None;
        let mut last = Instant::now();
        let limit = endpoint.limit();
        report("", 0.)?;
        let result = {
            let mut transfer = handle.transfer();
            if matches!(endpoint, Endpoint::Eleven) {
                transfer.header_function(|line| {
                    if let Ok(s) = std::str::from_utf8(line)
                        && let Some((k, v)) = s.split_once(':')
                        && k.eq_ignore_ascii_case("character-cost")
                    {
                        self.credits.set(
                            v.trim()
                                .parse::<f64>()
                                .ok()
                                .filter(|v| (0.0..=1e12).contains(v)),
                        );
                    }
                    true
                })?;
            }
            transfer.write_function(|data| {
                if bytes.len() + data.len() > limit {
                    overflow = true;
                    return Ok(0);
                }
                bytes.extend_from_slice(data);
                Ok(data.len())
            })?;
            transfer.progress_function(|total, done, _, _| {
                if last.elapsed() >= Duration::from_millis(250) {
                    last = Instant::now();
                    let update = if total > 0. && done > 0. && limit > 2 * MIB {
                        report("download", 0.73 + 0.19 * (done / total).min(1.) as f32)
                    } else {
                        report("", 0.)
                    };
                    if let Err(err) = update {
                        canceled = Some(err);
                        return false;
                    }
                }
                true
            })?;
            transfer.perform()
        };
        if let Some(err) = canceled {
            return Err(err);
        }
        ensure!(!overflow, "The provider response was too large.");
        if let Err(e) = result {
            if e.is_operation_timedout() {
                bail!("Cloud request timed out. Check your provider account before retrying.")
            }
            bail!(
                "Could not complete a secure connection. Check your network and provider account before retrying."
            );
        }
        let status = handle.response_code()?;
        if (300..400).contains(&status) && matches!(endpoint, Endpoint::Audio(_)) {
            let redirect = handle
                .redirect_url()
                .ok()
                .flatten()
                .context("Missing download address.")?;
            return Ok((vec![], Some(redirect.to_owned())));
        }
        check_response(status, &bytes, endpoint)?;
        Ok((bytes, None))
    }
}

impl Transport for Https {
    fn credits(&self) -> Option<f64> {
        self.credits.get()
    }
    fn request(
        &mut self,
        endpoint: Endpoint<'_>,
        body: Option<&Value>,
        report: &mut Report<'_>,
    ) -> Result<Vec<u8>> {
        let (mut bytes, mut redirect) = self.send(endpoint, body, report)?;
        // Provider API redirects are never followed. Re-check the origin and
        // DNS for every hop of a signed, unauthenticated download.
        for _ in 0..4 {
            let Some(next) = redirect else {
                return Ok(bytes);
            };
            (bytes, redirect) = self.send(Endpoint::Audio(&next), None, report)?;
        }
        ensure!(redirect.is_none(), "Too many audio download redirects.");
        Ok(bytes)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn credentials_are_scoped_and_errors_do_not_echo_payloads() {
        let api = Https {
            provider: Provider::Lyria,
            key: Some(Key::fake("example-dummy")),
            credits: Default::default(),
        };
        assert!(
            api.send(Endpoint::Eleven, None, &mut |_, _| Ok(()))
                .is_err()
        );
        assert!(Endpoint::AceTask("x/../../evil").target().is_err());
        assert!(Endpoint::Google(Some("../x")).target().is_err());
        assert!(
            Endpoint::Audio("https://cdn.example.org/result?signature=x")
                .target()
                .unwrap()
                .1
                .is_none()
        );
        for status in [301, 400, 401, 402, 403, 404, 413, 429, 500] {
            let error = check_response(
                status,
                br#"{"error":{"message":"PRIVATE-SECRET"}}"#,
                Endpoint::Eleven,
            )
            .unwrap_err();
            assert!(!error.to_string().contains("PRIVATE"));
        }
    }
    #[test]
    fn media_requires_public_https() {
        for url in [
            "file:///a",
            "http://cdn.example.org/a",
            "https://user@x.com/a",
            "https://127.0.0.1/file",
            "https://example.org:1234/file",
            "https://example.org\\@bad/a",
        ] {
            assert!(download_host(url).is_err());
        }
        assert_eq!(
            download_host("https://cdn.example.org/music?id=1").unwrap(),
            "cdn.example.org"
        );
        for addr in [
            "127.0.0.1",
            "169.254.169.254",
            "10.0.0.1",
            "100.64.0.1",
            "::1",
            "::ffff:192.168.1.1",
            "fd00::a",
        ] {
            assert!(!public(addr.parse().unwrap()));
        }
    }
}
