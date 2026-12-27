//! Local measurements and similarity search. The cache is independent of
//! user tags. Nothing in this module edits existing tracks or deletes audio.
use crate::{domain::Track, library::Library, listen};
use anyhow::{Context, Result, ensure};
use rusqlite::{OptionalExtension, params};
use rustfft::{FftPlanner, num_complex::Complex32};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    f32::consts::TAU,
    fs,
    os::unix::fs::MetadataExt,
    path::Path,
    process::{Command, Stdio},
};

const RATE: usize = 12000;
const WINDOW: usize = 4096;
const FRAMES: usize = 96;
const BANDS: usize = 12;
const CACHE_VERSION: u8 = 1;

#[derive(Debug, Serialize, Deserialize)]
struct Profile {
    lufs: Option<f64>,
    bpm: Option<u16>,
    key: Option<String>,
    digest: String,
    timbre: [f32; BANDS],
    chroma: [f32; 12],
    texture: Vec<[u8; BANDS]>,
}

fn dot(a: &[f32], b: &[f32]) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}
fn normalize(a: &mut [f32]) {
    let magnitude = dot(a, a).sqrt();
    if magnitude > 1e-10_f32 {
        for x in a {
            *x /= magnitude;
        }
    }
}
fn center(a: &mut [f32]) {
    let mean = a.iter().sum::<f32>() / a.len() as f32;
    for x in a.iter_mut() {
        *x -= mean;
    }
    normalize(a);
}

/// Krumhansl–Kessler tonal profiles, compared against normalized pitch
/// classes. Skip weak or ambiguous matches instead of forcing a key.
fn tonality(mut chroma: [f32; 12]) -> Option<String> {
    const MAJOR: [f32; 12] = [
        6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88,
    ];
    const MINOR: [f32; 12] = [
        6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17,
    ];
    let notes = [
        "C", "C#", "D", "E♭", "E", "F", "F#", "G", "A♭", "A", "B♭", "B",
    ];
    if chroma.iter().filter(|n| **n > 0.065).count() < 3 {
        return None;
    }
    center(&mut chroma);
    let (mut best, mut runner, mut name) = (-1., -1., String::new());
    for (mode, mut weights) in [("major", MAJOR), ("minor", MINOR)] {
        center(&mut weights);
        for root in notes {
            let score = dot(&chroma, &weights);
            if score > best {
                runner = best;
                best = score;
                name = format!("{root} {mode}");
            } else if score > runner {
                runner = score;
            }
            weights.rotate_right(1);
        }
    }
    (best > 0.5 && best - runner > 0.025).then_some(name)
}

/// Autocorrelate positive changes in energy at 100 Hz. Compare repeated
/// periods, then refine the lag around the strongest regular pulse.
fn tempo(pcm: &[f32]) -> Option<u16> {
    if pcm.len() < RATE * 6 {
        return None;
    }
    let (mut previous, mut last) = (0.0, 0.0);
    let mut onset: Vec<_> = pcm
        .as_chunks::<{ RATE / 100 }>()
        .0
        .iter()
        .map(|chunk| {
            let power = chunk
                .iter()
                .map(|&value| {
                    let high = value - last;
                    last = value;
                    value * value + 2. * high * high
                })
                .sum::<f32>();
            let level = (power * 10.).ln_1p();
            let change = (level - previous).max(0.);
            previous = level;
            change
        })
        .collect();
    onset[0] = 0.;
    // Gate near-constant tones and quantization noise.
    let max = onset.iter().copied().fold(0., f32::max);
    if max < 0.08 || onset.iter().filter(|&&v| v > max * 0.18).count() < 5 {
        return None;
    }
    center(&mut onset);
    let mut ac = [0.; 335];
    for (lag, v) in ac.iter_mut().enumerate().skip(1) {
        let mut sum = 0.;
        for i in lag..onset.len() {
            sum += onset[i] * onset[i - lag];
        }
        *v = sum;
    }
    let at = |lag: f32| {
        let i = lag.floor() as usize;
        ac[i] + (ac[i + 1] - ac[i]) * (lag - i as f32)
    };
    let mut best = (0., 0.);
    for bpm in 60..=200 {
        let lag = 6000. / bpm as f32;
        let pulse = at(lag);
        let preference = 1. - 0.13 * (bpm as f32 / 112.).log2().abs();
        let score = (pulse + 0.5 * at(lag * 2.) + 0.23 * at(lag * 3.)) * preference;
        if score > best.0 && pulse > 0.055 {
            best = (score, lag);
        }
    }
    if best.0 < 0.105 {
        return None;
    }
    let mut lag = best.1;
    let mut best_score = 0.;
    for step in -16..=16 {
        let pos = best.1 + step as f32 * 0.05;
        let score = at(pos) + 0.5 * at(pos * 2.) + 0.23 * at(pos * 3.);
        if score > best_score {
            best_score = score;
            lag = pos;
        }
    }
    Some((6000. / lag).round().clamp(60., 200.) as u16)
}

fn describe(pcm: &[f32], digest: String, lufs: Option<f64>) -> Profile {
    let mut timbre = [0.; BANDS];
    let mut chroma = [0.; 12];
    let mut slices = vec![[0.; BANDS]; FRAMES];
    let mut planner = FftPlanner::<f32>::new();
    let fft = planner.plan_fft_forward(WINDOW);
    let mut frame = vec![Complex32::default(); WINDOW];
    let mut scratch = vec![Complex32::default(); fft.get_inplace_scratch_len()];
    let mut magnitudes = vec![0.; WINDOW / 2];
    let window: Vec<_> = (0..WINDOW)
        .map(|i| 0.5 - 0.5 * (i as f32 * TAU / WINDOW as f32).cos())
        .collect();
    // Half-octave-like bands, including the sub and upper percussion ranges.
    let limits = [
        60., 95., 150., 230., 350., 530., 800., 1200., 1800., 2700., 4050.,
    ];
    let hz = RATE as f32 / WINDOW as f32;
    let bins: Vec<_> = (0..WINDOW / 2)
        .map(|i| limits.partition_point(|&n| n < hz * i as f32))
        .collect();
    for (idx, chunk) in pcm.windows(WINDOW).step_by(1024).enumerate() {
        for ((z, &sample), &w) in frame.iter_mut().zip(chunk).zip(&window) {
            *z = Complex32::new(sample * w, 0.);
        }
        fft.process_with_scratch(&mut frame, &mut scratch);
        let mut bands = [0.; BANDS];
        for (i, (v, z)) in magnitudes.iter_mut().zip(&frame).enumerate() {
            *v = z.norm();
            bands[bins[i]] += z.norm_sqr();
        }
        let slice = &mut slices[(idx * 1024 * FRAMES / pcm.len()).min(FRAMES - 1)];
        for (b, n) in bands.into_iter().enumerate() {
            let power = n.sqrt();
            timbre[b] += power;
            slice[b] += power;
        }
        for i in 20..760 {
            let (left, middle, right) = (magnitudes[i - 1], magnitudes[i], magnitudes[i + 1]);
            if middle < 0.01 || middle <= left || middle < right {
                continue;
            }
            let shift = 0.5 * (left - right) / (left - 2. * middle + right);
            let frequency = (i as f32 + shift) * hz;
            let midi = 69. + 12. * (frequency / 440.).log2();
            let note = (midi.round() as i32).rem_euclid(12) as usize;
            let weight = 1. - (midi.round() - midi).abs();
            chroma[note] += middle * weight / (1. + frequency / 1000.);
        }
    }
    normalize(&mut timbre);
    normalize(&mut chroma);
    let texture = slices
        .into_iter()
        .map(|mut row| {
            normalize(&mut row);
            row.map(|v| (v * 255.).round() as u8)
        })
        .collect();
    Profile {
        digest,
        lufs,
        key: tonality(chroma),
        bpm: tempo(pcm),
        timbre,
        chroma,
        texture,
    }
}

fn signature(t: &Track) -> Result<String> {
    let meta = fs::metadata(&t.path).context("Audio file is missing.")?;
    Ok(format!(
        "{CACHE_VERSION}-{}-{}-{}-{}-{}",
        meta.dev(),
        meta.ino(),
        meta.len(),
        meta.mtime(),
        meta.mtime_nsec()
    ))
}

/// Live mixing analyzes small windows of the playing files. Reuse the
/// library's tempo, chroma and timbre measurements without opening its DB.
pub(crate) fn dj_features(pcm_12k: &[f32]) -> (Option<u16>, Option<String>, f32) {
    let profile = describe(pcm_12k, String::new(), None);
    let brightness = profile
        .timbre
        .iter()
        .enumerate()
        .map(|(i, weight)| i as f32 * weight * weight)
        .sum::<f32>()
        / (BANDS - 1) as f32;
    (profile.bpm, profile.key, brightness)
}

/// The digest covers the entire decoded stream, independent of tags. Limit
/// the analysis sample to three minutes to bound memory for long imports.
fn decode(path: &Path) -> Result<Profile> {
    let sample = tempfile::NamedTempFile::new()?;
    let output = Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-hide_banner",
            "-nostats",
            "-y",
            "-protocol_whitelist",
            "file,pipe",
            "-i",
        ])
        .arg(path)
        .args([
            "-map",
            "0:a:0",
            "-af",
            "ebur128=framelog=verbose",
            "-c:a",
            "pcm_s32le",
            "-f",
            "hash",
            "-hash",
            "sha256",
            "pipe:1",
            "-map",
            "0:a:0",
            "-ac",
            "1",
            "-ar",
            "12000",
            "-t",
            "180",
            "-f",
            "f32le",
        ])
        .arg(sample.path())
        .stdin(Stdio::null())
        .output()
        .context("Install FFmpeg to analyze audio.")?;
    ensure!(
        output.status.success(),
        "Unable to analyze {}",
        path.display()
    );
    let digest = std::str::from_utf8(&output.stdout)?
        .trim()
        .strip_prefix("SHA256=")
        .filter(|s| s.len() == 64)
        .context("Cannot identify this recording.")?
        .to_owned();
    let lufs = listen::integrated(&output.stderr)?;
    let bytes = fs::read(sample.path())?;
    let pcm: Vec<f32> = bytes
        .as_chunks::<4>()
        .0
        .iter()
        .map(|s| f32::from_le_bytes(*s))
        .collect();
    ensure!(
        !pcm.is_empty() && pcm.iter().all(|v| v.is_finite()),
        "Audio contains invalid samples."
    );
    Ok(describe(&pcm, digest, lufs))
}

fn profile(lib: &Library, t: &Track) -> Result<Profile> {
    let stamp = signature(t)?;
    let stored: Option<String> = lib
        .db
        .query_row(
            "SELECT profile FROM sound_profiles WHERE track=? AND stamp=?",
            params![t.id, stamp],
            |r| r.get(0),
        )
        .optional()?;
    if let Some(s) = stored
        && let Ok(s) = serde_json::from_str(&s)
    {
        return Ok(s);
    }
    let p = decode(&t.path)?;
    ensure!(
        signature(t)? == stamp,
        "Audio changed during analysis. Try again."
    );
    lib.db.execute(
        "INSERT OR REPLACE INTO sound_profiles(track,stamp,profile) VALUES(?,?,?)",
        params![t.id, stamp, serde_json::to_string(&p)?],
    )?;
    Ok(p)
}

fn resemblance(a: &Profile, b: &Profile) -> (f32, bool) {
    let color = dot(&a.timbre, &b.timbre).clamp(0., 1.);
    let harmony = dot(&a.chroma, &b.chroma).clamp(0., 1.);
    let rhythm = match (a.bpm, b.bpm) {
        (Some(x), Some(y)) => 1. - ((x as f32 / y as f32).log2().abs() * 2.5).min(1.),
        _ => 0.5,
    };
    let shape = a
        .texture
        .iter()
        .zip(&b.texture)
        .map(|(x, y)| {
            let diff = x
                .iter()
                .zip(y)
                .map(|(&a, &b)| (a as f32 - b as f32).powi(2))
                .sum::<f32>();
            1. - (diff.sqrt() / 255.).min(1.)
        })
        .sum::<f32>()
        / FRAMES as f32;
    let near =
        shape > 0.92 && harmony > 0.996 && color > 0.997 && a.lufs.is_some() && b.lufs.is_some();
    (
        color * 0.46 + harmony * 0.15 + rhythm * 0.19 + shape * 0.2,
        near,
    )
}

pub fn analyze(
    lib: &Library,
    id: i64,
    similar: bool,
    progress: impl Fn(usize, usize) -> bool,
) -> Result<Value> {
    let t = lib.track(id)?;
    let a = profile(lib, &t)?;
    let mut matches = vec![];
    let mut skipped = 0;
    if similar {
        let library: Vec<_> = lib
            .tracks()?
            .into_iter()
            .filter(|c| c.id != id && !c.meta.trashed && c.meta.review != "archive")
            .collect();
        for (index, c) in library.iter().enumerate() {
            if !progress(index + 1, library.len()) {
                return Ok(json!({"canceled":true}));
            }
            let Ok(b) = profile(lib, c) else {
                skipped += 1;
                continue;
            };
            let exact =
                a.digest == b.digest && t.sample_rate == c.sample_rate && t.channels == c.channels;
            let (score, near) = resemblance(&a, &b);
            let near = near && (c.duration - t.duration).abs() < 0.5;
            if !exact && (a.lufs.is_none() || b.lufs.is_none()) {
                continue;
            }
            let label = if exact {
                "same"
            } else if near {
                "near"
            } else {
                "similar"
            };
            let rank = if exact {
                3.
            } else if near {
                2.
            } else {
                score
            };
            matches.push((rank, json!({"id":c.id,"kind":label})));
        }
        matches.sort_by(|l, r| r.0.total_cmp(&l.0));
        let keep = matches
            .iter()
            .take_while(|(score, _)| *score >= 2.)
            .count()
            .max(10);
        matches.truncate(keep);
    }
    Ok(
        json!({"id":t.id,"lufs":a.lufs,"bpm":a.bpm,"key":a.key,"skipped":skipped,
        "matches":matches.into_iter().map(|(_,v)|v).collect::<Vec<_>>() }),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn steady_tones_and_a_clock_pulse() {
        let mut audio = vec![0.; RATE * 10];
        for (i, v) in audio.iter_mut().enumerate() {
            let t = i as f32 / RATE as f32;
            *v = (TAU * 261.63 * t).sin() * 0.2
                + (TAU * 329.63 * t).sin() * 0.14
                + (TAU * 392. * t).sin() * 0.15;
        }
        let p = describe(&audio, String::new(), None);
        assert_eq!(p.key.as_deref(), Some("C major"));
        for (i, v) in audio.iter_mut().enumerate() {
            *v = if i % 6000 < 60 { 0.75 } else { 0. };
        }
        assert_eq!(tempo(&audio), Some(120));
        assert_eq!(tempo(&vec![0.; RATE * 10]), None);
        assert!(tonality([0.; 12]).is_none());
    }
}
