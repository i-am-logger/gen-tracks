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

const CONTEXT: f64 = 20.;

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

fn stereo(rate: u32) -> String {
    format!(
        "aformat=sample_fmts=fltp:sample_rates={rate}:channel_layouts=stereo,asetpts=PTS-STARTPTS"
    )
}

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
    pub fn prepare(&self, source: &Path, target: &Path, stable: bool) -> Result<Value> {
        let rate = if stable { 44100 } else { 48000 };
        let frames = |time: f64| (time * f64::from(rate)).round() as u64;
        let path = target.with_extension(if stable { "context.f32" } else { "context.wav" });
        let len = frames(self.limit) - frames(self.origin);
        // Prepare a fixed-length stereo context at the engine's native rate.
        // Pad the extension with silence for the model's inpainting mask.
        let mut cmd = ffmpeg();
        input(&mut cmd, source);
        cmd.args([
            "-map",
            "0:a:0",
            "-af",
            &format!(
                "{},atrim=start_sample={}:end_sample={},asetpts=PTS-STARTPTS,apad=whole_len={len}",
                stereo(rate),
                frames(self.origin),
                frames(self.limit)
            ),
        ]);
        if stable {
            cmd.args(["-f", "f32le"]);
        } else {
            cmd.args(["-c:a", "pcm_s24le"]);
        }
        run(&mut cmd, &path)?;
        Ok(
            json!({"source":path,"start":self.start-self.origin,"end":self.end-self.origin,"duration":len as f64/f64::from(rate)}),
        )
    }
    pub fn rendered(target: &Path) -> PathBuf {
        target.with_extension("section.flac")
    }
    pub fn splice(&self, original: &Track, target: &Path) -> Result<()> {
        let rendered = Self::rendered(target);
        let part = audio::inspect(&rendered)?;
        let rate = if original.sample_rate == 44100 && part.sample_rate == 44100 {
            44100
        } else {
            48000
        };
        let stereo = stereo(rate);
        let frames = |time: f64| (time * f64::from(rate)).round() as u64;
        let stop = frames(self.end) - frames(self.origin);
        ensure!(
            part.duration + 0.15 >= stop as f64 / f64::from(rate),
            "The model returned an incomplete section."
        );
        let left = frames(self.start) > 0;
        let right = frames(self.end) < frames(self.original);
        // Crossfade entirely inside a replacement. For an extension overlap
        // just the last 40 ms to avoid a click at the recording boundary.
        let fade = frames(0.04);
        let overlap = if self.extend { fade } else { 0 };
        let begin = frames(self.start) - frames(self.origin) - overlap;
        let mut graph = format!(
            "[1:a:0]{stereo},apad=whole_len={stop},atrim=start_sample={begin}:end_sample={stop},asetpts=PTS-STARTPTS[part];"
        );
        let mut current = "part";
        if left {
            let prefix = frames(self.start) + fade - overlap;
            graph.push_str(&format!("[0:a:0]{stereo},atrim=end_sample={prefix}[pre];[pre][part]acrossfade=ns={fade}[head];"));
            current = "head";
        }
        if right {
            let suffix = frames(self.end) - fade;
            graph.push_str(&format!("[0:a:0]{stereo},atrim=start_sample={suffix},asetpts=PTS-STARTPTS[post];[{current}][post]acrossfade=ns={fade}[joined];"));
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
        check_sections(48_000)?;
        check_sections(44_100)
    }

    fn check_sections(rate: usize) -> Result<()> {
        let tmp = tempfile::tempdir()?;
        let path = tmp.path().join("tone.flac");
        let tone = |path: &Path, tone: u32, length: f64| -> Result<()> {
            let mut cmd = ffmpeg();
            cmd.args([
                "-f",
                "lavfi",
                "-i",
                &format!("sine=frequency={tone}:sample_rate={rate}:duration={length}"),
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
        let second = rate * 6;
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
            let stable = rate == 44_100;
            let context = window.prepare(&path, &target, stable)?;
            let len = context["duration"].as_f64().unwrap();
            assert!(len <= window.end - window.start + 2. * CONTEXT);
            if stable {
                let raw = std::fs::metadata(context["source"].as_str().unwrap())?;
                assert_eq!(raw.len(), (len * rate as f64).round() as u64 * 8);
            }
            tone(&Window::rendered(&target), 600, len)?;
            window.splice(&original, &target)?;
            let after = samples(&target)?;
            assert_eq!(after.len(), window.length() as usize * second);
            let start = (window.start * second as f64) as usize
                - if window.extend { second / 25 } else { 0 };
            assert!(before[..start] == after[..start], "Original intro changed");
            if !window.extend {
                let end = (window.end * second as f64) as usize;
                assert!(before[end..] == after[end..]);
                assert!(before[start..end] != after[start..end]);
            }
        }
        Ok(())
    }
}
