//! Sample the entrance, body and exit. A four-hour set costs no more
//! memory to inspect than a single song. All times are source seconds.
use super::{Song, ffmpeg};
use crate::{analysis, listen};
use anyhow::{Result, ensure};
use std::f64::consts::TAU;

const HZ: usize = 12000;
const EDGE: f64 = 24.;

#[derive(Clone, Copy, Debug)]
pub(super) struct Grid {
    pub bpm: f64,
    pub beat: f64,
}

#[derive(Default, Clone, Debug)]
pub(super) struct Profile {
    pub intro: Option<Grid>,
    pub outro: Option<Grid>,
    pub bpm: f64,
    pub key: String,
    pub energy: f64,
    pub head: f64,
    pub tail: f64,
    pub db: f64,
    pub silent: bool,
}

fn levels(audio: &[f32]) -> Vec<f64> {
    audio
        .as_chunks::<{ HZ / 100 }>()
        .0
        .iter()
        .map(|block| {
            (block.iter().map(|&x| f64::from(x).powi(2)).sum::<f64>() / block.len() as f64).sqrt()
        })
        .collect()
}

// Fold attacks on a pulse. A tempo tag is only a hypothesis. Require an
// actual phase concentration across separate beats near this particular cut.
fn grid(env: &[f64], start: f64, hints: [f64; 2]) -> Option<Grid> {
    if env.len() < 300 {
        return None;
    }
    let mut smoothed = 0.;
    let mut onset = Vec::new();
    let mut peak = 0.0_f64;
    for &v in env {
        let difference = (v - smoothed).max(0.);
        smoothed = smoothed * 0.64 + v * 0.36;
        peak = peak.max(difference);
        onset.push(difference);
    }
    if peak < 0.0005 {
        return None;
    }
    let mut attacks = Vec::new();
    for (i, &v) in onset.iter().enumerate() {
        if v >= 0.1 * peak
            && (i == 0 || v >= onset[i - 1])
            && onset.get(i + 1).is_none_or(|&next| v > next)
        {
            attacks.push((i as f64 * 0.01, (v / peak).sqrt()));
        }
    }
    if attacks.len() < 5 {
        return None;
    }
    let mut best = None;
    let mut high = 0.31;
    for base in hints {
        if !(45.0..=230.0).contains(&base) {
            continue;
        }
        for step in -16..=16 {
            let bpm = base + step as f64 * 0.125;
            let cycle = bpm / 60.;
            let (mut x, mut y, mut total) = (0., 0., 0.);
            for &(t, weight) in &attacks {
                let (s, c) = (t * cycle * TAU).sin_cos();
                x += weight * c;
                y += weight * s;
                total += weight;
            }
            let phase = y.atan2(x) / TAU;
            let score = x.hypot(y) / total - (bpm - base).abs() * 0.015;
            if score <= high {
                continue;
            }
            let mut count = 0;
            let mut last = f64::NEG_INFINITY;
            for &(t, _) in &attacks {
                let index = t * cycle - phase;
                let nearest = index.round();
                if (nearest - index).abs() < 0.12 && nearest > last {
                    last = nearest;
                    count += 1;
                }
            }
            if count >= 5 && f64::from(count) >= env.len() as f64 * 0.004 * cycle {
                high = score;
                best = Some(Grid {
                    bpm,
                    beat: start + phase / cycle,
                });
            }
        }
    }
    best
}

pub(super) fn measure(song: &Song) -> Result<Profile> {
    ensure!(song.available(), "File unavailable");
    let mut cmd = ffmpeg();
    // Three accurate seeks for long imports. The full mix is measured on
    // shorter inputs. Meter in stereo before downsampling for pitch analysis.
    let split = song.duration > EDGE * 3.;
    let mut graph = String::new();
    if split {
        for (index, from) in [0., (song.duration - EDGE) / 2., song.duration - EDGE]
            .iter()
            .enumerate()
        {
            cmd.args([
                "-ss",
                &format!("{from:.6}"),
                "-t",
                "24",
                "-threads",
                "1",
                "-protocol_whitelist",
                "file,pipe",
                "-i",
            ])
            .arg(&song.path);
            graph += &format!("[{index}:a:0]asetpts=PTS-STARTPTS[a{index}];");
        }
        graph += "[a0][a1][a2]concat=n=3:v=0:a=1,";
    } else {
        cmd.args(["-threads", "1", "-protocol_whitelist", "file,pipe", "-i"])
            .arg(&song.path);
        graph += "[0:a:0]";
    }
    graph += "aformat=channel_layouts=stereo,ebur128=framelog=verbose:peak=sample,aresample=12000,aformat=sample_fmts=flt:channel_layouts=mono[s]";
    let output = cmd
        .args([
            "-filter_complex",
            &graph,
            "-map",
            "[s]",
            "-t",
            "73",
            "-f",
            "f32le",
            "pipe:1",
        ])
        .output()?;
    ensure!(
        output.status.success() && output.stdout.len() >= 4800,
        "Cannot measure audio"
    );
    let samples: Vec<_> = output
        .stdout
        .as_chunks::<4>()
        .0
        .iter()
        .map(|b| f32::from_le_bytes(*b))
        .collect();
    ensure!(samples.iter().all(|v| v.is_finite()), "Invalid sample");
    let (measured, key, brightness) = analysis::dj_features(&samples);
    let tagged = f64::from(song.bpm);
    let detected = f64::from(measured.unwrap_or_default());
    let bpm = if detected > 0. { detected } else { tagged };
    let env = levels(&samples);
    let n = env.len().min((100. * EDGE) as usize);
    let first = &env[..n];
    let last = &env[env.len() - n..];
    let highest = env.iter().copied().fold(0., f64::max);
    // Only reject a fully measured digital blank. A mono downmix can cancel
    // real stereo audio and the three windows can miss part of a long file.
    let silent = !split
        && highest == 0.
        && String::from_utf8_lossy(&output.stderr).lines().any(|line| {
            line.trim()
                .strip_prefix("Peak:")
                .is_some_and(|s| s.trim_start().starts_with("-inf "))
        });
    let quiet = highest * 0.008;
    let head = first
        .iter()
        .position(|&x| x > quiet)
        .unwrap_or(0)
        .saturating_sub(3) as f64
        / 100.;
    let tail = last
        .iter()
        .rev()
        .position(|&x| x > quiet)
        .unwrap_or(0)
        .saturating_sub(6) as f64
        / 100.;
    let intro = grid(first, 0., [tagged, detected]);
    let outro = grid(
        last,
        (song.duration - n as f64 / 100.).max(0.),
        [tagged, detected],
    );
    let density = env.iter().filter(|&&x| x > highest * 0.25).count() as f64 / env.len() as f64;
    let pace = if bpm > 0. {
        ((bpm - 65.) / 100.).clamp(0., 1.)
    } else {
        0.4
    };
    let energy = 0.46 * pace + 0.30 * density + 0.24 * f64::from(brightness);
    let db = listen::integrated(&output.stderr)
        .ok()
        .flatten()
        .map_or(0., |x| (-15. - x).clamp(-18., 9.));
    let cap = if head + tail > song.duration - 0.8 {
        0.
    } else {
        EDGE
    };
    Ok(Profile {
        intro,
        outro,
        bpm,
        key: key.unwrap_or_default(),
        energy,
        head: head.min(cap),
        tail: tail.min(cap),
        db,
        silent,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_lock_a_measured_pulse() {
        let mut env = vec![0.; 2100];
        for n in (17..2100).step_by(50) {
            env[n] = 0.8;
        }
        let g = grid(&env, 12., [119., 120.]).unwrap();
        assert!(
            (g.beat - 12.17).abs() < 0.02 && (g.bpm - 120.).abs() < 0.15,
            "{g:?}"
        );
        assert!(grid(&env, 0., [155., 80.]).is_none());
        assert!(grid(&[0.02; 2000], 0., [120., 120.]).is_none());
    }
}
