//! Explicit ACE subscription option. Only an account check or a confirmed
//! ACE via Agent DJ job starts SSH. No agent prompt or OAuth export is used.
use super::http::valid_id;
use crate::engine::Report;
use anyhow::{Context, Result, bail, ensure};
use serde_json::{Value, json};
use std::{
    io::{BufRead, BufReader, Read, Write},
    process::{Child, Command, Stdio},
    sync::mpsc::{self, RecvTimeoutError},
    thread,
    time::{Duration, Instant},
};

const OFFLINE: &str =
    "Cannot reach Agent DJ. Check the Hermes SSH connection and the ACE Music login on Hermes.";
const SCRIPT: &str = include_str!("agent_dj.py");
const UNCERTAIN: &str = "Check the ACE library on Hermes before submitting another song. The previous request may have been accepted.";

struct Bridge(Child);
impl Drop for Bridge {
    fn drop(&mut self) {
        let _ = self.0.kill();
        let _ = self.0.wait();
    }
}

pub(super) fn probe() -> Result<()> {
    run(
        &json!({"probe":true}),
        &mut |_, _| Ok(()),
        &mut |_| Ok(()),
        &mut || Ok(()),
    )?;
    Ok(())
}

pub(super) fn run(
    request: &Value,
    report: &mut Report<'_>,
    save: &mut dyn FnMut(&[String]) -> Result<()>,
    start: &mut dyn FnMut() -> Result<()>,
) -> Result<String> {
    // Only the fixed script is part of the remote command. Prompt, title and
    // lyrics are serialized as data on stdin, never interpolated into a shell.
    let code = SCRIPT.replace('\'', "'\\''");
    let cmd = format!(
        r#"cd "$HOME/projects/agent-dj" && export DBUS_SESSION_BUS_ADDRESS="unix:path=/run/user/$(id -u)/bus" && exec .venv/bin/python -B -c '{code}'"#
    );
    let probe = request["probe"] == true;
    let mut child = Bridge(
        Command::new(crate::config::system_tool("ssh"))
            .args([
                "-T",
                "-oBatchMode=yes",
                "-oConnectTimeout=8",
                "-oStrictHostKeyChecking=yes",
                "-oClearAllForwardings=yes",
                "-oForwardAgent=no",
                "-oForwardX11=no",
                "-oServerAliveInterval=15",
                "-oServerAliveCountMax=2",
                "hermes",
                &cmd,
            ])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
            .context(OFFLINE)?,
    );
    let input = serde_json::to_vec(request)?;
    child
        .0
        .stdin
        .take()
        .context(OFFLINE)?
        .write_all(&input)
        .context(OFFLINE)?;
    let output = child.0.stdout.take().context(OFFLINE)?;
    let (tx, rx) = mpsc::sync_channel(2);
    let reader = thread::spawn(move || {
        let source = BufReader::new(output.take(512 * 1024));
        for line in source.lines().map_while(Result::ok) {
            if let Ok(event) = serde_json::from_str::<Value>(&line)
                && tx.send(event).is_err()
            {
                break;
            }
        }
    });
    let started = Instant::now();
    let deadline = Duration::from_secs(if probe { 65 } else { 1500 });
    let result = (|| loop {
        ensure!(
            started.elapsed() < deadline,
            "Agent DJ timed out. Check your ACE library on Hermes."
        );
        report("", 0.)?;
        let e = match rx.recv_timeout(Duration::from_millis(250)) {
            Ok(e) => e,
            Err(RecvTimeoutError::Timeout) => continue,
            Err(_) => bail!("{}", if probe { OFFLINE } else { UNCERTAIN }),
        };
        if e["connected"] == true && probe {
            return Ok(String::new());
        }
        if let Some(s) = e["error"].as_str() {
            match s {
                "credits" => bail!("ACE Music has insufficient credits on Hermes."),
                "plan" => bail!("ACE Music downloads require a paid plan on Hermes."),
                "failed" => {
                    save(&[])?;
                    bail!("ACE Music could not render this song.")
                }
                "download" => bail!("ACE download unavailable. Retry to fetch the same result."),
                "timeout" => bail!("ACE Music is still rendering. Retry to check the same job."),
                "uncertain" => bail!("{UNCERTAIN}"),
                _ => bail!("{OFFLINE}"),
            }
        }
        if e["submitting"] == true && !probe {
            start()?;
        }
        if e["ids"].is_array() && !probe {
            let ids: Vec<String> = serde_json::from_value(e["ids"].clone())
                .ok()
                .context(UNCERTAIN)?;
            ensure!(
                (1..=8).contains(&ids.len()) && ids.iter().all(|id| valid_id(id)),
                "{UNCERTAIN}"
            );
            save(&ids)?;
        }
        if !probe && let Some(url) = e["url"].as_str() {
            return Ok(url.to_string());
        }
        if e["waiting"] == true {
            report("cloudRender", 0.32)?;
        }
    })();
    drop(rx);
    drop(child);
    let _ = reader.join();
    result
}
