//! Offline editing. The same lossless render is used for preview and save.
//! Inputs are library IDs. All filter options are validated numbers.
use crate::{
    audio,
    domain::{Track, now},
    folder,
    library::{Library, store_new},
};
use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    fs,
    path::Path,
    process::{Command, Stdio},
};

#[derive(Clone, Debug, Serialize, Deserialize, Default, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Mode {
    #[default]
    Trim,
    Split,
    Loop,
    Join,
}

#[derive(Clone, Debug, Serialize, Deserialize, Default)]
#[serde(default, deny_unknown_fields)]
pub struct Plan {
    pub title: String,
    pub mode: Mode,
    pub start: f64,
    pub end: Option<f64>,
    pub cut: Option<f64>,
    pub append: Option<i64>,
    pub repeats: Option<u8>,
    pub fade_in: f64,
    pub fade_out: f64,
    pub bass: i8,
    pub mid: i8,
    pub high: i8,
    /// Target integrated loudness in LUFS, or None to preserve gain.
    pub target: Option<i8>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Origin {
    pub plan: Plan,
    pub part: u8,
}

pub struct Preview {
    pub token: u64,
    pub parts: Vec<Track>,
    pub(crate) _temp: tempfile::TempDir,
}

struct Segment {
    start: f64,
    end: f64,
    repeats: u8,
    seconds: f64,
}
impl Plan {
    fn segments(&self, duration: f64, append: Option<f64>) -> Result<Vec<Segment>> {
        ensure!(
            self.title.chars().count() <= 160 && !self.title.chars().any(char::is_control),
            "Choose a shorter title."
        );
        ensure!(
            [self.bass, self.mid, self.high]
                .iter()
                .all(|v| (-12..=12).contains(v)),
            "Use an EQ gain from -12 to 12 dB."
        );
        ensure!(
            self.target.is_none_or(|v| (-24..=-9).contains(&v)),
            "Choose a target from -24 to -9 LUFS."
        );
        ensure!(
            self.fade_in >= 0. && self.fade_out >= 0.,
            "Fades cannot be negative."
        );
        ensure!(
            (self.mode == Mode::Join) == append.is_some(),
            "Choose a second track only when joining."
        );
        ensure!(
            (self.mode == Mode::Split) == self.cut.is_some(),
            "Choose a split point only when splitting."
        );
        ensure!(
            self.mode == Mode::Loop || self.repeats.is_none(),
            "Choose repetitions only when looping."
        );
        let repeats = if self.mode == Mode::Loop {
            let n = self.repeats.unwrap_or(2);
            ensure!((2..=16).contains(&n), "Choose 2 to 16 repetitions.");
            n
        } else {
            1
        };
        let end = self.end.unwrap_or(duration);
        let section = |start: f64, stop: f64| -> Result<Segment> {
            ensure!(
                start >= 0. && stop <= duration + 0.001 && stop - start >= 0.09999,
                "Choose at least 0.1 seconds within the recording."
            );
            ensure!(
                repeats == 1 || stop - start <= 600.,
                "Loop selections of at most ten minutes."
            );
            let seconds = (stop - start) * f64::from(repeats) + append.unwrap_or_default();
            ensure!(
                seconds <= 7200.,
                "Keep each edited recording within two hours."
            );
            ensure!(
                self.fade_in + self.fade_out <= seconds + 0.0001,
                "The fades are longer than the edited audio."
            );
            Ok(Segment {
                start,
                end: stop,
                repeats,
                seconds,
            })
        };
        if let Some(cut) = self.cut {
            Ok(vec![section(self.start, cut)?, section(cut, end)?])
        } else {
            Ok(vec![section(self.start, end)?])
        }
    }

    fn graph(&self, segment: &Segment) -> String {
        let convert = "aformat=sample_fmts=fltp:sample_rates=48000:channel_layouts=stereo,asetpts=PTS-STARTPTS";
        let mut graph = format!(
            "[0:a:0]{convert},atrim=start={:.6}:end={:.6},asetpts=PTS-STARTPTS",
            segment.start, segment.end
        );
        if self.mode == Mode::Join {
            graph.push_str(&format!(
                "[first];[1:a:0]{convert}[second];[first][second]concat=n=2:v=0:a=1"
            ));
        }
        if segment.repeats > 1 {
            let samples = ((segment.end - segment.start) * 48000.).round() as usize;
            graph.push_str(&format!(
                ",aloop=loop={}:size={samples}:start=0,asetpts=N/SR/TB",
                segment.repeats - 1
            ));
        }
        if self.bass != 0 {
            graph.push_str(&format!(",bass=f=115:g={}", self.bass));
        }
        if self.mid != 0 {
            graph.push_str(&format!(",equalizer=f=1150:t=q:w=0.85:g={}", self.mid));
        }
        if self.high != 0 {
            graph.push_str(&format!(",treble=f=6500:g={}", self.high));
        }
        if self.fade_in > 0. {
            graph.push_str(&format!(",afade=t=in:st=0:d={:.6}", self.fade_in));
        }
        if self.fade_out > 0. {
            graph.push_str(&format!(
                ",afade=t=out:st={:.6}:d={:.6}",
                (segment.seconds - self.fade_out).max(0.),
                self.fade_out
            ));
        }
        graph
    }

    fn render(&self, t: &Track, append: Option<&Track>, part: &Segment, out: &Path) -> Result<()> {
        let mut graph = self.graph(part);
        let run = |filters: &str, save: bool| -> Result<Vec<u8>> {
            let mut cmd = Command::new("ffmpeg");
            cmd.args(["-nostdin", "-hide_banner", "-nostats", "-n"]);
            for track in std::iter::once(t).chain(append) {
                cmd.args(["-protocol_whitelist", "file,pipe", "-i"])
                    .arg(&track.path);
            }
            cmd.arg("-filter_complex")
                .arg(format!("{filters}[mix]"))
                .args(["-map", "[mix]", "-map_metadata", "-1", "-vn"]);
            if save {
                cmd.args([
                    "-ar",
                    "48000",
                    "-ac",
                    "2",
                    "-c:a",
                    "flac",
                    "-sample_fmt",
                    "s32",
                    "-compression_level",
                    "4",
                    "-f",
                    "flac",
                ])
                .arg(out);
            } else {
                cmd.args(["-f", "null", "-"]);
            }
            let result = cmd
                .stdin(Stdio::null())
                .output()
                .context("Install FFmpeg to edit audio.")?;
            ensure!(
                result.status.success(),
                "Audio processing failed. {}",
                String::from_utf8_lossy(&result.stderr)
                    .lines()
                    .rev()
                    .take(4)
                    .collect::<Vec<_>>()
                    .join(" ")
            );
            Ok(result.stderr)
        };
        if let Some(target) = self.target {
            let base = format!("loudnorm=I={target}:TP=-1.5:LRA=11");
            let log = run(&format!("{graph},{base}:print_format=json"), false)?;
            let text = String::from_utf8_lossy(&log);
            let start = text
                .rfind('{')
                .context("Loudness measurement unavailable.")?;
            let end = text[start..]
                .find('}')
                .context("Incomplete loudness measurement.")?
                + start;
            let result: Value = serde_json::from_str(&text[start..=end])?;
            graph.push_str(&format!(",{base}:linear=true"));
            for (input, option) in [
                ("input_i", "measured_I"),
                ("input_tp", "measured_TP"),
                ("input_lra", "measured_LRA"),
                ("input_thresh", "measured_thresh"),
                ("target_offset", "offset"),
            ] {
                let value=result[input].as_str().and_then(|s|s.parse::<f64>().ok()).filter(|n|n.is_finite())
                    .context("The section is too short or quiet for normalization. Turn off normalization or choose another section.")?;
                graph.push_str(&format!(":{option}={value}"));
            }
            graph.push_str(",aresample=48000");
        } else if [self.bass, self.mid, self.high].iter().any(|v| *v != 0) {
            graph.push_str(",alimiter=limit=0.98:level=false:latency=true");
        }
        run(&graph, true)?;
        Ok(())
    }
}

pub fn prepare(lib: &Library, id: i64, plan: &Plan, token: u64) -> Result<Preview> {
    let src = lib.track(id)?;
    ensure!(!src.meta.trashed, "Restore this track before editing.");
    let append = plan.append.map(|other| lib.track(other)).transpose()?;
    if let Some(ref other) = append {
        ensure!(
            other.id != id && !other.meta.trashed,
            "Choose a different available track to append."
        );
    }
    let parts = plan.segments(src.duration, append.as_ref().map(|t| t.duration))?;
    let tmp = tempfile::Builder::new()
        .prefix(".audition-")
        .tempdir_in(&lib.dir)?;
    let mut results = vec![];
    for (i, part) in parts.iter().enumerate() {
        let dest = tmp.path().join(format!("{}.flac", i + 1));
        plan.render(&src, append.as_ref(), part, &dest)?;
        let mut result = audio::inspect(&dest)?;
        if (result.duration - part.seconds).abs() > 0.25 {
            bail!("Rendered duration differs from the selection. Check the original file.");
        }
        result.wave = audio::waveform(&result)?;
        result.meta = src.meta.clone();
        result.meta.rating = 0;
        result.meta.favorite = false;
        result.meta.review.clear();
        result.meta.cues.clear();
        let mut title = if plan.title.trim().is_empty() {
            format!(
                "{} · Edit",
                src.meta.title.chars().take(140).collect::<String>()
            )
        } else {
            plan.title.trim().to_owned()
        };
        if parts.len() > 1 {
            title.push_str(&format!(" · {:02}", i + 1));
        }
        result.meta.title = title.clone();
        result.source = "edit".into();
        result.recipe = src.recipe.clone();
        result.recipe.parent = Some(id);
        result.recipe.change = None;
        result.recipe.title = title;
        result.recipe.seconds = (result.duration.round() as u32).clamp(10, 600);
        result.edit = Some(Origin {
            plan: plan.clone(),
            part: (i + 1) as u8,
        });
        results.push(result);
    }
    Ok(Preview {
        token,
        parts: results,
        _temp: tmp,
    })
}

impl Preview {
    pub fn save(&self, lib: &Library) -> Result<Value> {
        let group = if self.parts[0].stem.is_some() {
            "Stems"
        } else {
            "Edits"
        };
        let music = lib.config()?.music.join(group);
        fs::create_dir_all(&music)?;
        let title = &self.parts[0].meta.title;
        let base = if group == "Stems" {
            title
                .rsplit_once(" · ")
                .map(|(name, _)| name)
                .unwrap_or(title)
        } else {
            title
        };
        let dest = music.join(format!("{} - {}", audio::safe_name(base), now()));
        let stage = folder::prepare(&dest)?;
        let mut completed = vec![];
        for (i, part) in self.parts.iter().enumerate() {
            let name = format!("{} - {}.flac", i + 1, audio::safe_name(&part.meta.title));
            let out = audio::export(part, &stage.path().join(&name), &lib.dir)?;
            let mut ready = part.clone();
            ready.path = dest.join(name);
            ready.bytes = out.metadata()?.len();
            ready.added = now();
            completed.push(ready);
        }
        let tx = lib.db.unchecked_transaction()?;
        let mut ids = vec![];
        for t in completed.iter().rev() {
            let id = store_new(&tx, t)?.context("A track already uses this file path.")?;
            ids.push(id);
        }
        ids.reverse();
        let dir = folder::publish(stage, &dest)?;
        tx.commit()
            .context("The audio was saved but could not be indexed. Import the output folder.")?;
        Ok(json!({"directory":dir,"ids":ids}))
    }
}
