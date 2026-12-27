//! Two short, backpressured FFmpeg pipes. Only the resulting stereo signal
//! enters the player's existing EQ, meter, local output and broadcast tap.
use super::{RATE, Settings, ffmpeg, plan::Info};
use anyhow::{Context, Result, ensure};
use std::{
    io::{self, BufReader, Read},
    path::Path,
    process::{Child, ChildStdout, Stdio},
};

pub(super) const BLOCK: usize = 960;
pub(super) type Frame = [f32; 6]; // Original L/R, optional voice L/R, optional bass L/R.
const MAX_FRAME: usize = 24;

pub(super) struct Deck {
    pub info: Info,
    pub played: u64,
    pub gain: f32,
    pub layers: usize,
    child: Child,
    reader: BufReader<ChildStdout>,
    ended: bool,
}

impl Drop for Deck {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

impl Deck {
    pub fn open(info: Info, settings: &Settings) -> Result<Self> {
        let vocal = settings.stems && info.song.vocal.is_absolute() && info.song.vocal.is_file();
        let bass = vocal && info.song.bass.is_absolute() && info.song.bass.is_file();
        let count = usize::from(vocal) + usize::from(bass);
        for layers in (0..=count).rev() {
            if let Ok(deck) = Self::decode(info.clone(), settings, layers) {
                return Ok(deck);
            }
        }
        anyhow::bail!("Unavailable decoder")
    }

    fn decode(info: Info, settings: &Settings, layers: usize) -> Result<Self> {
        let mut command = ffmpeg();
        command.args(["-v", "error"]);
        let mut graph = String::new();
        // Merge *before* time stretching. The same time-domain edits must
        // be applied to all layers or the vocal subtraction will comb-filter.
        let paths: [&Path; 3] = [&info.song.path, &info.song.vocal, &info.song.bass];
        for (index, path) in paths.iter().enumerate().take(layers + 1) {
            command
                .args([
                    "-threads",
                    "1",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-ss",
                    &format!("{:.7}", info.from),
                    "-i",
                ])
                .arg(path);
            // Restore the source balance before subtracting a saved part.
            // Older libraries lack this value. Leave those parts at unity.
            let attenuation = [1., info.song.vocal_gain, info.song.bass_gain][index];
            let correction = if (0.0625..1.).contains(&attenuation) {
                format!(",volume={:.9}", 1. / attenuation)
            } else {
                String::new()
            };
            let pad = if index == 0 { "" } else { ",apad" };
            graph += &format!(
                "[{index}:a:0]aresample={RATE},aformat=sample_fmts=flt:channel_layouts=stereo,asetpts=PTS-STARTPTS{correction}{pad}[s{index}];"
            );
        }
        if layers > 0 {
            for i in 0..=layers {
                graph += &format!("[s{i}]");
            }
            graph += &format!("amerge=inputs={},", layers + 1);
        } else {
            graph += "[s0]";
        }
        if (info.speed - 1.).abs() > 0.00001 {
            graph += &format!("atempo={:.8},", info.speed);
        }
        graph += "aformat=sample_fmts=flt[out]";
        let mut child = command
            .args([
                "-filter_complex",
                &graph,
                "-map",
                "[out]",
                "-f",
                "f32le",
                "pipe:1",
            ])
            .stderr(Stdio::null())
            .stdout(Stdio::piped())
            .spawn()?;
        let output = child.stdout.take().context("Missing decoder pipe")?;
        let gain = if settings.level {
            10_f32.powf(info.profile.db as f32 / 20.)
        } else {
            1.
        };
        let mut deck = Self {
            info,
            played: 0,
            gain,
            layers,
            child,
            reader: BufReader::with_capacity(BLOCK * MAX_FRAME, output),
            ended: false,
        };
        // A saved separator output may have been moved, damaged or deleted.
        // Check that the combined decoder really delivered data before cueing it.
        use std::io::BufRead;
        ensure!(!deck.reader.fill_buf()?.is_empty(), "No audio");
        Ok(deck)
    }

    pub fn source_time(&self) -> f64 {
        self.info.from + self.played as f64 / f64::from(RATE) * self.info.speed
    }
    pub fn remaining(&self) -> u64 {
        if self.ended {
            0
        } else {
            self.info.len().saturating_sub(self.played)
        }
    }
    pub fn pull(&mut self, frames: &mut [Frame]) -> Result<usize> {
        let width = (self.layers + 1) * 8;
        let mut bytes = [0u8; BLOCK * MAX_FRAME];
        let requested = frames.len().min(self.remaining() as usize) * width;
        let mut received = 0;
        while received < requested {
            match self.reader.read(&mut bytes[received..requested]) {
                Ok(0) => {
                    self.ended = true;
                    break;
                }
                Ok(n) => received += n,
                Err(e) if e.kind() == io::ErrorKind::Interrupted => continue,
                Err(e) => return Err(e.into()),
            }
        }
        for (frame, input) in frames.iter_mut().zip(bytes[..received].chunks_exact(width)) {
            for (sample, chunk) in frame.iter_mut().zip(input.as_chunks::<4>().0) {
                let level = f32::from_le_bytes(*chunk);
                *sample = if level.is_finite() {
                    level * self.gain
                } else {
                    0.
                };
            }
        }
        self.played += (received / width) as u64;
        Ok(received / width)
    }
}

fn curve(t: f32) -> f32 {
    let x = t.clamp(0., 1.);
    x * x * (3. - 2. * x)
}

fn limit(v: f32) -> f32 {
    // Smooth, unity-gain knee. No automatic gain increase on quiet passages.
    if !v.is_finite() {
        return 0.;
    }
    if v.abs() < 0.9 {
        v
    } else {
        v.signum() * (0.9 + 0.1 * ((v.abs() - 0.9) * 10.).tanh())
    }
}

#[derive(Default)]
pub(super) struct Blend {
    low: [[f32; 2]; 2],
    energy: [f32; 3],
}

impl Blend {
    pub fn stereo(
        &mut self,
        a: &Frame,
        b: &Frame,
        t: f32,
        layers: [usize; 2],
        settings: &Settings,
    ) -> [f32; 2] {
        let (rise, fall) = (t * std::f32::consts::FRAC_PI_2).sin_cos();
        let width = settings.bass as f32;
        let bass = curve((t - 0.5) / width + 0.5);
        let switch = settings.vocal as f32;
        let outgoing = 1. - curve((t - switch + 0.28) / 0.28);
        let incoming = curve((t - switch) / 0.28);
        let mut result = [0.; 2];
        let mut lows = [[0.; 2]; 2];
        for (index, (frame, gain, vocal_gain)) in [(a, fall, outgoing), (b, rise, incoming)]
            .iter()
            .enumerate()
        {
            for (channel, out) in result.iter_mut().enumerate() {
                let input = frame[channel];
                let voice = if settings.stems && layers[index] > 0 {
                    frame[channel + 2]
                } else {
                    0.
                };
                let body = input - voice;
                let low = if settings.stems && layers[index] > 1 {
                    frame[channel + 4]
                } else {
                    let state = &mut self.low[index][channel];
                    *state += 0.0156 * (body - *state);
                    *state
                };
                lows[index][channel] = low;
                *out += (body - low) * gain + voice * vocal_gain;
            }
        }
        // Running stereo correlation over ~40 ms. Unrelated bass parts need
        // equal-power fades. Aligned kicks need less gain. Limit compensation
        // when opposite phases would otherwise make the denominator vanish.
        let [x, y] = lows;
        let dot = |a: [f32; 2], b: [f32; 2]| a[0] * b[0] + a[1] * b[1];
        for (mean, sample) in self
            .energy
            .iter_mut()
            .zip([dot(x, x), dot(y, y), dot(x, y)])
        {
            *mean += (sample - *mean) * 0.00052;
        }
        let [xx, yy, xy] = self.energy;
        let correlation = (xy / (xx * yy).sqrt().max(1e-12)).clamp(-0.35, 1.);
        let gain = (1. - 2. * bass * (1. - bass) * (1. - correlation))
            .sqrt()
            .recip();
        for (channel, out) in result.iter_mut().enumerate() {
            *out += gain * ((1. - bass) * x[channel] + bass * y[channel]);
        }
        result
    }
}

pub(super) fn encode(frame: [f32; 2], buf: &mut [u8]) {
    for (v, out) in frame.into_iter().zip(buf.as_chunks_mut::<4>().0) {
        out.copy_from_slice(&limit(v).to_le_bytes());
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn prepared_vocals_take_turns_and_bass_is_exchanged() {
        let s = Settings {
            stems: true,
            vocal: 0.5,
            bass: 0.24,
            ..Settings::default()
        };
        let voice = [0.5, 0.5, 0.5, 0.5, 0., 0.];
        let zero = [0.; 6];
        let low = [0.5, 0.5, 0., 0., 0.5, 0.5];
        let mut b = Blend::default();
        for i in 0..=100 {
            let t = i as f32 / 100.;
            let v1 = b.stereo(&voice, &zero, t, [2, 2], &s);
            let v2 = b.stereo(&zero, &voice, t, [2, 2], &s);
            assert!(v1[0] * v2[0] <= 0.0001);
            let bass = b.stereo(&low, &low, t, [2, 2], &s);
            assert!((bass[0] - 0.5).abs() < 0.00001);
        }
        assert_eq!(b.stereo(&voice, &zero, 0., [2, 2], &s), [0.5; 2]);
        assert_eq!(b.stereo(&zero, &voice, 1., [2, 2], &s), [0.5; 2]);
        assert!(limit(1.5) <= 1. && limit(-2.) >= -1. && limit(f32::NAN) == 0.);
    }
}
