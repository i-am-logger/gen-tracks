//! Cancellable, short-lived helpers in the installed local Python runtime.
//! The model directory, script and result files are always chosen by Rust.
use crate::{engine::Report, library::Library, process::Worker};
use anyhow::{Context, Result, bail, ensure};
use serde::Deserialize;
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{BufRead, BufReader, Write},
    process::{Command, Stdio},
    sync::mpsc::{self, RecvTimeoutError},
    thread,
    time::{Duration, Instant},
};

#[derive(Debug, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum Task {
    Stems {
        id: i64,
        count: u8,
    },
    Router {
        request: crate::cloud::router::Writing,
    },
    Writing {
        prompt: String,
        lyrics: String,
        language: String,
        draft: bool,
        large: bool,
    },
    Suggest {
        id: i64,
        large: bool,
    },
}

impl Task {
    pub fn execute(
        &self,
        lib: &Library,
        token: u64,
        report: &mut Report<'_>,
        preview: &mut Option<crate::edit::Preview>,
    ) -> Result<Value> {
        match self {
            Self::Router { request } => crate::cloud::router::write(lib, request, report),
            Self::Writing {
                prompt,
                lyrics,
                language,
                draft,
                large,
            } => crate::assist::write(lib, prompt, lyrics, language, *draft, *large, report),
            Self::Suggest { id, large } => crate::assist::tags(lib, *id, *large, report),
            Self::Stems { id, count } => {
                *preview = None;
                let result = crate::stems::prepare(lib, *id, *count, token, report)?;
                let value = json!({"tracks":result.parts});
                *preview = Some(result);
                Ok(value)
            }
        }
    }
}

pub fn gpu_lock(lib: &Library) -> Result<Option<File>> {
    let file = File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(lib.dir.join("render.lock"))?;
    Ok(match file.try_lock() {
        Ok(()) => Some(file),
        Err(std::fs::TryLockError::WouldBlock) => None,
        Err(std::fs::TryLockError::Error(e)) => return Err(e.into()),
    })
}

pub fn run(lib: &Library, code: &str, request: Value, report: &mut Report<'_>) -> Result<Value> {
    let project = lib.config()?.step();
    let python = project.join(".venv/bin/python");
    ensure!(
        crate::config::is_executable(&python),
        "Install the ACE-Step Python runtime and check the Models folder."
    );
    report("loading", 0.01)?;
    let root = tempfile::Builder::new()
        .prefix(".helper-")
        .tempdir_in(&lib.dir)?;
    let script = root.path().join("process.py");
    std::fs::write(&script, code)?;
    let mut cmd = Command::new(python);
    cmd.current_dir(&project)
        .args(["-I", "-B", "-u"])
        .arg(script)
        .stdin(Stdio::piped())
        .stdout(Stdio::piped());
    let mut worker = Worker::spawn(cmd, root)?;
    let pipe = worker
        .child
        .stdout
        .take()
        .context("Missing local progress channel.")?;
    let (tx, rx) = mpsc::channel();
    thread::spawn(move || {
        for line in BufReader::new(pipe).lines().map_while(Result::ok) {
            if let Some(v) = line.strip_prefix("GT:")
                && let Ok(event) = serde_json::from_str::<Value>(v)
                && tx.send(event).is_err()
            {
                break;
            }
        }
    });
    writeln!(
        worker.child.stdin.take().context("Missing helper input.")?,
        "{request}"
    )?;
    let started = Instant::now();
    let mut done = None;
    loop {
        ensure!(
            started.elapsed() < Duration::from_secs(3600),
            "Local processing timed out."
        );
        match rx.recv_timeout(Duration::from_millis(200)) {
            Ok(v) => {
                if let Some(error) = v["error"].as_str() {
                    bail!("{error}")
                }
                if v["done"] == true {
                    done = Some(v["value"].clone());
                } else {
                    report(
                        v["stage"].as_str().unwrap_or("loading"),
                        v["progress"]
                            .as_f64()
                            .or_else(|| v["fraction"].as_f64())
                            .unwrap_or(0.) as f32,
                    )?;
                }
            }
            Err(RecvTimeoutError::Timeout) => report("", 0.)?,
            Err(RecvTimeoutError::Disconnected) => {
                let status = worker.child.wait()?;
                if status.success()
                    && let Some(output) = done
                {
                    return Ok(output);
                }
                bail!("Local processing stopped. {}", worker.reason())
            }
        }
    }
}
