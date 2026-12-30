//! A key is always scoped to one provider and the canonical library folder.
//! Neither SQLite nor the Qt settings map carries credentials.
use super::Provider;
use anyhow::{Context, Result, bail, ensure};
use std::{
    io::{IsTerminal, Read, Write},
    path::Path,
    process::{Command, Stdio},
};

const UNAVAILABLE: &str =
    "Unlock the desktop keyring and install libsecret (secret-tool) to manage API keys.";
const INVALID: &str = "Enter a single API key without spaces or a header prefix.";

// Do not implement Serialize, Display or an unredacted Debug for secrets.
#[derive(serde::Deserialize)]
pub struct Key(String);

impl std::fmt::Debug for Key {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str("[redacted]")
    }
}

impl Key {
    pub fn read() -> Result<Self> {
        let input = std::io::stdin();
        ensure!(
            !input.is_terminal(),
            "Use the masked key field in Settings or pipe the key on standard input."
        );
        let mut raw = String::new();
        input
            .take(1025)
            .read_to_string(&mut raw)
            .map_err(|_| anyhow::anyhow!(INVALID))?;
        ensure!(raw.len() <= 1024, "{INVALID}");
        let key = Self(raw);
        key.value()?;
        Ok(key)
    }

    pub(crate) fn value(&self) -> Result<&str> {
        let s = self.0.trim();
        ensure!(
            (8..=512).contains(&s.len()) && s.bytes().all(|c| c.is_ascii_graphic()),
            "{INVALID}"
        );
        Ok(s)
    }

    #[cfg(test)]
    pub(super) fn fake(s: &str) -> Self {
        Self(s.to_owned())
    }
}

fn run(dir: &Path, provider: Provider, operation: &str, key: Option<&Key>) -> Result<Option<Key>> {
    ensure!(
        provider != Provider::Hermes,
        "Agent DJ uses its own ACE Music login."
    );
    run_named(dir, provider.id(), provider.name(), operation, key)
}
pub(crate) fn run_named(
    dir: &Path,
    id: &str,
    name: &str,
    operation: &str,
    key: Option<&Key>,
) -> Result<Option<Key>> {
    ensure!(
        matches!(operation, "lookup" | "store" | "clear"),
        "Unknown keyring operation."
    );
    let mut cmd = Command::new(crate::config::system_tool("timeout"));
    cmd.args(["--kill-after=2", "20"])
        .arg(crate::config::system_tool("secret-tool"))
        .arg(operation);
    if operation == "store" {
        cmd.arg(format!("--label=Gen Tracks · {name}"));
    }
    cmd.args(["application", "gen-tracks", "provider", id, "instance"])
        .arg(dir)
        .stdin(if key.is_some() {
            Stdio::piped()
        } else {
            Stdio::null()
        })
        .stderr(Stdio::piped())
        .stdout(Stdio::piped());
    let input = key.map(Key::value).transpose()?;
    let mut proc = cmd.spawn().context(UNAVAILABLE)?;
    if let Some(s) = input {
        let result = proc
            .stdin
            .take()
            .context(UNAVAILABLE)?
            .write_all(s.as_bytes());
        if result.is_err() {
            let _ = proc.wait();
            bail!("{UNAVAILABLE}");
        }
    }
    let output = proc.wait_with_output().context(UNAVAILABLE)?;
    if output.status.code() == Some(1) && output.stderr.is_empty() && operation != "store" {
        return Ok(None);
    }
    ensure!(output.status.success(), "{UNAVAILABLE}");
    if operation != "lookup" {
        return Ok(None);
    }
    let key = Key(String::from_utf8(output.stdout).ok().context(INVALID)?);
    key.value()?;
    Ok(Some(key))
}

pub(super) fn lookup(dir: &Path, p: Provider) -> Result<Option<Key>> {
    run(dir, p, "lookup", None)
}

pub(super) fn require(dir: &Path, p: Provider) -> Result<Key> {
    lookup(dir, p)?.with_context(|| format!("Add your {} API key in Settings → Cloud.", p.name()))
}

pub(super) fn save(dir: &Path, p: Provider, key: &Key) -> Result<()> {
    run(dir, p, "store", Some(key))?;
    ensure!(
        require(dir, p)?.value()? == key.value()?,
        "The keyring did not confirm the new key."
    );
    Ok(())
}

pub(super) fn remove(dir: &Path, p: Provider) -> Result<()> {
    run(dir, p, "clear", None)?;
    ensure!(
        lookup(dir, p)?.is_none(),
        "The keyring could not remove the key."
    );
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn redacted_and_rejects_header_injection() {
        let s = Key::fake("example-0123456789");
        assert_eq!(format!("{s:?}"), "[redacted]");
        for bad in [
            "abc",
            " abc12345\r\nHost: x",
            "12345678\0",
            "Bearer example-0123456789",
        ] {
            assert!(Key::fake(bad).value().is_err());
        }
    }
}
