//! Portable copies of the exact recordings used in the master. A playlist
//! can be edited after rendering, so it is not the source of this manifest.
use crate::{audio, folder, library::Library};
use anyhow::{Context, Result, ensure};
use std::{
    fmt::Write,
    fs,
    path::{Path, PathBuf},
};

fn line(text: &str) -> String {
    text.replace(['\r', '\n', '\t'], " ").replace('"', "'")
}

pub fn export(
    lib: &Library,
    id: i64,
    path: &Path,
    format: &str,
    progress: impl Fn(usize, usize),
) -> Result<PathBuf> {
    ensure!(
        matches!(format, "flac" | "wav" | "mp3"),
        "Choose FLAC, WAV or MP3."
    );
    let master = lib.track(id)?;
    let set = master
        .dj
        .as_ref()
        .context("Choose the continuous DJ mix.")?;
    ensure!(!master.meta.trashed, "Restore this mix before exporting.");
    let stage = folder::prepare(path)?;
    let dir = stage.path();
    let folder = dir.join("Tracks");
    fs::create_dir(&folder)?;
    let mut playlist = String::from("#EXTM3U\n");
    let mut sheet = format!(
        "TITLE \"{}\"\nFILE \"Mix.{format}\" {}\n",
        line(&master.meta.title),
        if format == "mp3" { "MP3" } else { "WAVE" }
    );
    let mut list = String::new();
    let total = set.cues.len() + 1;
    for (index, cue) in set.cues.iter().enumerate() {
        let number = index + 1;
        progress(number, total);
        let source = lib.track(cue.track)?;
        ensure!(
            !source.meta.trashed,
            "Restore “{}” before exporting.",
            source.meta.title
        );
        let name = format!(
            "{number:02} - {}.{format}",
            audio::safe_name(&source.meta.title)
        );
        audio::export(&source, &folder.join(&name), &lib.dir)?;
        let title = line(&source.meta.title);
        writeln!(
            &mut playlist,
            "#EXTINF:{:.3},{title}\nTracks/{name}",
            source.duration
        )?;
        let ticks = (cue.start * 75.).round() as usize;
        writeln!(
            &mut sheet,
            "  TRACK {number:02} AUDIO\n    TITLE \"{title}\"\n    INDEX 01 {:02}:{:02}:{:02}",
            ticks / 4500,
            ticks / 75 % 60,
            ticks % 75
        )?;
        let time = cue.start.floor() as usize;
        writeln!(
            &mut list,
            "{:02}:{:02}:{:02}  {title}",
            time / 3600,
            time / 60 % 60,
            time % 60
        )?;
    }
    progress(total, total);
    audio::export(&master, &dir.join(format!("Mix.{format}")), &lib.dir)?;
    fs::write(dir.join("Tracks.m3u8"), playlist)?;
    fs::write(dir.join("Mix.cue"), sheet)?;
    fs::write(dir.join("Tracklist.txt"), list)?;
    folder::publish(stage, path)
}
