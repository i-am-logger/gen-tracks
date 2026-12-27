//! Work in integer stereo frames all the way through the mix. Decode one
//! file at a time, keeping only the current transition and small envelopes.
use super::{Cue, Set};
use crate::{
    audio,
    config::Config,
    domain::{Job, Metadata, Track},
    engine::Report,
    library::Library,
    listen,
    process::Worker,
};
use anyhow::{Context, Result, ensure};
use std::{
    io::{Read, Write},
    path::Path,
    process::{Command, Stdio},
};

const RATE: usize = 48_000;
const FRAME: usize = 8; // 2 x float32
const HOP: usize = RATE / 100;

#[derive(Debug)]
struct Scan {
    frames: usize,
    head: usize,
    tail: usize,
    gain: f64,
    attacks: Vec<f32>,
}

fn input(path: &Path) -> Command {
    let mut cmd = Command::new("ffmpeg");
    cmd.args([
        "-nostdin",
        "-hide_banner",
        "-nostats",
        "-xerror",
        "-threads",
        "1",
        "-protocol_whitelist",
        "file,pipe",
        "-i",
    ])
    .arg(path)
    .args(["-map", "0:a:0", "-vn"])
    .stdin(Stdio::null());
    cmd
}

fn scan(track: &Track) -> Result<Scan> {
    let source = audio::inspect(&track.path)?;
    ensure!(
        source.bytes == track.bytes && (source.duration - track.duration).abs() < 0.001,
        "The recording “{}” has changed. Restore the original file and retry the mix.",
        track.meta.title
    );
    ensure!(
        source.duration >= 2. && source.duration <= 900.,
        "Unexpected track length for “{}”.",
        track.meta.title
    );
    // Downsample after the meter. Keep stereo to avoid phase cancellation.
    let out = input(&source.path)
        .args([
            "-af",
            "aformat=channel_layouts=stereo,ebur128=framelog=verbose,aresample=4000",
            "-f",
            "s16le",
            "-t",
            "900",
            "pipe:1",
        ])
        .output()
        .context("Could not start FFmpeg to check the mix.")?;
    ensure!(
        out.status.success(),
        "Cannot measure “{}”.",
        track.meta.title
    );
    let lufs = listen::integrated(&out.stderr)?.with_context(|| {
        format!(
            "“{}” is silent. Replace the empty recording before mixing.",
            track.meta.title
        )
    })?;
    let rms: Vec<_> = out
        .stdout
        .as_chunks::<{ 40 * 2 * 2 }>()
        .0
        .iter()
        .map(|block| {
            (block
                .as_chunks::<2>()
                .0
                .iter()
                .map(|pair| f32::from(i16::from_le_bytes(*pair)).powi(2))
                .sum::<f32>()
                / 80.)
                .sqrt()
        })
        .collect();
    let peak = rms.iter().copied().fold(0.0, f32::max);
    let active = |x: &f32| *x > peak * 0.008;
    let first = rms
        .iter()
        .position(active)
        .context("No usable audio in this track.")?;
    let last = rms.iter().rposition(active).unwrap_or(first);
    let frames = (source.duration * RATE as f64).round() as usize
        - usize::from(source.sample_rate != RATE as u32) * 2;
    ensure!(
        rms.len().abs_diff(frames / HOP) <= 2,
        "Truncated recording “{}”. Restore the file and retry.",
        track.meta.title
    );
    let cap = (frames / 6).min(8 * RATE);
    let mut smooth = 0.;
    let attacks = rms
        .iter()
        .map(|&level| {
            let onset = (level - smooth).max(0.0);
            smooth = smooth * 0.65 + level * 0.35;
            onset
        })
        .collect();
    Ok(Scan {
        frames,
        head: (first.saturating_sub(4) * HOP).min(cap),
        tail: ((rms.len() - last).saturating_sub(6) * HOP).min(cap),
        gain: (-15. - lufs).clamp(-18., 12.),
        attacks,
    })
}

#[derive(Clone, Copy, Debug, Default)]
struct Clip {
    offset: usize,
    frames: usize,
    overlap: usize,
    start: usize,
}

// Compare short-window attacks around the seam. Move only the in-point
// within the spare material. Never move the planned end of the set, warp
// the recording or snap a quiet transition to an invented beat grid.
fn align(prev: &Scan, left: Clip, next: &Scan, right: &mut Clip, room: usize) {
    let hops = right.overlap / HOP;
    if hops < 50 || room < HOP {
        return;
    }
    let end = (left.offset + left.frames) / HOP;
    let Some(a) = prev.attacks.get(end - hops..end) else {
        return;
    };
    let aa = a.iter().map(|v| v * v).sum::<f32>();
    if aa < 1. {
        return;
    }
    let base = right.offset;
    let mut best = (0.23, 0);
    for delay in 0..=room / HOP {
        let start = base / HOP + delay;
        let Some(b) = next.attacks.get(start..start + hops) else {
            break;
        };
        let (mut ab, mut bb) = (0., 0.);
        for (x, y) in a.iter().zip(b) {
            ab += x * y;
            bb += y * y;
        }
        let score = ab / (aa * bb).max(1.).sqrt();
        if score > best.0 {
            best = (score, delay)
        }
    }
    right.offset += best.1 * HOP;
}

fn timeline(scans: &[Scan], target: usize, blend: usize, bpm: u16) -> Result<Vec<Clip>> {
    ensure!(scans.len() >= 2, "A mix needs at least two tracks.");
    let joins = scans.len() - 1;
    let raw = scans.iter().map(|s| s.frames).sum::<usize>();
    let min_overlap = RATE / 2;
    ensure!(
        raw >= target + joins * min_overlap,
        "The recordings are too short for this mix. Your playlist is saved. No extra cloud tracks were requested."
    );
    // Trim near-silence only as far as the actual recordings allow.
    let available = raw - target;
    let edges = scans.iter().map(|s| s.head + s.tail).sum::<usize>();
    let edge_budget = edges.min(available.saturating_sub(joins * 2 * RATE));
    let edge = |x: usize| x * edge_budget / edges.max(1);
    let lengths: Vec<_> = scans
        .iter()
        .map(|s| s.frames - edge(s.head) - edge(s.tail))
        .collect();
    let shortest = *lengths.iter().min().unwrap();
    let spare = lengths.iter().sum::<usize>() - target;
    let beat = 60 * RATE / usize::from(bpm.max(30));
    let margin = (spare / joins / 8).min(beat);
    let overlap = blend
        .min((spare / joins).saturating_sub(margin).max(min_overlap))
        .min(shortest / 3);
    ensure!(
        overlap >= RATE / 4,
        "A recording is too short to crossfade."
    );
    let mut discard = spare - overlap * joins;
    let mut capacity = lengths.iter().sum::<usize>() - 2 * overlap * scans.len();
    ensure!(
        discard <= capacity,
        "The set length is too short for these transitions."
    );
    let mut clips = Vec::with_capacity(scans.len());
    let mut start = 0;
    for (i, (s, length)) in scans.iter().zip(lengths).enumerate() {
        // Apportion the exact trim by usable length, carrying every remainder.
        let weight = length - 2 * overlap;
        let trim = discard * weight / capacity;
        discard -= trim;
        capacity -= weight;
        let room = trim.min(beat);
        let offset = edge(s.head) + if i == joins { trim - room } else { 0 };
        let mut clip = Clip {
            offset,
            frames: length - trim,
            overlap: if i == 0 { 0 } else { overlap },
            start,
        };
        if i > 0 {
            align(&scans[i - 1], clips[i - 1], s, &mut clip, room);
        }
        clips.push(clip);
        start += clip.frames - overlap;
    }
    ensure!(
        start + overlap == target,
        "Mix duration changed during planning."
    );
    Ok(clips)
}

// Equal-power fades keep unrelated material at a consistent perceived level.
// Hand off the low end separately around the midpoint to avoid doubled kicks.
fn blend(tail: &mut [u8], reader: &mut impl Read, writer: &mut impl Write) -> Result<()> {
    let frames = tail.len() / FRAME;
    let mut low = [[0f32; 2]; 2];
    let mut buf = [0u8; 32_768];
    let mut frame = 0;
    for block in tail.chunks_mut(buf.len()) {
        let incoming = &mut buf[..block.len()];
        reader.read_exact(incoming)?;
        for (dst, src) in block
            .as_chunks_mut::<FRAME>()
            .0
            .iter_mut()
            .zip(incoming.as_chunks::<FRAME>().0)
        {
            let f = frame as f32 / (frames - 1) as f32;
            let (b, a) = (f * std::f32::consts::FRAC_PI_2).sin_cos();
            let handoff = ((f - 0.35) / 0.3).clamp(0., 1.);
            let bass = handoff * handoff * (3. - 2. * handoff);
            for (ch, (x, y)) in dst
                .as_chunks_mut::<4>()
                .0
                .iter_mut()
                .zip(src.as_chunks::<4>().0)
                .enumerate()
            {
                let v = f32::from_le_bytes(*x);
                let w = f32::from_le_bytes(*y);
                // One-pole low pass at approximately 120 Hz.
                low[0][ch] += 0.0156 * (v - low[0][ch]);
                low[1][ch] += 0.0156 * (w - low[1][ch]);
                let value = a * (v - low[0][ch])
                    + b * (w - low[1][ch])
                    + (1. - bass) * low[0][ch]
                    + bass * low[1][ch];
                *x = value.to_le_bytes();
            }
            frame += 1;
        }
        writer.write_all(block)?;
    }
    Ok(())
}

fn encode(
    tracks: &[Track],
    scans: &[Scan],
    clips: &[Clip],
    output: &Path,
    target: usize,
    report: &mut Report<'_>,
) -> Result<()> {
    let mut command = Command::new("ffmpeg");
    // Run the limiter at twice the delivery rate to catch peaks between
    // samples. Compensate for lookahead before counting the two end fades.
    command
        .args([
            "-v", "error", "-nostdin", "-f", "f32le", "-ar", "48000", "-ac", "2", "-i", "pipe:0",
            "-af",
        ])
        .arg(format!(
            "aresample=96000,alimiter=limit=0.86:level=0:latency=1,aresample=48000,afade=t=in:ns=2400,afade=t=out:ss={}:ns=72000",
            target - 72_000
        ))
        .args([
            "-sample_fmt",
            "s32",
            "-c:a",
            "flac",
            "-compression_level",
            "5",
        ])
        .arg(output)
        .stdin(Stdio::piped())
        .stdout(Stdio::null());
    let mut encoder = Worker::spawn(command, tempfile::tempdir()?)?;
    let mut writer = encoder
        .child
        .stdin
        .take()
        .context("No audio encoder input.")?;
    let mut tail = vec![];
    let mut buffer = vec![0u8; RATE * FRAME];
    let mut written = 0;
    for (i, ((track, s), clip)) in tracks.iter().zip(scans).zip(clips).enumerate() {
        let mut cmd = input(&track.path);
        cmd.args(["-v", "error", "-af"])
            .arg(format!(
                "aresample=48000,atrim=start_sample={}:end_sample={},volume={:.3}dB",
                clip.offset,
                clip.offset + clip.frames,
                s.gain
            ))
            .args(["-ac", "2", "-ar", "48000", "-f", "f32le", "pipe:1"])
            .stdout(Stdio::piped());
        let mut decoder = Worker::spawn(cmd, tempfile::tempdir()?)?;
        let mut reader = decoder
            .child
            .stdout
            .take()
            .context("No audio decoder output.")?;
        ensure!(
            written == clip.start && tail.len() == clip.overlap * FRAME,
            "Invalid transition."
        );
        blend(&mut tail, &mut reader, &mut writer)?;
        written += clip.overlap;
        let next = clips.get(i + 1).map_or(0, |c| c.overlap);
        let mut remaining = clip.frames - clip.overlap - next;
        while remaining > 0 {
            let frames = remaining.min(RATE);
            let chunk = &mut buffer[..frames * FRAME];
            reader
                .read_exact(chunk)
                .with_context(|| format!("Could not finish decoding “{}”.", track.meta.title))?;
            writer.write_all(chunk)?;
            remaining -= frames;
            written += frames;
            report("mixing", 0.24 + 0.68 * written as f32 / target as f32)?;
        }
        tail.resize(next * FRAME, 0);
        reader.read_exact(&mut tail)?;
        drop(reader);
        ensure!(
            decoder.child.wait()?.success(),
            "Error decoding “{}”. {}",
            track.meta.title,
            decoder.reason()
        );
    }
    ensure!(written == target, "The mix was interrupted.");
    drop(writer);
    ensure!(
        encoder.child.wait()?.success(),
        "Could not finish the mix. {}",
        encoder.reason()
    );
    Ok(())
}

pub fn render(
    lib: &Library,
    cfg: &Config,
    job: &Job,
    output: &Path,
    report: &mut Report<'_>,
) -> Result<Track> {
    let (brief, playlist, sources) = lib.sources(job)?;
    let r = &job.recipe;
    let target = r.seconds as usize * RATE;
    let recorded = sources.iter().map(|s| s.duration).sum::<f64>();
    if recorded < f64::from(r.seconds) + 0.51 * (sources.len() - 1) as f64 {
        report("shortSet", 0.01)?;
        if let Some(extra) = lib.missing_audio(job.id)? {
            anyhow::bail!(
                "Your playlist is saved. To reach the requested length, add {} more {}.",
                extra.count,
                if extra.count == 1 { "track" } else { "tracks" }
            );
        }
        anyhow::bail!(
            "The playlist is saved, but reaching the target would require more than 100 tracks."
        );
    }
    let mut scans = Vec::with_capacity(sources.len());
    for (i, track) in sources.iter().enumerate() {
        report("levels", 0.01 + 0.23 * i as f32 / sources.len() as f32)?;
        scans.push(scan(track)?);
    }
    let clips = timeline(&scans, target, brief.crossfade as usize * RATE, brief.bpm)?;
    let cues: Vec<_> = sources
        .iter()
        .zip(&clips)
        .map(|(t, clip)| Cue {
            track: t.id,
            title: t.meta.title.clone(),
            start: clip.start as f64 / RATE as f64,
            overlap: clip.overlap as f64 / RATE as f64,
        })
        .collect();
    let notes = cues
        .iter()
        .map(|c| {
            let t = c.start.floor() as usize;
            format!(
                "{:02}:{:02}:{:02}  {}",
                t / 3600,
                t / 60 % 60,
                t % 60,
                c.title.replace(['\r', '\n'], " ")
            )
        })
        .collect::<Vec<_>>()
        .join("\n");
    report("mixing", 0.24)?;
    encode(&sources, &scans, &clips, output, target, report)?;
    report("encoding", 0.93)?;
    let mut master = audio::inspect(output)?;
    ensure!(
        (master.duration * RATE as f64).round() as usize == target
            && master.sample_rate == RATE as u32
            && master.channels == 2,
        "The final mix failed the duration or format check."
    );
    master.meta = Metadata {
        title: r.title.clone(),
        album: brief.title.clone(),
        tags: "DJ set".into(),
        bpm: r.bpm,
        genre: r.genre.clone(),
        key: r.key.clone(),
        notes,
        cover: audio::cover_for(&r.genre, &r.title),
        ..Default::default()
    };
    master.recipe = r.clone();
    master.source = "mix".into();
    master.dj = Some(Set {
        brief,
        playlist,
        cues,
    });
    master.wave = audio::waveform(&master)?;
    report("saving", 0.99)?;
    audio::publish(master, &cfg.music, job.id, &lib.dir)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scan_with(frames: usize, attacks: Vec<f32>) -> Scan {
        Scan {
            frames,
            head: 0,
            tail: 0,
            gain: 0.,
            attacks,
        }
    }

    #[test]
    fn timing_keeps_every_sample_across_short_and_long_sets() -> Result<()> {
        for minutes in 1..=240 {
            let target = minutes * 60 * RATE;
            let fade = (target / 9).min(16 * RATE);
            let count = (target - fade).div_ceil(300 * RATE - fade).max(3);
            for surplus in [RATE / 2, RATE * 2 + 113, fade, fade + 11 * RATE] {
                let total = target + surplus * (count - 1);
                let scans: Vec<_> = (0..count)
                    .map(|i| {
                        let jitter = 11379;
                        let frames = total / count
                            + usize::from(i < total % count)
                            + if i == 0 { jitter * (count - 1) } else { 0 }
                            - if i == 0 { 0 } else { jitter };
                        let mut s = scan_with(frames, vec![]);
                        s.head = (i * 3821 + 77).min(frames / 6);
                        s.tail = (i * 8191 + 17).min(frames / 6);
                        s
                    })
                    .collect();
                let clips = timeline(&scans, target, fade, 124)?;
                let mut end = 0;
                for (i, (scan, clip)) in scans.iter().zip(&clips).enumerate() {
                    assert_eq!(clip.start + clip.overlap, end);
                    assert!(clip.offset + clip.frames <= scan.frames);
                    assert!(clip.frames >= 2 * clip.overlap);
                    assert!(i == 0 || (RATE / 2..=fade).contains(&clip.overlap));
                    end = clip.start + clip.frames;
                }
                assert_eq!(end, target);
            }
        }
        Ok(())
    }

    #[test]
    fn align_detects_a_pulse_shift_only_inside_available_trim() {
        let mut pulses = vec![0.; 800];
        for i in (0..800).step_by(50) {
            pulses[i] = 8.
        }
        let left = Clip {
            frames: 800 * HOP,
            ..Default::default()
        };
        let right = Clip {
            frames: 700 * HOP,
            overlap: 200 * HOP,
            ..Default::default()
        };
        let prev = scan_with(800 * HOP, pulses.clone());
        pulses.rotate_right(13);
        let next = scan_with(800 * HOP, pulses);
        for (room, expected) in [(0, 0), (9, 0), (13, 13), (45, 13)] {
            let mut incoming = right;
            align(&prev, left, &next, &mut incoming, room * HOP);
            assert_eq!(incoming.offset, expected * HOP);
            assert_eq!(incoming.frames, right.frames);
        }
    }

    #[test]
    fn transition_keeps_stereo_edges_and_rejects_truncated_audio() -> Result<()> {
        fn constant(l: f32, r: f32) -> Vec<u8> {
            [l.to_le_bytes(), r.to_le_bytes()].concat().repeat(RATE)
        }
        let mut outgoing = constant(0.25, -0.125);
        let incoming = constant(-0.5, 0.75);
        let mut mixed = vec![];
        blend(&mut outgoing, &mut incoming.as_slice(), &mut mixed)?;
        assert_eq!(mixed.len(), RATE * FRAME);
        let stereo = |i: usize| f32::from_le_bytes(mixed[i * 4..i * 4 + 4].try_into().unwrap());
        for (i, expected) in [
            (0, 0.25),
            (1, -0.125),
            (2 * RATE - 2, -0.5),
            (2 * RATE - 1, 0.75),
        ] {
            assert!((stereo(i) - expected).abs() < 1e-6);
        }
        for i in 2..2 * RATE {
            assert!((stereo(i) - stereo(i - 2)).abs() < 0.001);
        }
        assert!(blend(&mut outgoing, &mut &incoming[..100], &mut vec![]).is_err());
        Ok(())
    }
}
