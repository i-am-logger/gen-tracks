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
    Insert { at: f64, seconds: f64 },
    Replace { start: f64, end: f64 },
}

#[derive(clap::Args)]
pub struct Options {
    /// Continue the parent by 3–90 seconds (ACE-Step) or 3–260 seconds (Stable Audio 3).
    #[arg(long, requires = "parent", conflicts_with_all = ["replace", "reference", "seconds"])]
    extend: Option<f64>,
    /// Insert the extension here in seconds, preserving the original ending (Stable Audio 3).
    #[arg(long, requires = "extend")]
    insert_at: Option<f64>,
    /// Regenerate one section of the parent recording (start and end seconds).
    #[arg(long, num_args = 2, value_names = ["START", "END"], requires = "parent", conflicts_with_all = ["reference", "seconds"])]
    replace: Vec<f64>,
}

impl Options {
    pub fn change(&self) -> Option<Change> {
        match (self.extend, self.insert_at, self.replace.as_slice()) {
            (Some(seconds), Some(at), _) => Some(Change::Insert { at, seconds }),
            (Some(seconds), None, _) => Some(Change::Extend { seconds }),
            (_, _, &[start, end]) => Some(Change::Replace { start, end }),
            _ => None,
        }
    }
}

#[derive(Debug)]
pub struct Window {
    origin: f64,
    start: f64,
    end: f64,
    limit: f64,
    length: f64,
    // Where the original resumes after the generated section. An insertion
    // resumes at the cut, a replacement at its end, and an outro has no tail.
    resume: Option<f64>,
}

const CONTEXT: f64 = 20.;
const FADE: f64 = 0.04;

pub fn max_section(model: &str) -> u32 {
    if crate::models::is_stable_audio(model) {
        // Reserve context on both sides within the five-minute canvas.
        300 - 2 * CONTEXT as u32
    } else {
        90
    }
}

impl Change {
    pub fn window(&self, duration: f64, model: &str) -> Result<Window> {
        ensure!(
            (3.0..=600.001).contains(&duration),
            "Choose a source between 3 seconds and 10 minutes."
        );
        let (start, end, resume) = match *self {
            Self::Extend { seconds } => (duration, duration + seconds, None),
            Self::Insert { at, seconds } => {
                ensure!(
                    crate::models::is_stable_audio(model),
                    "Choose Stable Audio 3 to insert music before the ending."
                );
                ensure!(
                    (1.0..=duration - 1.0).contains(&at),
                    "Leave at least one second of music on each side of the insertion."
                );
                (at, at + seconds, Some(at))
            }
            Self::Replace { start, end } => {
                ensure!(
                    start >= 0. && end <= duration + 0.0001,
                    "Choose a section within the recording."
                );
                ensure!(
                    duration - (end - start) >= 0.99999,
                    "Leave at least one second of source audio for context."
                );
                let end = end.min(duration);
                (start, end, Some(end))
            }
        };
        let max = max_section(model);
        ensure!(
            (2.99999..=f64::from(max) + 0.00001).contains(&(end - start)),
            "Select a region from 3 to {max} seconds."
        );
        let length = duration + (end - resume.unwrap_or(start));
        ensure!(
            length <= 600.001,
            "The extended recording would exceed ten minutes."
        );
        Ok(Window {
            origin: (start - CONTEXT).max(0.),
            start,
            end,
            limit: (end + CONTEXT).min(length),
            length,
            resume,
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
        self.length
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
        if self.resume == Some(self.start) {
            // Build just the model's context around a gap. Keep a short
            // overlap at each edge for the two crossfades inside the gap.
            let cut = frames(self.start);
            let fade = frames(FADE);
            let until = frames(self.end) - frames(self.origin);
            let graph = format!(
                "[0:a:0]{},asplit=2[a][b];\
                 [a]atrim=start_sample={}:end_sample={},asetpts=PTS-STARTPTS,apad=whole_len={}[left];\
                 [b]atrim=start_sample={}:end_sample={},asetpts=PTS-STARTPTS[right];\
                 [left][right]concat=n=2:v=0:a=1[out]",
                stereo(rate),
                frames(self.origin),
                cut + fade,
                until - fade,
                cut - fade,
                cut + len - until
            );
            cmd.args(["-filter_complex", &graph, "-map", "[out]"]);
        } else {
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
        }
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
        // Only extending past the end touches the original's last 40 ms.
        let fade = frames(FADE);
        let overlap = if self.resume.is_none() { fade } else { 0 };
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
        if let Some(resume) = self.resume
            && frames(self.end) < frames(self.length)
        {
            let suffix = frames(resume) - fade;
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
    fn stable_audio_can_finish_a_short_take_in_one_pass() -> Result<()> {
        let change = Change::Extend { seconds: 181. };
        assert_eq!(change.window(119., "sa3-medium")?.length(), 300.);
        assert!(change.window(119., "gguf-sft").is_err());
        assert!(change.window(420., "sa3-medium").is_err());
        let insert = Change::Insert {
            at: 97.,
            seconds: 181.,
        };
        let window = insert.window(119., "sa3-medium")?;
        assert_eq!(window.length(), 300.);
        assert_eq!((window.origin, window.limit), (77., 298.));
        assert!(insert.window(119., "gguf-turbo").is_err());
        assert!(insert.window(420., "sa3-medium").is_err());
        assert!(insert.window(97.5, "sa3-medium").is_err());
        let change = Change::Replace {
            start: 30.,
            end: 290.,
        };
        let window = change.window(350., "sa3-small")?;
        assert_eq!(window.limit - window.origin, 300.);
        assert!(change.window(350., "turbo").is_err());
        assert!(
            Change::Extend { seconds: 261. }
                .window(30., "sa3-medium")
                .is_err()
        );
        Ok(())
    }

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
        let mut cases = vec![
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
        let stable = rate == 44_100;
        if stable {
            cases.push(Change::Insert {
                at: 25.,
                seconds: 5.,
            });
        }
        for (i, change) in cases.iter().enumerate() {
            let window = change.window(50., if stable { "sa3-medium" } else { "turbo" })?;
            let target = tmp.path().join(format!("test-{i}.flac"));
            let context = window.prepare(&path, &target, stable)?;
            let len = context["duration"].as_f64().unwrap();
            assert!(len <= window.end - window.start + 2. * CONTEXT);
            if stable {
                let raw = std::fs::read(context["source"].as_str().unwrap())?;
                assert_eq!(raw.len(), (len * rate as f64).round() as usize * 8);
                if matches!(change, Change::Insert { .. }) {
                    let stride = rate * 8;
                    assert!(raw[..20 * stride].iter().any(|v| *v != 0));
                    assert!(raw[21 * stride..24 * stride].iter().all(|v| *v == 0));
                    assert!(raw[25 * stride..].iter().any(|v| *v != 0));
                }
            }
            tone(&Window::rendered(&target), 600, len)?;
            window.splice(&original, &target)?;
            let after = samples(&target)?;
            assert_eq!(after.len(), window.length() as usize * second);
            let start = (window.start * second as f64) as usize
                - if window.resume.is_none() {
                    second / 25
                } else {
                    0
                };
            assert!(before[..start] == after[..start], "Original intro changed");
            if let Some(resume) = window.resume {
                let end = (window.end * second as f64) as usize;
                assert!(before[(resume * second as f64) as usize..] == after[end..]);
                assert!(before[start..end] != after[start..end]);
            }
        }
        Ok(())
    }
}
