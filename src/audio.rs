use crate::domain::{Metadata, Recipe, Track, model_name, now};
use anyhow::{Context, Result, bail, ensure};
use serde_json::Value;
use std::{
    fs,
    io::{Read, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
};

pub fn audio_file(path: &Path) -> bool {
    matches!(
        path.extension()
            .unwrap_or_default()
            .to_string_lossy()
            .to_lowercase()
            .as_str(),
        "flac"
            | "wav"
            | "wave"
            | "mp3"
            | "m4a"
            | "ogg"
            | "opus"
            | "aac"
            | "aiff"
            | "aif"
            | "wma"
            | "alac"
            | "oga"
    )
}
fn tag(tags: &Value, key: &str) -> String {
    tags.as_object()
        .and_then(|m| m.iter().find(|(k, _)| k.eq_ignore_ascii_case(key)))
        .and_then(|(_, v)| v.as_str())
        .unwrap_or("")
        .trim()
        .chars()
        .take(8192)
        .collect()
}

pub fn inspect(path: &Path) -> Result<Track> {
    let path = path
        .canonicalize()
        .with_context(|| format!("Missing file {}", path.display()))?;
    let bytes = path.metadata()?.len();
    ensure!(
        path.is_file() && bytes > 0,
        "Expected a non-empty audio file."
    );
    let out = Command::new("ffprobe")
        .args([
            "-v",
            "error",
            "-protocol_whitelist",
            "file,pipe",
            "-show_entries",
            concat!(
                "stream=index,codec_type,sample_rate,channels,codec_name,duration:",
                "stream_disposition=attached_pic:format=duration:format_tags:stream_tags"
            ),
            "-of",
            "json",
        ])
        .arg(&path)
        .stdin(Stdio::null())
        .output()
        .context("Could not start ffprobe. Install FFmpeg.")?;
    ensure!(
        out.status.success(),
        "Can't read {}. {}",
        path.display(),
        String::from_utf8_lossy(&out.stderr).trim()
    );
    let probe: Value = serde_json::from_slice(&out.stdout)?;
    let format = &probe["format"];
    let streams = probe["streams"]
        .as_array()
        .context("Missing media streams.")?;
    let stream = streams
        .iter()
        .find(|s| s["codec_type"] == "audio")
        .context("No playable audio found.")?;
    let attached_picture = streams
        .iter()
        .find(|s| s["codec_type"] == "video" && s["disposition"]["attached_pic"] == 1)
        .and_then(|s| s["index"].as_u64());
    let duration: f64 = format["duration"]
        .as_str()
        .or_else(|| stream["duration"].as_str())
        .and_then(|s| s.parse().ok())
        .context("Audio duration could not be read.")?;
    ensure!(
        duration.is_finite() && duration > 0.0 && stream.is_object(),
        "No playable audio found."
    );
    let get = |k: &str| {
        let t = tag(&format["tags"], k);
        if t.is_empty() {
            tag(&stream["tags"], k)
        } else {
            t
        }
    };
    let name = path
        .file_stem()
        .unwrap_or_default()
        .to_string_lossy()
        .replace('_', " ");
    let mut title = get("title");
    if title.is_empty() {
        title = name.trim().into();
    }
    if title.is_empty() {
        title = "Untitled".into();
    }
    let bpm = get("bpm").parse().unwrap_or(0);
    let genre = get("genre");
    let key = get("initialkey");
    let cover = cover_for(&genre, &title);
    let meta = Metadata {
        kind: match genre.trim().to_lowercase().as_str() {
            "spoken word" | "speech" | "voice-over" | "audiobook" | "station id" | "radio id" => {
                "speech"
            }
            "podcast" | "radio show" => "show",
            _ => "",
        }
        .into(),
        title: title.chars().take(240).collect(),
        genre: genre.chars().take(80).collect(),
        bpm,
        key,
        cover,
        artist: get("artist"),
        album: get("album"),
        tags: get("keywords"),
        notes: get("comment"),
        ..Default::default()
    };
    let lyrics = get("lyrics");
    let recipe = Recipe {
        model: String::new(),
        instrumental: lyrics.is_empty(),
        lyrics,
        seconds: duration.round().clamp(10., 600.) as u32,
        title: meta.title.clone(),
        genre: meta.genre.clone(),
        bpm: meta.bpm,
        key: meta.key.clone(),
        ..Default::default()
    };
    Ok(Track {
        path,
        bytes,
        added: now(),
        duration,
        source: "import".into(),
        meta,
        recipe,
        format: stream["codec_name"]
            .as_str()
            .unwrap_or("audio")
            .to_uppercase(),
        sample_rate: stream["sample_rate"]
            .as_str()
            .and_then(|s| s.parse().ok())
            .unwrap_or_default(),
        channels: stream["channels"].as_u64().unwrap_or(0) as u8,
        attached_picture,
        ..Default::default()
    })
}

// The RMS of small windows keeps quiet sections visible at library scale.
// Stream PCM in bounded chunks so long recordings never fill application memory.
pub fn waveform(track: &Track) -> Result<String> {
    const BINS: usize = 240;
    const RATE: usize = 2000;
    let mut child = Command::new("ffmpeg")
        .args([
            "-v",
            "error",
            "-nostdin",
            "-protocol_whitelist",
            "file,pipe",
            "-i",
        ])
        .arg(&track.path)
        .args([
            "-map", "0:a:0", "-ac", "1", "-ar", "2000", "-f", "s16le", "pipe:1",
        ])
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .spawn()
        .context("Could not start FFmpeg.")?;
    let mut stream = child.stdout.take().unwrap();
    let target = (track.duration * RATE as f64).round().max(1.) as usize;
    let mut sum = [0_f64; BINS];
    let mut count = [0_u64; BINS];
    let mut index = 0usize;
    let mut buf = [0u8; 32769];
    let mut carry = 0;
    loop {
        let n = stream.read(&mut buf[carry..])?;
        if n == 0 {
            break;
        }
        let total = carry + n;
        for pair in buf[..total].as_chunks::<2>().0 {
            let v = i16::from_le_bytes([pair[0], pair[1]]) as f64;
            let bin = (index * BINS / target).min(BINS - 1);
            count[bin] += 1;
            sum[bin] += v * v;
            index += 1;
        }
        carry = total % 2;
        if carry == 1 {
            buf[0] = buf[total - 1];
        }
    }
    ensure!(
        child.wait()?.success() && index > 0,
        "Cannot decode {}.",
        track.path.display()
    );
    let mut rms = [0.0f64; BINS];
    for i in 0..BINS {
        rms[i] = (sum[i] / count[i].max(1) as f64).sqrt();
    }
    let peak = rms.iter().cloned().fold(1.0, f64::max);
    Ok(rms
        .into_iter()
        .map(|v| char::from(48 + ((v / peak).powf(0.8) * 74.0).round() as u8))
        .collect())
}

pub fn cover_for(genre: &str, title: &str) -> u8 {
    let key = format!("{genre} {title}").to_lowercase();
    for (needle, cover) in [
        ("jazz", 0),
        ("techno", 1),
        ("chill", 2),
        ("folk", 3),
        ("synth", 4),
        ("rock", 5),
        ("lo-fi", 6),
        ("ambient", 7),
        ("soul", 8),
        ("cinematic", 9),
        ("piano", 10),
        ("wave", 11),
        ("classical", 12),
        ("dance", 13),
        ("pop", 14),
        ("house", 15),
    ] {
        if key.contains(needle) {
            return cover;
        }
    }
    key.bytes()
        .fold(0u8, |a, v| a.wrapping_mul(31).wrapping_add(v))
        % 16
}

pub fn check_reference(reference: &crate::domain::Reference) -> Result<Track> {
    let input = inspect(&reference.path)?;
    if let Some(start) = reference.offset {
        ensure!(
            f64::from(start) + 30.0 <= input.duration,
            "The reference needs 30 seconds of audio from the selected start. Choose an earlier start or use the whole track."
        );
    }
    Ok(input)
}

pub fn prepare_reference(reference: &crate::domain::Reference, dest: &Path) -> Result<()> {
    // A queued recording might have been moved or replaced since preflight.
    let input = check_reference(reference)?;
    let mut cmd = Command::new("ffmpeg");
    cmd.args([
        "-nostdin",
        "-v",
        "error",
        "-protocol_whitelist",
        "file,pipe",
    ]);
    if let Some(start) = reference.offset {
        cmd.arg("-ss").arg(start.to_string());
    }
    cmd.arg("-i").arg(&input.path);
    if reference.offset.is_some() {
        cmd.args(["-t", "30"]);
    }
    let result = cmd
        .args([
            "-map",
            "0:a:0",
            "-vn",
            "-ac",
            "2",
            "-ar",
            "48000",
            "-c:a",
            "pcm_s16le",
        ])
        .arg(dest)
        .output()?;
    ensure!(
        result.status.success(),
        "Could not prepare the reference. {}",
        String::from_utf8_lossy(&result.stderr)
    );
    Ok(())
}

pub fn safe_name(title: &str) -> String {
    let text: String = title
        .chars()
        .map(|c| {
            if c.is_control() || matches!(c, '/' | '\\' | ':' | '?' | '*' | '"' | '<' | '>' | '|') {
                '_'
            } else {
                c
            }
        })
        .take(90)
        .collect();
    let s = text.trim_matches([' ', '.']);
    if s.is_empty() {
        "Track".into()
    } else {
        s.chars()
            .scan(0usize, |n, c| {
                *n += c.len_utf8();
                (*n <= 170).then_some(c)
            })
            .collect()
    }
}

fn encode_to(track: &Track, dest: &Path, format: &str, library: &Path) -> Result<()> {
    let mut cmd = Command::new("ffmpeg");
    cmd.args([
        "-nostdin",
        "-hide_banner",
        "-v",
        "error",
        "-y",
        "-protocol_whitelist",
        "file,pipe",
        "-i",
    ])
    .arg(&track.path);
    let m = &track.meta;
    let preset;
    if matches!(format, "flac" | "mp3") {
        let cover = if m.artwork.is_empty() {
            preset = crate::artwork::builtin(m.cover)?;
            preset.path().to_path_buf()
        } else {
            crate::artwork::file(library, &m.artwork)?
        };
        cmd.args(["-protocol_whitelist", "file,pipe", "-i"])
            .arg(cover)
            .args([
                "-map",
                "0:a:0",
                "-map",
                "1:v:0",
                "-c:v",
                "copy",
                "-disposition:v:0",
                "attached_pic",
                "-metadata:s:v:0",
                "comment=Cover (front)",
            ]);
    } else {
        cmd.args(["-map", "0:a:0", "-vn"]);
    }
    cmd.args(["-map_metadata", "-1"]);
    let bpm = if m.bpm == 0 {
        String::new()
    } else {
        m.bpm.to_string()
    };
    for (key, value) in [
        ("title", &m.title),
        ("artist", &m.artist),
        ("album", &m.album),
        ("genre", &m.genre),
        ("bpm", &bpm),
        ("initialkey", &m.key),
        ("comment", &m.notes),
        ("keywords", &m.tags),
        ("lyrics", &track.recipe.lyrics),
    ] {
        if !value.is_empty() {
            cmd.arg("-metadata").arg(format!("{key}={value}"));
        }
    }
    if !track.recipe.model.is_empty() {
        cmd.arg("-metadata")
            .arg(format!("model={}", model_name(&track.recipe.model)));
    }
    match format {
        "mp3" => cmd.args(["-c:a", "libmp3lame", "-b:a", "320k"]),
        "wav" => cmd.args(["-c:a", "pcm_s24le"]),
        "flac" if track.format == "FLAC" => cmd.args(["-c:a", "copy"]),
        "flac" => cmd.args(["-c:a", "flac"]),
        _ => bail!("Use FLAC, MP3, WAV or JSON for export."),
    };
    let result = cmd
        .args(["-f", format])
        .arg(dest)
        .output()
        .context("Could not run FFmpeg.")?;
    ensure!(
        result.status.success(),
        "FFmpeg could not export the file. {}",
        String::from_utf8_lossy(&result.stderr).trim()
    );
    ensure!(dest.metadata()?.len() > 0, "The rendered file was empty.");
    Ok(())
}

// Build the complete copy on the destination filesystem and commit only if
// nothing else has claimed that name in the meantime.
pub fn export(track: &Track, path: &Path, library: &Path) -> Result<PathBuf> {
    let path = std::path::absolute(path)?;
    ensure!(
        !path.try_exists()?,
        "{} exists. Choose a new filename to keep both copies.",
        path.display()
    );
    let format = path
        .extension()
        .unwrap_or_default()
        .to_string_lossy()
        .to_lowercase();
    let mut temp = tempfile::NamedTempFile::new_in(path.parent().context("No output directory.")?)?;
    if format == "lrc" {
        ensure!(
            !track.meta.cues.is_empty(),
            "Add timed lyrics before exporting LRC."
        );
        temp.write_all(crate::lyrics::format(&track.meta.cues).as_bytes())?;
    } else if format == "json" {
        let mut data = serde_json::json!({"metadata":track.meta,"recipe":track.recipe,"edit":track.edit,"stem":track.stem,"duration":track.duration, "format":track.format});
        if let Some(set) = &track.dj {
            data["dj"] = serde_json::to_value(set)?;
        }
        temp.write_all(&serde_json::to_vec_pretty(&data)?)?;
    } else {
        encode_to(track, temp.path(), &format, library)?;
    }
    temp.as_file().sync_all()?;
    temp.persist_noclobber(&path)?;
    Ok(path)
}

pub fn publish(mut t: Track, dir: &Path, job: i64, library: &Path) -> Result<Track> {
    fs::create_dir_all(dir)?;
    let slug = safe_name(&t.meta.title);
    let mut path = dir.join(format!("{slug}.flac"));
    if path.try_exists()? {
        path = dir.join(format!("{slug} - {job}-{}.flac", now()));
    }
    t.path = export(&t, &path, library)?.canonicalize()?;
    t.bytes = t.path.metadata()?.len();
    Ok(t)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn tags_survive_export_and_original_is_untouched() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let path = dir.path().join("in.wav");
        let out = Command::new("ffmpeg")
            .args([
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=220:duration=0.3",
            ])
            .arg(&path)
            .output()?;
        assert!(out.status.success());
        let original = fs::read(&path)?;
        let mut t = inspect(&path)?;
        t.meta.title = "夜 · 01".into();
        t.meta.genre = "Downtempo".into();
        t.meta.artist = "Local artist".into();
        t.meta.bpm = 114;
        assert_eq!(waveform(&t)?.len(), 240);
        for ext in ["mp3", "flac", "wav", "json"] {
            let dest = dir.path().join(format!("song.{ext}"));
            export(&t, &dest, dir.path())?;
            assert!(export(&t, &dest, dir.path()).is_err());
            if ext != "json" {
                let copy = inspect(&dest)?;
                assert_eq!(copy.meta.title, t.meta.title);
                assert_eq!(copy.meta.artist, t.meta.artist);
                assert_eq!(copy.meta.genre, t.meta.genre);
                if ext != "wav" {
                    assert_eq!(copy.meta.bpm, t.meta.bpm);
                    let picture = copy.attached_picture.context("Missing cover art")?;
                    let id = crate::artwork::cache(dir.path(), &dest, Some(picture))?;
                    assert!(crate::artwork::file(dir.path(), &id)?.is_file());
                }
            }
        }
        assert!(export(&t, &path, dir.path()).is_err());
        assert_eq!(original, fs::read(&path)?);
        assert!(!safe_name("/../bad\n你").contains('/'));
        Ok(())
    }
}
