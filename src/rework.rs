//! Keep the exact audio outside the replacement. Only a bounded context
//! window goes through the VAE, even when the source is many minutes long.
use crate::{audio, domain::Track};
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(tag = "mode", rename_all = "lowercase", deny_unknown_fields)]
pub enum Change {
    Extend { seconds: f64 },
    Replace { start: f64, end: f64 },
}

#[derive(Debug)]
pub struct Window {
    origin: f64,
    start: f64,
    end: f64,
    limit: f64,
    original: f64,
    extend: bool,
}

const RATE: f64 = 48_000.;
const CONTEXT: f64 = 20.;
fn frames(time: f64) -> u64 {
    (time * RATE).round() as u64
}

impl Change {
    pub fn window(&self, duration: f64) -> Result<Window> {
        ensure!(
            (3.0..=600.001).contains(&duration),
            "Choose a source between 3 seconds and 10 minutes."
        );
        let (start, end, extend) = match *self {
            Self::Extend { seconds } => (duration, duration + seconds, true),
            Self::Replace { start, end } => {
                ensure!(
                    start >= 0. && end <= duration + 0.0001,
                    "Choose a section within the recording."
                );
                ensure!(
                    duration - (end - start) >= 0.99999,
                    "Leave at least one second of source audio for context."
                );
                (start, end.min(duration), false)
            }
        };
        ensure!(
            (2.99999..=90.00001).contains(&(end - start)),
            "Select a region from 3 to 90 seconds."
        );
        ensure!(
            end <= 600.001,
            "The extended recording would exceed ten minutes."
        );
        Ok(Window {
            origin: (start - CONTEXT).max(0.),
            start,
            end,
            limit: if extend {
                end
            } else {
                (end + CONTEXT).min(duration)
            },
            original: duration,
            extend,
        })
    }
}

const STEREO: &str =
    "aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,asetpts=PTS-STARTPTS";

fn input(cmd: &mut Command, path: &Path) {
    cmd.args(["-protocol_whitelist", "file,pipe", "-i"])
        .arg(path);
}
fn ffmpeg() -> Command {
    let mut cmd = Command::new("ffmpeg");
    cmd.args(["-nostdin", "-n", "-v", "error"])
        .stdin(Stdio::null());
    cmd
}
fn run(cmd: &mut Command, path: &Path) -> Result<()> {
    let result = cmd
        .args(["-vn", "-map_metadata", "-1"])
        .arg(path)
        .output()
        .context("Unable to start FFmpeg.")?;
    ensure!(
        result.status.success(),
        "Could not assemble the edited audio. {}",
        String::from_utf8_lossy(&result.stderr).trim()
    );
    Ok(())
}
impl Window {
    pub fn length(&self) -> f64 {
        self.original.max(self.end)
    }
    pub fn prepare(&self, source: &Path, target: &Path) -> Result<Value> {
        let path = target.with_extension("context.wav");
        let len = frames(self.limit) - frames(self.origin);
        // A fixed-length 48 kHz stereo context keeps coordinates independent
        // of source codec, rate and padding in ACE-Step's audio loader.
        let mut cmd = ffmpeg();
        input(&mut cmd, source);
        cmd.args(["-map","0:a:0","-af",&format!("{STEREO},atrim=start_sample={}:end_sample={},asetpts=PTS-STARTPTS,apad=whole_len={len}",frames(self.origin),frames(self.limit)),
            "-c:a","pcm_s24le"]);
        run(&mut cmd, &path)?;
        Ok(
            json!({"source":path,"start":self.start-self.origin,"end":self.end-self.origin,"duration":len as f64/RATE}),
        )
    }
    pub fn rendered(target: &Path) -> PathBuf {
        target.with_extension("section.flac")
    }
    pub fn splice(&self, original: &Track, target: &Path) -> Result<()> {
        let rendered = Self::rendered(target);
        let n = audio::inspect(&rendered)?.duration;
        let stop = frames(self.end) - frames(self.origin);
        ensure!(
            n + 0.15 >= stop as f64 / RATE,
            "ACE-Step returned an incomplete section."
        );
        let left = frames(self.start) > 0;
        let right = frames(self.end) < frames(self.original);
        // Crossfade entirely inside a replacement. For an extension overlap
        // just the last 40 ms to avoid a click at the recording boundary.
        let fade = frames(0.04);
        let overlap = if self.extend { fade } else { 0 };
        let begin = frames(self.start) - frames(self.origin) - overlap;
        let mut graph = format!(
            "[1:a:0]{STEREO},apad=whole_len={stop},atrim=start_sample={begin}:end_sample={stop},asetpts=PTS-STARTPTS[part];"
        );
        let mut current = "part";
        if left {
            let prefix = frames(self.start) + fade - overlap;
            graph.push_str(&format!("[0:a:0]{STEREO},atrim=end_sample={prefix}[pre];[pre][part]acrossfade=ns={fade}[head];"));
            current = "head";
        }
        if right {
            let suffix = frames(self.end) - fade;
            graph.push_str(&format!("[0:a:0]{STEREO},atrim=start_sample={suffix},asetpts=PTS-STARTPTS[post];[{current}][post]acrossfade=ns={fade}[joined];"));
            current = "joined";
        }
        graph.pop();
        let mut cmd = ffmpeg();
        input(&mut cmd, &original.path);
        input(&mut cmd, &rendered);
        cmd.args([
            "-filter_complex",
            &graph,
            "-map",
            &format!("[{current}]"),
            "-c:a",
            "flac",
            "-sample_fmt",
            "s32",
            "-bits_per_raw_sample",
            "24",
        ]);
        run(&mut cmd, target)?;
        ensure!(
            (audio::inspect(target)?.duration - self.length()).abs() < 0.15,
            "The reworked duration did not match the selection."
        );
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn preserve_other_samples_and_limit_context() -> Result<()> {
        let tmp = tempfile::tempdir()?;
        let path = tmp.path().join("tone.flac");
        let tone = |path: &Path, tone: u32, length: f64| -> Result<()> {
            let mut cmd = ffmpeg();
            cmd.args([
                "-f",
                "lavfi",
                "-i",
                &format!("sine=frequency={tone}:sample_rate=48000:duration={length}"),
                "-ac",
                "2",
            ]);
            run(&mut cmd, path)
        };
        tone(&path, 200, 50.)?;
        let original = audio::inspect(&path)?;
        let samples = |file: &Path| -> Result<Vec<u8>> {
            let mut cmd = ffmpeg();
            input(&mut cmd, file);
            let out = cmd.args(["-f", "s24le", "pipe:1"]).output()?;
            ensure!(out.status.success());
            Ok(out.stdout)
        };
        let before = samples(&path)?;
        const SECOND: usize = 48000 * 6;
        let cases = [
            Change::Replace {
                start: 26.,
                end: 29.,
            },
            Change::Replace { start: 0., end: 5. },
            Change::Replace {
                start: 44.5,
                end: 50.,
            },
            Change::Extend { seconds: 5. },
        ];
        for (i, change) in cases.iter().enumerate() {
            let window = change.window(50.)?;
            let target = tmp.path().join(format!("test-{i}.flac"));
            let context = window.prepare(&path, &target)?;
            let len = context["duration"].as_f64().unwrap();
            assert!(len <= window.end - window.start + 2. * CONTEXT);
            tone(&Window::rendered(&target), 600, len)?;
            window.splice(&original, &target)?;
            let after = samples(&target)?;
            assert_eq!(after.len(), window.length() as usize * SECOND);
            let start = (window.start * SECOND as f64) as usize
                - if window.extend { SECOND / 25 } else { 0 };
            assert!(before[..start] == after[..start], "Original intro changed");
            if !window.extend {
                let end = (window.end * SECOND as f64) as usize;
                assert!(before[end..] == after[end..]);
                assert!(before[start..end] != after[start..end]);
            }
        }
        Ok(())
    }
}
