use crate::{
    audio,
    domain::{Track, model_name},
    folder,
    library::Library,
};
use anyhow::{Result, bail, ensure};
use std::{
    collections::{HashMap, HashSet},
    path::{Path, PathBuf},
};

fn filename(pattern: &str, t: &Track, number: usize) -> Result<String> {
    ensure!(
        !pattern.is_empty()
            && pattern.len() <= 512
            && !pattern.contains(['/', '\\'])
            && !pattern.chars().any(char::is_control),
        "Use a filename pattern without folders."
    );
    let mut result = String::new();
    let mut text = pattern;
    let m = &t.meta;
    // Expand tokens exactly once. Metadata containing braces is literal.
    while let Some((prefix, rest)) = text.split_once('{') {
        ensure!(!prefix.contains('}'), "Unexpected closing brace.");
        let Some((key, end)) = rest.split_once('}') else {
            bail!("Unclosed filename field.")
        };
        result.push_str(prefix);
        match key {
            "number" => result.push_str(&format!("{number:02}")),
            "id" => result.push_str(&t.id.to_string()),
            "title" => result.push_str(&m.title),
            "artist" => result.push_str(&m.artist),
            "album" => result.push_str(&m.album),
            "genre" => result.push_str(&m.genre),
            "model" => result.push_str(model_name(&t.recipe.model)),
            "seed" => {
                if let Some(n) = t.recipe.seed {
                    result.push_str(&n.to_string())
                }
            }
            "key" => result.push_str(&m.key),
            "bpm" => {
                if m.bpm > 0 {
                    result.push_str(&m.bpm.to_string())
                }
            }
            _ => bail!("Unknown filename field {{{key}}}."),
        }
        text = end;
    }
    ensure!(!text.contains('}'), "Unexpected closing brace.");
    result.push_str(text);
    Ok(audio::safe_name(&result))
}

pub fn export(
    lib: &Library,
    ids: &[i64],
    dest: &Path,
    format: &str,
    pattern: &str,
    progress: impl Fn(usize, usize),
) -> Result<PathBuf> {
    ensure!(!ids.is_empty(), "Choose tracks to export.");
    ensure!(
        matches!(format, "flac" | "wav" | "mp3" | "json"),
        "Choose FLAC, MP3, WAV or JSON."
    );
    let stage = folder::prepare(dest)?;
    let mut seen = HashSet::new();
    let mut names = HashSet::new();
    let mut next_suffix: HashMap<String, u32> = HashMap::new();
    let mut planned = Vec::with_capacity(ids.len());
    for (i, id) in ids.iter().enumerate() {
        ensure!(seen.insert(id), "Choose each track only once.");
        let track = lib.track(*id)?;
        ensure!(!track.meta.trashed, "Restore this track before exporting.");
        ensure!(
            format == "json" || track.path.is_file(),
            "Missing audio file {}",
            track.path.display()
        );
        let stem = filename(pattern, &track, i + 1)?;
        let mut name = stem.clone();
        let counter = next_suffix.entry(stem.to_lowercase()).or_insert(1);
        while !names.insert(name.to_lowercase()) {
            *counter += 1;
            name = format!("{stem} ({counter})");
        }
        planned.push((track, stage.path().join(format!("{name}.{format}"))));
    }
    for (i, (track, path)) in planned.iter().enumerate() {
        progress(i + 1, ids.len());
        audio::export(track, path, &lib.dir)?;
    }
    folder::publish(stage, dest)
}
