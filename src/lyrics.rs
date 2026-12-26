//! Timed lyrics are library metadata independent of the generation recipe.
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};

#[derive(Serialize, Deserialize, Clone, Debug, PartialEq, Eq)]
#[serde(deny_unknown_fields)]
pub struct Cue {
    pub ms: u32,
    pub text: String,
}

pub fn read(path: &std::path::Path) -> Result<String> {
    use std::io::Read;
    let mut text = String::new();
    ensure!(path.is_file(), "Select a local text file.");
    std::fs::File::open(path)?
        .take(262145)
        .read_to_string(&mut text)
        .context("Use a UTF-8 lyric file.")?;
    ensure!(
        text.len() <= 262144 && !text.contains('\0'),
        "Use a UTF-8 lyric file under 256 KiB."
    );
    Ok(text.trim_start_matches('\u{feff}').replace("\r\n", "\n"))
}

fn timestamp(raw: &str) -> Option<u32> {
    let (minute, time) = raw.split_once(':')?;
    let (seconds, fraction) = time.split_once(['.', ':']).unwrap_or((time, ""));
    if minute.is_empty()
        || seconds.is_empty()
        || seconds.len() > 2
        || fraction.len() > 3
        || ![minute, seconds, fraction]
            .iter()
            .all(|s| s.bytes().all(|c| c.is_ascii_digit()))
    {
        return None;
    }
    let seconds = seconds.parse::<u32>().ok()?;
    if seconds >= 60 {
        return None;
    }
    let ms = fraction.parse::<u32>().unwrap_or_default() * 10u32.pow(3 - fraction.len() as u32);
    minute
        .parse::<u32>()
        .ok()?
        .checked_mul(60000)?
        .checked_add(seconds * 1000 + ms)
}

pub fn parse(text: &str) -> Result<Vec<Cue>> {
    ensure!(text.len() <= 262144, "Keep timed lyrics under 256 KiB.");
    let mut result = vec![];
    let mut offset = 0i64;
    for (n, line) in text.trim_start_matches('\u{feff}').lines().enumerate() {
        let mut rest = line.trim();
        if rest.is_empty() {
            continue;
        }
        let mut times = vec![];
        while let Some((raw, tail)) = rest.strip_prefix('[').and_then(|s| s.split_once(']')) {
            if let Some(ms) = timestamp(raw) {
                times.push(ms)
            } else if times.is_empty() && raw.starts_with("offset:") {
                offset = raw[7..]
                    .trim()
                    .parse::<i32>()
                    .context("Invalid LRC offset.")? as i64;
            } else if times.is_empty()
                && raw.split_once(':').is_some_and(|(tag, _)| {
                    matches!(
                        tag.to_lowercase().as_str(),
                        "ar" | "al"
                            | "ti"
                            | "au"
                            | "by"
                            | "re"
                            | "ve"
                            | "length"
                            | "la"
                            | "tool"
                            | "id"
                    )
                })
            {
                // LRC headers never overwrite artist, title or album metadata.
            } else {
                break;
            }
            rest = tail.trim_start();
        }
        if rest.is_empty() && times.is_empty() {
            continue;
        }
        ensure!(
            !times.is_empty(),
            "Add a timestamp to line {} using [mm:ss.xx].",
            n + 1
        );
        ensure!(
            rest.len() <= 4096 && times.len() + result.len() <= 4000,
            "Shorten the timed lyrics."
        );
        for ms in times {
            result.push(Cue {
                ms,
                text: rest.to_string(),
            });
        }
    }
    ensure!(
        text.trim().is_empty() || !result.is_empty(),
        "No timed lyrics found."
    );
    for cue in &mut result {
        // Positive LRC offsets advance the text relative to playback.
        cue.ms = (i64::from(cue.ms) - offset).clamp(0, u32::MAX as i64) as u32;
    }
    result.sort_by_key(|c| c.ms);
    Ok(result)
}

pub fn validate(cues: &[Cue], duration: f64) -> Result<()> {
    ensure!(
        cues.len() <= 4000 && cues.iter().map(|c| c.text.len() + 14).sum::<usize>() <= 262144,
        "Keep timed lyrics under 256 KiB."
    );
    ensure!(
        cues.windows(2).all(|p| p[0].ms <= p[1].ms),
        "Keep timestamps in playback order."
    );
    for cue in cues {
        ensure!(
            cue.text.len() <= 4096 && !cue.text.contains(['\n', '\r', '\0']),
            "Invalid lyric line."
        );
        ensure!(
            f64::from(cue.ms) <= duration * 1000. + 0.51,
            "A lyric starts after the track ends."
        );
    }
    Ok(())
}

pub fn format(cues: &[Cue]) -> String {
    use std::fmt::Write;
    let mut output = String::new();
    for cue in cues {
        let _ = writeln!(
            output,
            "[{:02}:{:02}.{:03}]{}",
            cue.ms / 60000,
            cue.ms / 1000 % 60,
            cue.ms % 1000,
            cue.text
        );
    }
    output
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn repeat_stamps_headers_and_offset() -> Result<()> {
        let cues = parse("\u{feff}[ar:Studio]\n[00:25.42][01:22.1] A\n[00:00.101]B\n[offset:100]")?;
        assert_eq!(format(&cues), "[00:00.001]B\n[00:25.320]A\n[01:22.000]A\n");
        assert_eq!(parse(&format(&cues))?, cues);
        assert!(validate(&cues, 82.).is_ok());
        assert!(validate(&cues, 70.).is_err());
        for bad in [
            "plain",
            "[00:61.02]bad",
            "[00:02.1234]bad",
            "[9999999999:00]bad",
            "[ar:artist]",
        ] {
            assert!(parse(bad).is_err());
        }
        Ok(())
    }
}
