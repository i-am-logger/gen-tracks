use anyhow::{Context, Result, bail};
use rustix::process::{
    Pid, PidfdFlags, Signal, WaitId, WaitIdOptions, WaitIdStatus, getsid, kill_process_group,
    pidfd_open, pidfd_send_signal, waitid,
};
use std::{
    fs::{self, File},
    io::{Read, Seek, SeekFrom},
    os::unix::process::CommandExt,
    path::Path,
    process::{Child, ChildStdin, ChildStdout, Command, Stdio},
    thread,
    time::{Duration, Instant},
};

pub fn memory_failure(text: &str) -> bool {
    let lower = text.to_ascii_lowercase();
    [
        "outofmemoryerror",
        "cuda out of memory",
        "cuda error: out of memory",
        "cuda_error_out_of_memory",
        "cudamalloc failed",
        "not enough free vram",
        "not enough free vulkan memory",
        "insufficient vram",
        "free at least 3 gib of gpu memory",
        "cublas_status_alloc_failed",
        "cuda allocation failed",
    ]
    .iter()
    .any(|s| lower.contains(s))
}

pub struct Worker {
    child: Child,
    pub stdin: Option<ChildStdin>,
    pub stdout: Option<ChildStdout>,
    root: tempfile::TempDir,
}

impl Worker {
    pub fn spawn(
        command: Command,
        root: tempfile::TempDir,
        profile: Option<memory::Profile>,
    ) -> Result<Self> {
        Self::start(command, root, profile, false)
    }
    /// sd-cli writes status and carriage-return progress to different streams.
    /// Keep both in the private work directory, never a pipe that can fill up.
    pub fn logged(
        command: Command,
        root: tempfile::TempDir,
        profile: memory::Profile,
    ) -> Result<Self> {
        Self::start(command, root, Some(profile), true)
    }
    pub fn log_tail(&self) -> String {
        tail(&self.root.path().join("worker.log"))
    }
    fn start(
        mut command: Command,
        root: tempfile::TempDir,
        profile: Option<memory::Profile>,
        combine: bool,
    ) -> Result<Self> {
        let log = File::create(root.path().join("worker.log"))?;
        if combine {
            command.stdout(Stdio::from(log.try_clone()?));
        }
        command
            .stderr(Stdio::from(log))
            .env("HF_HUB_OFFLINE", "1")
            .env("TRANSFORMERS_OFFLINE", "1")
            .env("MPLCONFIGDIR", root.path().join("matplotlib"))
            .env("PYTHONUNBUFFERED", "1")
            .env("PYTHONDONTWRITEBYTECODE", "1")
            .env("TOKENIZERS_PARALLELISM", "false");
        // Use only async-signal-safe calls after fork. Close the race where
        // the controller dies just before prctl sets the parent-death signal.
        let parent = std::process::id() as libc::pid_t;
        unsafe {
            command.pre_exec(move || {
                // Flash puts its Python engine in a second process group.
                // A private session contains both groups and excludes the
                // desktop, invoking terminal and any shared model service.
                if libc::setsid() == -1 {
                    return Err(std::io::Error::last_os_error());
                }
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM) == -1 {
                    return Err(std::io::Error::last_os_error());
                }
                if libc::getppid() != parent {
                    return Err(std::io::Error::from_raw_os_error(libc::ESRCH));
                }
                Ok(())
            });
        }
        let mut child = command
            .spawn()
            .context("Unable to start the model process.")?;
        let worker = Self {
            stdin: child.stdin.take(),
            stdout: child.stdout.take(),
            child,
            root,
        };
        if let Some(profile) = profile {
            memory::register(worker.root.path(), worker.child.id(), profile)?;
        }
        Ok(worker)
    }
    // Do not reap the group leader until Drop has stopped any remaining
    // helpers. Keeping the PID reserved prevents signaling a recycled ID.
    fn status(&self, flags: WaitIdOptions) -> rustix::io::Result<Option<WaitIdStatus>> {
        rustix::io::retry_on_intr(|| {
            waitid(
                WaitId::Pid(Pid::from_child(&self.child)),
                WaitIdOptions::EXITED | WaitIdOptions::NOWAIT | flags,
            )
        })
    }
    pub fn exited(&self) -> rustix::io::Result<Option<WaitIdStatus>> {
        self.status(WaitIdOptions::NOHANG)
    }
    pub fn wait_success(&self) -> Result<bool> {
        Ok(self
            .status(WaitIdOptions::empty())?
            .is_some_and(|s| s.exit_status() == Some(0)))
    }
    pub fn check(&self) -> Result<()> {
        if let Some(status) = self.exited()? {
            bail!("Model process exited ({status:?}). {}", self.reason());
        }
        Ok(())
    }
    fn stop_helpers(&self) {
        // Only called while the session leader is still ours and unreaped.
        // Pin each helper by pidfd and recheck membership after opening it.
        // A PID read from a file or recycled during a scan is never signaled.
        let session = Pid::from_child(&self.child);
        let deadline = Instant::now() + Duration::from_secs(3);
        while let Ok(members) = memory::members(self.child.id()) {
            let mut pending = false;
            for id in members {
                let Some(pid) = Pid::from_raw(id as i32) else {
                    continue;
                };
                if pid == session {
                    continue;
                }
                pending = true;
                if let Ok(fd) = pidfd_open(pid, PidfdFlags::empty())
                    && getsid(Some(pid)) == Ok(session)
                {
                    let _ = pidfd_send_signal(fd, Signal::KILL);
                }
            }
            if !pending || Instant::now() >= deadline {
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }
    }
    pub fn reason(&self) -> String {
        let mut messages = vec![];
        let mut fallback = None;
        for name in [
            "worker.log",
            "outputs/logs/audio.log",
            "outputs/logs/lm.log",
        ] {
            let tail = tail(&self.root.path().join(name));
            let lines = || tail.lines().rev().map(str::trim).filter(|s| !s.is_empty());
            let failure = lines().find(|s| memory_failure(s)).or_else(|| {
                lines().find(|s| {
                    let lower = s.to_ascii_lowercase();
                    [
                        "error",
                        "exception",
                        "failed",
                        "not found",
                        "out of memory",
                        "no space left",
                        "permission denied",
                    ]
                    .iter()
                    .any(|t| lower.contains(t))
                })
            });
            if let Some(line) = failure {
                let clipped = line.chars().take(700).collect::<String>();
                if !messages.contains(&clipped) {
                    if memory_failure(line) {
                        messages.insert(0, clipped);
                    } else {
                        messages.push(clipped);
                    }
                }
            } else if fallback.is_none() {
                fallback = lines()
                    .next()
                    .map(|s| s.chars().take(350).collect::<String>());
            }
        }
        if messages.is_empty() {
            return fallback.unwrap_or_default();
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
        let group = Pid::from_child(&self.child);
        if let Ok(status) = self.exited() {
            if status.is_none() {
                let _ = kill_process_group(group, Signal::INT);
                let deadline = Instant::now() + Duration::from_secs(12);
                while Instant::now() < deadline && matches!(self.exited(), Ok(None)) {
                    thread::sleep(Duration::from_millis(80));
                }
            }
            // The leader may have exited before us, leaving a helper that
            // ignored SIGINT. Only ever signal our own private process group.
            let _ = kill_process_group(group, Signal::KILL);
            self.stop_helpers();
        }
        let _ = self.child.wait();
    }
}

pub mod memory;
