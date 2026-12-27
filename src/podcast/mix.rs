//! Sample-accurate show assembly. Only the current bed and voice are decoded.
//! Keep all work private until the complete master and its playlist are ready.
use super::{Kind, Placement, Project, Report, voice};
use crate::{
    audio,
    domain::{Track, now},
    folder,
    library::{Library, store_new},
    process::Worker,
};
use anyhow::{Context, Result, ensure};
use rusqlite::params;
use serde_json::{Value, json};
use std::{
    collections::BTreeMap,
    fs::{self, File},
    io::{BufReader, BufWriter, Read, Write},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::Duration,
};

const RATE: u64 = 48_000;
const LIMIT: u64 = RATE * 3 * 3600;
const FRAME: usize = 4;
const BLOCK: usize = 4096;

fn ffmpeg() -> Command {
    let mut cmd = Command::new("ffmpeg");
    cmd.args([
        "-v",
        "error",
        "-nostdin",
        "-xerror",
        "-protocol_whitelist",
        "file,pipe",
    ])
    .stdin(Stdio::null())
    .stdout(Stdio::null());
    cmd
}
fn run(lib: &Library, cmd: Command, report: &mut Report<'_>) -> Result<()> {
    let dir = tempfile::Builder::new()
        .prefix(".show-ffmpeg-")
        .tempdir_in(&lib.dir)?;
    let worker = Worker::spawn(cmd, dir, None)?;
    while worker.exited()?.is_none() {
        report("", 0.)?;
        thread::sleep(Duration::from_millis(45));
    }
    ensure!(
        worker.wait_success()?,
        "Could not process the audio. {}",
        worker.reason()
    );
    Ok(())
}

pub fn normalize_voice(
    lib: &Library,
    src: &Path,
    out: &Path,
    speed: f32,
    report: &mut Report<'_>,
) -> Result<()> {
    let mut cmd = ffmpeg();
    cmd.arg("-i")
        .arg(src)
        .args([
            "-map",
            "0:a:0",
            "-map_metadata",
            "-1",
            "-af",
            // loudnorm can emit a whole 2.9-second line as one frame,
            // larger than the FLAC block limit. Leave the last block unpadded.
            &format!("highpass=f=65,atempo={speed:.3},loudnorm=I=-16:TP=-2:LRA=7,aresample=24000,asetnsamples=n=2304:p=0"),
            "-ar",
            "24000",
            "-ac",
            "1",
            "-sample_fmt",
            "s16",
            "-c:a",
            "flac",
            "-metadata",
            "genre=Speech",
        ])
        .arg(out);
    run(lib, cmd, report)
}

struct Audio {
    source: BufReader<File>,
    frames: u64,
}
impl Audio {
    fn decode(
        lib: &Library,
        src: &Path,
        out: &Path,
        kind: Kind,
        report: &mut Report<'_>,
    ) -> Result<Self> {
        let mut cmd = ffmpeg();
        cmd.arg("-i")
            .arg(src)
            .args(["-map", "0:a:0", "-vn", "-map_metadata", "-1", "-t", "10801"]);
        match kind {
            Kind::Recording => {
                cmd.args(["-af", "highpass=f=65,loudnorm=I=-16:TP=-2:LRA=7"]);
            }
            Kind::Music => {
                cmd.args(["-af", "loudnorm=I=-18:TP=-2:LRA=9"]);
            }
            // Duplicate mono at unity gain instead of the default -3 dB pan.
            _ => {
                cmd.args(["-af", "pan=stereo|c0=c0|c1=c0"]);
            }
        }
        cmd.args(["-ar", "48000", "-ac", "2", "-f", "s16le"])
            .arg(out);
        run(lib, cmd, report)?;
        let f = File::open(out)?;
        let size = f.metadata()?.len();
        ensure!(
            size > 0 && size.is_multiple_of(FRAME as u64),
            "Could not read the whole audio clip."
        );
        let frames = size / FRAME as u64;
        ensure!(frames <= LIMIT, "Keep the episode under three hours.");
        // The descriptor stays open on Linux. Release the space as soon as
        // this block has been mixed, even on cancellation.
        fs::remove_file(out)?;
        Ok(Self {
            source: BufReader::new(f),
            frames,
        })
    }
}

fn gain(at: u64, start: u64, end: u64, reduced: f32) -> f32 {
    let t = if at < start {
        (start - at) as f32 / (RATE as f32 * 0.18)
    } else if at >= end {
        (at - end) as f32 / (RATE as f32 * 0.38)
    } else {
        0.
    }
    .min(1.);
    reduced + (1. - reduced) * t * t * (3. - 2. * t)
}

fn append(
    out: &mut impl Write,
    mut bed: Audio,
    mut overlay: Option<(u64, Audio)>,
    db: u8,
    report: &mut Report<'_>,
) -> Result<()> {
    let mut bytes = [0u8; FRAME * BLOCK];
    let mut other = [0u8; FRAME * BLOCK];
    let reduced = 10f32.powf(-f32::from(db) / 20.);
    let mut pos = 0;
    while pos < bed.frames {
        if pos % (BLOCK as u64 * 32) == 0 {
            report("", 0.)?;
        }
        let n = (bed.frames - pos).min(BLOCK as u64) as usize;
        let chunk = &mut bytes[..n * FRAME];
        bed.source.read_exact(chunk)?;
        if let Some((start, voice)) = &mut overlay {
            let end = *start + voice.frames;
            let a = (*start).saturating_sub(pos).min(n as u64) as usize;
            let b = end.saturating_sub(pos).min(n as u64) as usize;
            voice.source.read_exact(&mut other[a * FRAME..b * FRAME])?;
            for (i, frame) in chunk.as_chunks_mut::<FRAME>().0.iter_mut().enumerate() {
                let factor = gain(pos + i as u64, *start, end, reduced);
                if factor >= 1. && !(a..b).contains(&i) {
                    continue;
                }
                for ch in [0, 2] {
                    let sample = i16::from_le_bytes([frame[ch], frame[ch + 1]]) as f32;
                    let mut value = sample * factor;
                    if (a..b).contains(&i) {
                        let offset = i * FRAME + ch;
                        value += i16::from_le_bytes([other[offset], other[offset + 1]]) as f32;
                    }
                    // Smooth ceiling for an occasional coincident vocal and beat.
                    if value.abs() > 29000. {
                        value = value.signum()
                            * (29000. + 3300. * ((value.abs() - 29000.) / 3300.).tanh());
                    }
                    frame[ch..ch + 2].copy_from_slice(&(value.round() as i16).to_le_bytes());
                }
            }
        }
        out.write_all(chunk)?;
        pos += n as u64;
    }
    Ok(())
}

fn cue(index: usize, p: &Project, track: &Track, start: u64, length: u64) -> Value {
    let s = &p.segments[index];
    json!({"part":index+1,"kind":s.kind,"placement":s.placement,"title":track.meta.title,"speaker":track.meta.artist,
        "start":start as f64/RATE as f64,"end":(start+length) as f64/RATE as f64,"startFrame":start,
        "frames":length,"text":s.text,"citations":s.citations,"seed":track.recipe.seed})
}

fn combine(
    lib: &Library,
    p: &Project,
    tracks: &[Track],
    dir: &Path,
    report: &mut Report<'_>,
) -> Result<Vec<Value>> {
    let mut out = BufWriter::new(File::create(dir.join("mix.pcm"))?);
    let mut timeline = vec![];
    let mut frames = 0;
    let mut index = 0;
    while index < tracks.len() {
        report(
            "mixingShow",
            0.7 + 0.22 * index as f32 / tracks.len() as f32,
        )?;
        let s = &p.segments[index];
        let next = p
            .segments
            .get(index + 1)
            .filter(|n| n.placement != Placement::After);
        if index > 0
            && s.kind != Kind::Music
            && p.segments[index - 1].kind != Kind::Music
            && p.segments[index - 1].placement == Placement::After
        {
            let pause = u64::from(p.gap_ms) * RATE / 1000;
            out.write_all(&vec![0; pause as usize * FRAME])?;
            frames += pause;
        }
        let bed = Audio::decode(
            lib,
            &tracks[index].path,
            &dir.join("part.pcm"),
            s.kind,
            report,
        )?;
        ensure!(
            frames + bed.frames <= LIMIT,
            "Keep the episode under three hours."
        );
        timeline.push(cue(index, p, &tracks[index], frames, bed.frames));
        let overlay = if let Some(v) = next {
            index += 1;
            let speech = Audio::decode(
                lib,
                &tracks[index].path,
                &dir.join("voice.pcm"),
                v.kind,
                report,
            )?;
            let offset = u64::from(v.offset_ms) * RATE / 1000;
            ensure!(
                speech.frames + offset <= bed.frames,
                "Voice-over {} needs {:.1} seconds, but the music lasts {:.1}. Choose After track or shorten the voice-over.",
                index + 1,
                (speech.frames + offset) as f64 / RATE as f64,
                bed.frames as f64 / RATE as f64
            );
            let at = if v.placement == Placement::Intro {
                offset
            } else {
                bed.frames - speech.frames - offset
            };
            timeline.push(cue(index, p, &tracks[index], frames + at, speech.frames));
            Some((at, speech))
        } else {
            None
        };
        frames += bed.frames;
        append(&mut out, bed, overlay, p.duck_db, report)?;
        index += 1;
    }
    out.flush()?;
    Ok(timeline)
}

fn transcript(p: &Project, timeline: &[Value]) -> String {
    let mut text = format!("{}\n\n", p.title.trim());
    for c in timeline {
        let at = c["startFrame"].as_u64().unwrap_or_default() * 1000 / RATE;
        let words = c["text"].as_str().unwrap_or_default();
        let line = if words.is_empty() {
            format!("[{}]", c["title"].as_str().unwrap_or_default())
        } else {
            format!("{}: {}", c["speaker"].as_str().unwrap_or_default(), words)
        };
        let mut refs = String::new();
        for id in c["citations"].as_array().into_iter().flatten() {
            refs += &format!(" [{id}]");
        }
        text += &format!(
            "{:02}:{:02}:{:02}.{:03}  {line}{refs}\n\n",
            at / 3600000,
            (at / 60000) % 60,
            (at / 1000) % 60,
            at % 1000
        );
    }
    for (i, s) in p.sources.iter().enumerate() {
        text += &format!("[{}] {}  {}\n{}\n", i + 1, s.title, s.published, s.url);
    }
    text
}

fn published_path(stage: &Path, folder: &Path, track: &mut Track) -> Result<()> {
    track.path = folder.join(track.path.strip_prefix(stage)?);
    Ok(())
}

fn save(
    lib: &Library,
    p: &Project,
    stage: tempfile::TempDir,
    folder: &Path,
    tracks: &mut [Track],
    mut master: Track,
    mut timeline: Vec<Value>,
) -> Result<Value> {
    let tx = lib.db.unchecked_transaction()?;
    let name = p.title.trim().chars().take(80).collect::<String>();
    let mut list = name.clone();
    let mut version = 1;
    while tx.execute("INSERT OR IGNORE INTO playlists(name) VALUES(?)", [&list])? == 0 {
        version += 1;
        list = format!("{name} ({version})");
    }
    let playlist = tx.last_insert_rowid();
    for (i, t) in tracks.iter_mut().enumerate() {
        let id = if matches!(p.segments[i].kind, Kind::Talk | Kind::Station) {
            published_path(stage.path(), folder, t)?;
            store_new(&tx, t)?.context("That voice clip is already in the library.")?
        } else {
            let original = lib.track(t.id)?;
            ensure!(
                !original.meta.trashed && original.path == t.path,
                "A source was removed during rendering. Restore it and try again."
            );
            t.id
        };
        timeline[i]["track"] = json!(id);
        // An ordinary playlist has one entry per track. Repeats stay intact
        // in the show master, project and sample-accurate timeline.
        tx.execute(
            "INSERT OR IGNORE INTO members(playlist,track,position) VALUES(?,?,?)",
            params![playlist, id, i + 1],
        )?;
    }
    published_path(stage.path(), folder, &mut master)?;
    let id = store_new(&tx, &master)?.context("That show is already in the library.")?;
    tx.execute(
        "INSERT INTO episodes(master,playlist,project,timeline) VALUES(?,?,?,?)",
        params![
            id,
            playlist,
            serde_json::to_string(p)?,
            serde_json::to_string(&timeline)?
        ],
    )?;
    fs::write(
        stage.path().join("timeline.json"),
        serde_json::to_vec_pretty(&timeline)?,
    )?;
    let published = folder::publish(stage, folder)?;
    if let Err(e) = tx.commit() {
        fs::remove_dir_all(published).context("Could not roll back the unpublished episode.")?;
        return Err(e.into());
    }
    Ok(
        json!({"master":id,"path":master.path,"duration":master.duration,"folder":folder,
        "timeline":timeline,"playlist":playlist,"name":list}),
    )
}

fn sources(lib: &Library, p: &Project) -> Result<BTreeMap<i64, Track>> {
    let mut found = BTreeMap::new();
    let mut seconds = 0.;
    for (i, s) in p.segments.iter().enumerate() {
        if !matches!(s.kind, Kind::Music | Kind::Recording) {
            continue;
        }
        if let std::collections::btree_map::Entry::Vacant(entry) = found.entry(s.track) {
            let t = lib
                .track(s.track)
                .with_context(|| format!("Choose a replacement for part {}.", i + 1))?;
            ensure!(
                !t.meta.trashed,
                "Restore {} from Trash or choose a different recording.",
                t.meta.title
            );
            let checked = audio::inspect(&t.path)?;
            ensure!(
                t.bytes == checked.bytes && (t.duration - checked.duration).abs() < 0.05,
                "The audio for {} changed. Check it in Media manager.",
                t.meta.title
            );
            entry.insert(t);
        }
        if s.placement == Placement::After {
            seconds += found[&s.track].duration;
        }
    }
    ensure!(seconds <= 10800., "Keep the episode under three hours.");
    Ok(found)
}

pub fn render(lib: &Library, p: &Project, report: &mut Report<'_>) -> Result<Value> {
    p.validate()?;
    report("checking", 0.005)?;
    let cfg = lib.config()?;
    cfg.validate()?;
    let found = sources(lib, p)?;
    let parent = cfg.music.join("Podcasts");
    fs::create_dir_all(&parent)?;
    let folder: PathBuf =
        parent
            .canonicalize()?
            .join(format!("{} · {}", audio::safe_name(&p.title), now()));
    let stage = folder::prepare(&folder)?;
    let clips = stage.path().join("Speech");
    let temp = tempfile::Builder::new()
        .prefix(".show-")
        .tempdir_in(&lib.dir)?;
    let dir = temp.path();
    let seeds = voice::synthesize(lib, p, dir, &mut |stage, value| {
        report(stage, 0.01 + value * 0.57)
    })?;
    let mut tracks = Vec::new();
    for (i, s) in p.segments.iter().enumerate() {
        report(
            "preparingSpeech",
            0.58 + 0.12 * i as f32 / p.segments.len() as f32,
        )?;
        if matches!(s.kind, Kind::Music | Kind::Recording) {
            tracks.push(found[&s.track].clone());
            continue;
        }
        fs::create_dir_all(&clips)?;
        let h = &p.hosts[s.host - 1];
        let genre = if s.kind == Kind::Station {
            "Station ID"
        } else {
            "Speech"
        };
        let title = format!(
            "{:02} · {} · {}",
            i + 1,
            h.name.trim(),
            if s.kind == Kind::Station {
                genre
            } else {
                p.title.trim()
            }
        );
        let dst = clips.join(format!("{}.flac", audio::safe_name(&title)));
        normalize_voice(lib, &voice::file(dir, i), &dst, h.speed, report)?;
        let mut t = audio::inspect(&dst)?;
        t.source = "voice".into();
        t.meta.title = title;
        t.meta.album = p.title.trim().into();
        t.meta.artist = h.name.trim().into();
        t.meta.genre = genre.into();
        t.meta.kind = "speech".into();
        t.meta.cover = audio::cover_for("Speech", &h.name);
        t.recipe.model = h.engine.clone();
        t.recipe.seed = seeds[i];
        t.recipe.same_seed = seeds[i].is_some() && p.seed.is_some();
        t.recipe.lyrics = s.text.clone();
        t.recipe.instrumental = false;
        t.recipe.title.clone_from(&t.meta.title);
        t.recipe.genre.clone_from(&t.meta.genre);
        t.recipe.prompt.clone_from(&p.topic);
        t.recipe.seconds = t.duration.ceil() as u32;
        t.wave = audio::waveform(&t)?;
        tracks.push(t);
    }
    let timeline = combine(lib, p, &tracks, dir, report)?;
    let transcript = transcript(p, &timeline);
    let path = stage
        .path()
        .join(format!("{}.flac", audio::safe_name(&p.title)));
    let genre = if p.segments.iter().any(|s| s.kind == Kind::Music) {
        "Radio show"
    } else {
        "Podcast"
    };
    let artist = p
        .hosts
        .iter()
        .enumerate()
        .filter(|(i, _)| {
            p.segments
                .iter()
                .any(|s| s.host == i + 1 && matches!(s.kind, Kind::Talk | Kind::Station))
        })
        .map(|(_, h)| h.name.trim())
        .collect::<Vec<_>>()
        .join(", ");
    let mut cmd = ffmpeg();
    cmd.args(["-f", "s16le", "-ar", "48000", "-ac", "2", "-i"])
        .arg(dir.join("mix.pcm"))
        .args([
            "-c:a",
            "flac",
            "-metadata",
            &format!("title={}", p.title.trim()),
            "-metadata",
            &format!("genre={genre}"),
            "-metadata",
            &format!("artist={artist}"),
            "-metadata",
            &format!("album={}", p.title.trim()),
        ])
        .arg(&path);
    report("encoding", 0.93)?;
    run(lib, cmd, report)?;
    let mut master = audio::inspect(&path)?;
    master.meta.kind = "show".into();
    master.meta.artist = artist;
    master.source = "podcast".into();
    master.recipe.prompt.clone_from(&p.topic);
    master.recipe.model = "podcast".into();
    master.recipe.instrumental = false;
    master.recipe.seconds = master.duration.ceil() as u32;
    master.recipe.lyrics = transcript.clone();
    master.wave = audio::waveform(&master)?;
    fs::write(stage.path().join("transcript.txt"), transcript)?;
    fs::write(
        stage.path().join("episode.json"),
        serde_json::to_vec_pretty(p)?,
    )?;
    report("saving", 0.99)?;
    save(lib, p, stage, &folder, &mut tracks, master, timeline)
}
