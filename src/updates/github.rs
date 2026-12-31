//! A fixed GitHub origin. Public downloads use no credentials. For a private
//! repository, gh authenticates to github.com and handles the asset redirect
//! itself. No token, shell fragment, or remote URL enters the studio.
use super::{Channel, Issue, MAX_BYTES, REPO};
use anyhow::{Context, Result, ensure};
use curl::easy::{Easy, List};
use serde::Deserialize;
use std::{
    io::Read,
    path::Path,
    process::{Command, Stdio},
    time::Duration,
};

#[derive(Deserialize)]
pub(super) struct Release {
    pub tag_name: String,
    pub prerelease: bool,
    pub draft: bool,
    pub assets: Vec<Asset>,
}
impl Release {
    pub fn channel(&self) -> Channel {
        if self.prerelease {
            Channel::Beta
        } else {
            Channel::Stable
        }
    }
}

fn select(body: &[u8], channel: Channel) -> Result<Release> {
    let releases: Vec<Release> = match channel {
        Channel::Stable => vec![serde_json::from_slice(body).context(Issue::Invalid)?],
        Channel::Beta => serde_json::from_slice(body).context(Issue::Invalid)?,
    };
    releases
        .into_iter()
        .filter(|r| !r.draft && channel.accepts(r.channel()))
        .filter_map(|r| r.channel().order(&r.tag_name).ok().map(|key| (key, r)))
        .max_by_key(|(key, _)| *key)
        .map(|(_, r)| r)
        .context(Issue::Invalid)
}

#[derive(Deserialize)]
pub(super) struct Asset {
    pub name: String,
    pub id: u64,
    pub size: usize,
    pub state: String,
}

fn public(
    path: &str,
    accept: &str,
    limit: usize,
    received: &mut dyn FnMut(usize),
) -> Result<(u32, Vec<u8>)> {
    let mut url = format!("https://api.github.com/{path}");
    for _ in 0..3 {
        let mut handle = Easy::new();
        handle.url(&url)?;
        handle.useragent(concat!("Gen-Tracks/", env!("CARGO_PKG_VERSION")))?;
        let mut headers = List::new();
        headers.append(&format!("Accept: {accept}"))?;
        handle.http_headers(headers)?;
        handle.connect_timeout(Duration::from_secs(6))?;
        handle.timeout(Duration::from_secs(if limit == MAX_BYTES {
            120
        } else {
            15
        }))?;
        let mut bytes = Vec::new();
        {
            // An asset redirect can carry more HTML than the signature's
            // 64 bytes. The final response still has the exact asset limit.
            let transfer_limit = limit.max(8192);
            let mut transfer = handle.transfer();
            transfer.write_function(|chunk| {
                if bytes.len() + chunk.len() > transfer_limit {
                    return Ok(0);
                }
                bytes.extend_from_slice(chunk);
                received(bytes.len());
                Ok(chunk.len())
            })?;
            transfer.perform()?;
        }
        let code = handle.response_code()?;
        if !(300..400).contains(&code) {
            ensure!(bytes.len() <= limit, Issue::Invalid);
            return Ok((code, bytes));
        }
        let next = handle.redirect_url()?.context(Issue::Network)?;
        // Only a GitHub CDN may serve a redirected release asset.
        let host = next
            .strip_prefix("https://")
            .and_then(|s| s.split_once('/'))
            .map(|(h, _)| h);
        ensure!(
            matches!(
                host,
                Some(
                    "release-assets.githubusercontent.com"
                        | "objects.githubusercontent.com"
                        | "github-releases.githubusercontent.com"
                )
            ),
            Issue::Network
        );
        url = next.to_owned();
    }
    Err(Issue::Network.into())
}

fn private(path: &str, accept: &str, limit: usize) -> Result<Vec<u8>> {
    ensure!(Path::new("/usr/bin/gh").is_file(), Issue::Login);
    let duration = if limit == MAX_BYTES { "120s" } else { "20s" };
    let mut child = Command::new("/usr/bin/timeout")
        .args([
            "--kill-after=2s",
            duration,
            "/usr/bin/gh",
            "api",
            "--hostname",
            "github.com",
            "-H",
        ])
        .arg(format!("Accept: {accept}"))
        .arg(path)
        .env("GH_PROMPT_DISABLED", "1")
        .env("GH_NO_UPDATE_NOTIFIER", "1")
        .env_remove("GH_DEBUG")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .stdout(Stdio::piped())
        .spawn()
        .context(Issue::Login)?;
    let mut bytes = Vec::new();
    let read = child
        .stdout
        .take()
        .unwrap()
        .take(limit as u64 + 1)
        .read_to_end(&mut bytes);
    let status = child.wait()?;
    read?;
    ensure!(bytes.len() <= limit, Issue::Invalid);
    ensure!(status.code() != Some(124), Issue::Network);
    ensure!(status.success(), Issue::Login);
    Ok(bytes)
}

pub(super) struct Github {
    private: bool,
    pub release: Release,
}
impl Github {
    pub fn latest(channel: Channel) -> Result<Self> {
        let path = match channel {
            Channel::Stable => format!("repos/{REPO}/releases/latest"),
            Channel::Beta => format!("repos/{REPO}/releases?per_page=50"),
        };
        let accept = "application/vnd.github+json";
        let limit = 4 * 1024 * 1024;
        let (code, mut body) = public(&path, accept, limit, &mut |_| {}).context(Issue::Network)?;
        let authenticated = matches!(code, 401 | 403 | 404 | 429);
        if authenticated {
            body = private(&path, accept, limit)?
        } else {
            ensure!(code == 200, Issue::Network)
        }
        let release = select(&body, channel)?;
        Ok(Self {
            private: authenticated,
            release,
        })
    }

    pub fn asset(
        &self,
        name: &str,
        limit: usize,
        received: &mut dyn FnMut(usize),
    ) -> Result<Vec<u8>> {
        let mut items = self.release.assets.iter().filter(|a| a.name == name);
        let asset = items.next().context(Issue::Invalid)?;
        ensure!(
            items.next().is_none()
                && asset.state == "uploaded"
                && (1..=limit).contains(&asset.size),
            Issue::Invalid
        );
        let path = format!("repos/{REPO}/releases/assets/{}", asset.id);
        let accept = "application/octet-stream";
        let body = if self.private {
            private(&path, accept, limit)?
        } else {
            let (code, body) =
                public(&path, accept, limit.max(8192), received).context(Issue::Network)?;
            ensure!(code == 200, Issue::Network);
            body
        };
        ensure!(body.len() == asset.size, Issue::Invalid);
        Ok(body)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn only_opted_in_clients_follow_beta_and_the_highest_eligible_version_wins() -> Result<()> {
        let release = |tag: &str, prerelease: bool, draft: bool| json!({"tag_name":tag, "prerelease":prerelease, "draft":draft, "assets":[]});
        let stable = release("v0.15.0-build.8", false, false);
        let beta = release("v0.15.0-beta.10+g123abcd", true, false);
        assert!(select(&serde_json::to_vec(&beta)?, Channel::Stable).is_err());
        assert_eq!(
            select(&serde_json::to_vec(&stable)?, Channel::Stable)?.tag_name,
            stable["tag_name"]
        );
        let mut list = vec![
            release("v0.15.0-beta.9+gfffffff", true, false),
            release("v0.15.0-beta.40+g123abcd", true, true),
            release("v0.15.0-beta.99+g123abcd", false, false),
            release("v0.15.0-build.91", true, false),
            release("v0.15.0-nightly.11+g123abcd", true, false),
            release("v0.15.0-beta.012+g123abcd", true, false),
            release("v0.15.0-beta.12+g123xxx1", true, false),
            release("v0.9.0-build.500", false, false),
            beta.clone(),
            stable.clone(),
        ];
        let latest = |items: &[_]| -> Result<String> {
            Ok(select(&serde_json::to_vec(items)?, Channel::Beta)?.tag_name)
        };
        assert_eq!(latest(&list)?, beta["tag_name"]);
        list.push(release("v0.15.0-build.11", false, false));
        assert_eq!(latest(&list)?, "v0.15.0-build.11");
        assert_eq!(latest(&[stable])?, "v0.15.0-build.8");
        assert!(latest(&[]).is_err());
        Ok(())
    }
}
