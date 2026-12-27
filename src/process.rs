use anyhow::{Context, Result, bail};
use std::{
    fs::{self, File},
    io::{Read, Seek, SeekFrom},
    os::unix::process::CommandExt,
    path::Path,
    process::{Child, Command, Stdio},
    thread,
    time::{Duration, Instant},
};

pub struct Worker {
    pub child: Child,
    pub root: tempfile::TempDir,
}

impl Worker {
    pub fn spawn(mut command: Command, root: tempfile::TempDir) -> Result<Self> {
        let log = File::create(root.path().join("worker.log"))?;
        command
            .stderr(Stdio::from(log))
            .env("HF_HUB_OFFLINE", "1")
            .env("TRANSFORMERS_OFFLINE", "1")
            .env("MPLCONFIGDIR", root.path().join("matplotlib"))
            .env("PYTHONUNBUFFERED", "1")
            .env("PYTHONDONTWRITEBYTECODE", "1")
            .env("TOKENIZERS_PARALLELISM", "false")
            .process_group(0);
        // The only operation between fork and exec is an async-signal-safe
        // Linux syscall. Do not leave a GPU process alive on a parent crash.
        unsafe {
            command.pre_exec(|| {
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) == -1 {
                    return Err(std::io::Error::last_os_error());
                }
                Ok(())
            });
        }
        let child = command
            .spawn()
            .context("Unable to start the model process.")?;
        Ok(Self { child, root })
    }
    pub fn check(&mut self) -> Result<()> {
        if let Some(status) = self.child.try_wait()? {
            bail!("Model process exited ({status}). {}", self.reason());
        }
        Ok(())
    }
    pub fn reason(&self) -> String {
        let mut messages = vec![];
        for name in [
            "worker.log",
            "outputs/logs/audio.log",
            "outputs/logs/lm.log",
        ] {
            let tail = tail(&self.root.path().join(name));
            let relevant = tail.lines().rev().find(|line| {
                ["Error", "exception", "Failed", "not found", "out of memory"]
                    .iter()
                    .any(|t| line.contains(t))
            });
            if let Some(line) = relevant.or_else(|| tail.lines().last()) {
                messages.push(line.chars().take(350).collect::<String>());
            }
        }
        messages.join(" • ")
    }
}

fn tail(file: &Path) -> String {
    let Ok(mut f) = fs::File::open(file) else {
        return String::new();
    };
    let _ = f.seek(SeekFrom::End(-8192));
    let mut b = Vec::new();
    let _ = f.take(8192).read_to_end(&mut b);
    String::from_utf8_lossy(&b).to_string()
}

impl Drop for Worker {
    fn drop(&mut self) {
        if self.child.try_wait().ok().flatten().is_some() {
            return;
        }
        let pid = self.child.id() as i32;
        // Each model owns a fresh process group. Never signal a shared ACE
        // service, the invoking terminal, or any other application.
        unsafe {
            libc::kill(-pid, libc::SIGINT);
        }
        let deadline = Instant::now() + Duration::from_secs(12);
        loop {
            if self.child.try_wait().ok().flatten().is_some() {
                return;
            }
            if Instant::now() > deadline {
                break;
            }
            thread::sleep(Duration::from_millis(80));
        }
        unsafe {
            libc::kill(-pid, libc::SIGKILL);
        }
        let _ = self.child.wait();
    }
}
