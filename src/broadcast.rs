//! Broadcast workers receive one private JSON line, then only encoded media.
//! No stream key in argv, a database, a diagnostic, or the public status map.
//! Isolating publishers also lets a blocked TCP connection be stopped without
//! blocking playback, the renderer, or a healthy second destination.
use crate::config;
use anyhow::{Context, Result, bail, ensure};
use curl::easy::{Auth, Easy, HttpVersion, List, ReadError};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    ffi::{CString, c_char, c_int},
    io::{self, BufRead, IsTerminal, Read},
    path::Path,
    process::{Command, Stdio},
    time::{Duration, Instant},
};

const SERVICES: [&str; 3] = ["icecast", "youtube", "x"];

#[derive(Deserialize, Serialize, Default)]
#[serde(default)]
struct Account {
    service: String,
    endpoint: String,
    user: String,
    secret: String,
}

#[derive(Deserialize, Default)]
#[serde(default)]
struct Request {
    op: String,
    account: Account,
    remember: bool,
    station: String,
}

impl Account {
    fn validate(&self) -> Result<()> {
        ensure!(SERVICES.contains(&self.service.as_str()), "service");
        let ice = self.service == "icecast";
        let address = &self.endpoint;
        ensure!(
            address.len() <= 1024 && !address.contains(['?', '#', '\\', '@']),
            "address"
        );
        let uri: ureq::http::Uri = address.parse().ok().context("address")?;
        let scheme = uri.scheme_str().context("address")?;
        ensure!(
            if ice {
                matches!(scheme, "http" | "https")
            } else {
                matches!(scheme, "rtmp" | "rtmps")
            },
            "address"
        );
        let authority = uri.authority().context("address")?;
        ensure!(
            !authority.host().is_empty() && !authority.host().contains('%'),
            "address"
        );
        let suffix = authority
            .as_str()
            .strip_prefix(authority.host())
            .context("address")?;
        ensure!(
            suffix.is_empty() || (suffix.starts_with(':') && uri.port_u16().is_some_and(|p| p > 0)),
            "address"
        );
        ensure!(
            !uri.path().trim_matches('/').is_empty()
                && uri.path().split('/').all(|s| s != ".." && s != "."),
            "address"
        );
        ensure!(
            !self.secret.is_empty()
                && self.secret.len() <= 1024
                && !self.secret.chars().any(char::is_control),
            "key"
        );
        if ice {
            ensure!(
                !self.user.is_empty()
                    && self.user.len() <= 128
                    && !self.user.contains(':')
                    && !self.user.chars().any(char::is_control),
                "user"
            );
        } else {
            ensure!(
                self.secret.bytes().all(|b| b.is_ascii_graphic())
                    && !self.secret.contains(['#', '\\'])
                    && !self.secret.contains("://"),
                "key"
            );
            ensure!(
                !address
                    .trim_end_matches('/')
                    .ends_with(&format!("/{}", self.secret)),
                "address"
            );
        }
        Ok(())
    }

    fn public(&self) -> Value {
        json!({"service":self.service,"endpoint":self.endpoint,"user":self.user})
    }
}

// A saved profile is a single atomic keyring entry. Matching it against the
// displayed address prevents forwarding a saved key to an edited server.
fn keyring(
    dir: &Path,
    service: &str,
    op: &str,
    account: Option<&Account>,
) -> Result<Option<Account>> {
    ensure!(SERVICES.contains(&service), "service");
    let mut command = Command::new(crate::config::system_tool("timeout"));
    command
        .args(["--kill-after=1", "18"])
        .arg(crate::config::system_tool("secret-tool"))
        .arg(op);
    if op == "store" {
        command.arg(format!("--label=Gen Tracks · Broadcast · {service}"));
    }
    let mut proc = command
        .args([
            "application",
            "gen-tracks",
            "broadcast",
            service,
            "instance",
        ])
        .arg(dir)
        .stdin(if account.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stderr(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .ok()
        .context("keyring")?;
    if let Some(value) = account {
        let write = serde_json::to_writer(proc.stdin.take().context("keyring")?, value);
        if write.is_err() {
            let _ = proc.wait();
            bail!("keyring")
        }
    }
    let output = proc.wait_with_output().ok().context("keyring")?;
    if output.status.code() == Some(1) && output.stderr.is_empty() && op != "store" {
        return Ok(None);
    }
    ensure!(output.status.success(), "keyring");
    if op != "lookup" {
        return Ok(None);
    }
    let item: Account = serde_json::from_slice(&output.stdout)
        .ok()
        .context("keyring")?;
    ensure!(item.service == service, "keyring");
    item.validate()?;
    Ok(Some(item))
}

fn resolve(dir: &Path, account: Account) -> Result<Account> {
    if !account.secret.is_empty() {
        account.validate()?;
        return Ok(account);
    }
    let item = keyring(dir, &account.service, "lookup", None)?.context("keyring")?;
    ensure!(
        item.endpoint == account.endpoint && item.user == account.user,
        "keyring"
    );
    Ok(item)
}

fn run() -> Result<()> {
    ensure!(!io::stdin().is_terminal(), "input");
    let mut line = Vec::new();
    io::stdin()
        .lock()
        .take(8193)
        .read_until(b'\n', &mut line)
        .ok()
        .context("input")?;
    ensure!(line.len() <= 8192 && line.ends_with(b"\n"), "input");
    let request: Request = serde_json::from_slice(&line).ok().context("input")?;
    let dir = config::data_dir().ok().context("storage")?;
    let a = request.account;
    match request.op.as_str() {
        "profiles" => {
            let mut rows = Vec::new();
            let mut unavailable = false;
            for service in SERVICES {
                match keyring(&dir, service, "lookup", None) {
                    Ok(Some(item)) => rows.push(item.public()),
                    Ok(None) => (),
                    Err(_) => {
                        unavailable = true;
                        break;
                    }
                }
            }
            println!("{}", json!({"profiles":rows,"unavailable":unavailable}));
        }
        "save" => {
            a.validate()?;
            if request.remember {
                keyring(&dir, &a.service, "store", Some(&a))?;
                ensure!(
                    keyring(&dir, &a.service, "lookup", None)?
                        .is_some_and(|item| item.endpoint == a.endpoint
                            && item.user == a.user
                            && item.secret == a.secret),
                    "keyring"
                );
            }
            println!("{}", json!({"saved":true}));
        }
        "forget" => {
            keyring(&dir, &a.service, "clear", None)?;
            ensure!(
                keyring(&dir, &a.service, "lookup", None)?.is_none(),
                "keyring"
            );
            println!("{}", json!({"forgotten":true}));
        }
        "publish" => {
            let a = resolve(&dir, a)?;
            if a.service == "icecast" {
                let name = request.station.trim();
                ensure!(
                    name.len() <= 320 && !name.chars().any(char::is_control),
                    "station"
                );
                icecast(&a, name)?;
            } else {
                let server = CString::new(a.endpoint.trim_end_matches('/'))
                    .ok()
                    .context("address")?;
                let secret = CString::new(a.secret).ok().context("key")?;
                // No packet is sent by Qt before the publisher acknowledges
                // the handshake, so Rust's buffered line reader cannot eat it.
                let status = unsafe { gen_tracks_rtmp(server.as_ptr(), secret.as_ptr()) };
                match status {
                    0 => (),
                    2 => bail!("format"),
                    3 => bail!("disconnected"),
                    _ => bail!("connect"),
                }
            }
        }
        _ => bail!("input"),
    }
    Ok(())
}

unsafe extern "C" {
    fn gen_tracks_rtmp(server: *const c_char, secret: *const c_char) -> c_int;
}

// Icecast 2.4+ source protocol. An open-ended PUT uses neither chunk framing
// nor a Content-Length. The desktop owns the stop button and the read pipe.
fn icecast(account: &Account, station: &str) -> Result<()> {
    let transfer = || -> Result<(u32, bool)> {
        let mut curl = Easy::new();
        curl.url(&account.endpoint)?;
        curl.http_version(HttpVersion::V11)?;
        curl.upload(true)?;
        curl.connect_timeout(Duration::from_secs(9))?;
        curl.tcp_nodelay(true)?;
        curl.useragent("Gen Tracks")?;
        curl.http_auth(Auth::new().basic(true))?;
        curl.username(&account.user)?;
        curl.password(&account.secret)?;
        let mut headers = List::new();
        for h in [
            "Content-Type: audio/mpeg",
            "Expect: 100-continue",
            "Transfer-Encoding:",
            "Ice-Public: 0",
            "Ice-Bitrate: 192",
        ] {
            headers.append(h)?;
        }
        if !station.is_empty() {
            headers.append(&format!("Ice-Name: {station}"))?;
        }
        curl.http_headers(headers)?;
        curl.progress(true)?;
        let mut sent = 0_u64;
        let mut last = Instant::now();
        let mut finished = false;
        let mut ready = false;
        let mut input = io::stdin().lock();
        let result = {
            let mut tx = curl.transfer();
            tx.write_function(|b| Ok(b.len()))?;
            tx.read_function(|bytes| {
                if !ready {
                    println!(r#"{{"state":"ready"}}"#);
                    ready = true;
                }
                let len = input.read(bytes).map_err(|_| ReadError::Abort)?;
                if len == 0 {
                    // An open-ended Icecast PUT has no request terminator.
                    // Drop the socket on Stop instead of waiting for a final
                    // HTTP response from a server still waiting for audio.
                    finished = true;
                    return Err(ReadError::Abort);
                }
                Ok(len)
            })?;
            tx.progress_function(|_, _, _, upload| {
                let n = upload as u64;
                if n > sent && (sent == 0 || last.elapsed() >= Duration::from_millis(500)) {
                    last = Instant::now();
                    sent = n;
                    println!(r#"{{"state":"live","bytes":{n}}}"#);
                }
                true
            })?;
            tx.perform()
        };
        if !finished {
            result?;
        }
        Ok((curl.response_code()?, finished))
    };
    let (status, stopped) = transfer().ok().context("connect")?;
    match status {
        401 | 403 => bail!("auth"),
        409 => bail!("mount"),
        _ if stopped => Ok(()),
        _ => bail!("disconnected"),
    }
}

pub fn worker() -> i32 {
    // Avoid leaving an orphaned publisher or a core containing a stream key.
    #[cfg(target_os = "linux")]
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
        libc::prctl(libc::PR_SET_DUMPABLE, 0);
    }
    if let Err(error) = run() {
        let message = error.to_string();
        let code = match message.as_str() {
            "service" | "address" | "user" | "key" | "keyring" | "input" | "format" | "auth"
            | "mount" | "station" | "disconnected" | "storage" => message.as_str(),
            _ => "connect",
        };
        println!("{}", json!({"error":code}));
        return 1;
    }
    0
}

#[cfg(test)]
mod tests {
    use super::*;
    fn profile(service: &str, endpoint: &str) -> Account {
        Account {
            service: service.into(),
            endpoint: endpoint.into(),
            user: "source".into(),
            secret: "test-secret".into(),
        }
    }
    #[test]
    fn only_stream_protocols_with_a_host_and_mount() {
        for ok in [
            profile("youtube", "rtmps://a.rtmps.youtube.com:443/live2"),
            profile("x", "rtmp://127.0.0.1:1935/live"),
            profile("icecast", "https://radio.example:8443/music.mp3"),
        ] {
            assert!(ok.validate().is_ok());
            assert!(!ok.public().to_string().contains("test-secret"));
        }
        for bad in [
            "file:///tmp/a",
            "https://example.com/stream",
            "rtmp://example.com:0/live",
            "rtmp://bad:65537/live",
            "rtmps://example.com/",
            "rtmp://key@host/live",
            "rtmp://host/live?key=s",
            "rtmp://host/live/test-secret",
            "rtmp://host/evil\r\nheader",
        ] {
            assert!(profile("youtube", bad).validate().is_err(), "{bad}");
        }
        let mut a = profile("icecast", "http://localhost:8000/music.mp3");
        a.secret = "bad\r\nheader".into();
        assert!(a.validate().is_err());
    }
}
