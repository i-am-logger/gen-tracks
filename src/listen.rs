//! Non-destructive two-source auditioning. Use precisely the same time range
//! for both integrated loudness measurements and for the UI's playhead.
use crate::{audio, library::Library};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{
    path::Path,
    process::{Command, Stdio},
};

/// Silence and very short clips may have no measurable gated loudness.
pub fn loudness(path: &Path, start: f64, length: f64) -> Result<Option<f64>> {
    ensure!(
        start.is_finite() && start >= 0. && length.is_finite() && length > 0.,
        "Invalid audio range."
    );
    let output = Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-hide_banner",
            "-nostats",
            "-protocol_whitelist",
            "file,pipe",
            "-ss",
        ])
        .arg(format!("{start:.6}"))
        .arg("-i")
        .arg(path)
        .args(["-map", "0:a:0", "-af"])
        .arg(format!(
            "atrim=duration={length:.6},ebur128=framelog=verbose"
        ))
        .args(["-f", "null", "-"])
        .stdin(Stdio::null())
        .output()
        .context("Install FFmpeg to measure loudness.")?;
    ensure!(
        output.status.success(),
        "Could not measure the audio in {}.",
        path.display()
    );
    integrated(&output.stderr)
}

pub fn integrated(summary: &[u8]) -> Result<Option<f64>> {
    let level = String::from_utf8_lossy(summary)
        .lines()
        .rev()
        .find_map(|line| {
            line.trim()
                .strip_prefix("I:")?
                .split_whitespace()
                .next()?
                .parse::<f64>()
                .ok()
        })
        .context("FFmpeg did not return an integrated loudness measurement.")?;
    Ok((level.is_finite() && level > -70.).then_some(level))
}

pub fn compare(lib: &Library, first: i64, second: Option<i64>, token: u64) -> Result<Value> {
    ensure!(Some(first) != second, "Choose two different takes.");
    let a = lib.track(first)?;
    let (b, offset, excerpt) = if let Some(id) = second {
        (lib.track(id)?, 0., false)
    } else {
        let r = a
            .recipe
            .reference
            .as_ref()
            .context("This track has no reference.")?;
        let mut t = audio::inspect(&r.path)?;
        t.wave = audio::waveform(&t)?;
        if !r.title.is_empty() {
            t.meta.title = r.title.clone();
        }
        (t, r.offset.unwrap_or_default() as f64, r.offset.is_some())
    };
    let length = a
        .duration
        .min(b.duration - offset)
        .min(if excerpt { 30. } else { f64::INFINITY });
    ensure!(length > 0., "The chosen excerpt is outside the audio file.");
    let levels = [
        loudness(&a.path, 0., length)?,
        loudness(&b.path, offset, length)?,
    ];
    Ok(
        json!({"event":"audition","token":token,"reference":second.is_none().then_some(b),
              "offset":offset,"duration":length,"levels":levels}),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn uses_thirty_seconds_at_the_reference_offset_without_changing_history() -> Result<()> {
        let d = tempfile::tempdir()?;
        let path = d.path().join("recording.flac");
        let other = d.path().join("test.flac");
        ensure!(
            Command::new("ffmpeg")
                .args([
                    "-v",
                    "error",
                    "-f",
                    "lavfi",
                    "-i",
                    "sine=frequency=320:duration=41:sample_rate=16000"
                ])
                .arg(&path)
                .status()?
                .success(),
            "Test fixture failed"
        );
        std::fs::copy(&path, &other)?;
        let db = Library::open(d.path())?;
        let mut t = audio::inspect(&path)?;
        t.recipe.reference = Some(crate::domain::Reference {
            path: other.clone(),
            title: "Excerpt".into(),
            offset: Some(10),
        });
        let a = db.add_track(&t)?.unwrap();
        let b = db.add_track(&audio::inspect(&other)?)?.unwrap();
        let excerpt = compare(&db, a, None, 5)?;
        assert_eq!(excerpt["offset"], 10.);
        assert_eq!(excerpt["duration"], 30.);
        assert_eq!(excerpt["reference"]["meta"]["title"], "Excerpt");
        let both = compare(&db, a, Some(b), 6)?;
        assert_eq!(both["offset"], 0.);
        assert_eq!(both["duration"], 41.);
        assert_eq!(both["levels"][0], both["levels"][1]);
        assert!(both["reference"].is_null());
        assert!(compare(&db, a, Some(a), 7).is_err());
        assert!(compare(&db, b, None, 8).is_err());
        assert_eq!(db.track(a)?.plays, 0);
        Ok(())
    }

    #[test]
    fn silence_and_gain_on_selected_ranges() -> Result<()> {
        let d = tempfile::tempdir()?;
        let path = d.path().join("level check.wav");
        ensure!(Command::new("ffmpeg").args(["-v","error","-f","lavfi","-i",
            "sine=frequency=1000:duration=3,volume='if(lt(t,1),0,if(lt(t,2),0.5,1))':eval=frame",
            "-ac","2"]).arg(&path).status()?.success(),"Test fixture failed");
        assert!(loudness(&path, 0., 0.9)?.is_none());
        let quiet = loudness(&path, 1.1, 0.8)?.unwrap();
        let normal = loudness(&path, 2.1, 0.8)?.unwrap();
        assert!((normal - quiet - 6.).abs() < 0.2, "{normal}, {quiet}");
        Ok(())
    }
}
