//! Voice cues use their own stereo lane. Keep speech out of deck EQ,
//! BPM adjustment, stem separation, smart song selection and the music fader.
use super::{
    Settings, Song,
    audio::{BLOCK, Deck},
    frames,
    plan::{Info, Join},
    probe::Profile,
};
use anyhow::Result;
use serde::Deserialize;
use std::{collections::VecDeque, io::Write, path::PathBuf};

#[derive(Clone, Debug, Deserialize, PartialEq)]
pub(super) struct Clip {
    pub id: i64,
    path: PathBuf,
    duration: f64,
    pub placement: String,
    gain: f32,
    duck: f32,
}
impl Clip {
    fn source(&self) -> Song {
        Song {
            id: self.id,
            path: self.path.clone(),
            duration: self.duration,
            ..Default::default()
        }
    }
    fn valid(&self) -> bool {
        (-36.0..=6.).contains(&self.gain)
            && (0.0..=30.).contains(&self.duck)
            && matches!(
                self.placement.as_str(),
                "before" | "intro" | "outro" | "after"
            )
            && self.source().available()
    }
    fn gain(&self) -> f32 {
        10_f32.powf(self.gain / 20.)
    }
    fn open(&self, offset: u64) -> Result<Deck> {
        Deck::open(
            Info {
                song: self.source(),
                profile: Profile::default(),
                from: offset as f64 / f64::from(super::RATE),
                end: self.duration,
                speed: 1.,
            },
            &Settings::default(),
        )
    }
}

// A cue protects only the edge it occupies. The opposite edge is still
// available to Auto DJ if the proposed fade stays clear of the speech.
pub(super) fn overlaps(current: &Info, next: &Info, join: &Join) -> bool {
    let mut intro = 0;
    for clip in &current.song.voices {
        match clip.placement.as_str() {
            "after" | "outro" => return true,
            "intro" => intro += frames(clip.duration),
            _ => {}
        }
    }
    if intro > frames(current.from) + join.at {
        return true;
    }
    let mut outro = 0;
    for clip in &next.song.voices {
        match clip.placement.as_str() {
            "before" | "intro" => return true,
            "outro" => outro += frames(clip.duration),
            _ => {}
        }
    }
    next.len().saturating_sub(outro) < join.length
}

pub(super) type Lane = [[f32; 3]; BLOCK];
pub(super) const EMPTY: [f32; 3] = [0.; 3];

// In radio mode the local monitor and encoder each get the aligned stems
// and a linear music envelope. Non-radio worker clients still get stereo.
pub(super) fn write(sink: &mut impl Write, music: &[u8], lane: &Lane) -> Result<()> {
    let mut buf = [0_u8; BLOCK * 20];
    for ((out, track), extra) in buf
        .as_chunks_mut::<20>()
        .0
        .iter_mut()
        .zip(music.as_chunks::<8>().0.iter())
        .zip(lane)
    {
        out[..8].copy_from_slice(track);
        for (dst, sample) in out[8..].as_chunks_mut::<4>().0.iter_mut().zip(extra) {
            dst.copy_from_slice(&sample.to_le_bytes());
        }
    }
    sink.write_all(&buf[..music.len() / 8 * 20])?;
    Ok(())
}

struct Slot {
    at: u64,
    end: u64,
    clip: Clip,
    decoder: Option<Deck>,
}
#[derive(Default)]
pub(super) struct Timeline {
    pub before: Vec<Clip>,
    pub after: Vec<Clip>,
    slots: VecDeque<Slot>,
}
impl Timeline {
    pub fn for_song(info: &Info, skipped: &mut std::collections::HashSet<i64>) -> Self {
        let mut timeline = Self::default();
        let mut overlays = vec![];
        // A seek resumes at the matching point in a cue, never from its start.
        let mut intro = 0;
        let mut outro = frames(info.end);
        for c in &info.song.voices {
            if !c.valid() {
                skipped.insert(c.id);
                continue;
            }
            match c.placement.as_str() {
                "before" if info.from == 0. => timeline.before.push(c.clone()),
                "after" => timeline.after.push(c.clone()),
                "intro" | "outro" => {
                    let len = frames(c.duration);
                    if len > outro.saturating_sub(intro) {
                        skipped.insert(c.id);
                        continue;
                    }
                    if c.placement == "intro" {
                        intro += len
                    } else {
                        outro -= len
                    }
                    overlays.push(c)
                }
                _ => {}
            }
        }
        let from = frames(info.from);
        intro = 0;
        for clip in overlays {
            let cursor = if clip.placement == "intro" {
                &mut intro
            } else {
                &mut outro
            };
            let at = *cursor;
            *cursor += frames(clip.duration);
            if *cursor > from {
                timeline.slots.push_back(Slot {
                    at,
                    end: *cursor,
                    clip: clip.clone(),
                    decoder: None,
                });
            }
        }
        timeline.slots.make_contiguous().sort_by_key(|s| s.at);
        timeline
    }

    pub fn fill(
        &mut self,
        position: u64,
        dest: &mut [[f32; 3]],
        skipped: &mut std::collections::HashSet<i64>,
    ) -> i64 {
        let end = position + dest.len() as u64;
        let mut id = 0;
        while let Some(slot) = self.slots.front_mut() {
            if slot.at >= end {
                break;
            }
            if slot.end <= position {
                self.slots.pop_front();
                continue;
            }
            let start = position.max(slot.at);
            let offset = start - slot.at;
            let count = (end.min(slot.end) - start) as usize;
            if slot.decoder.is_none() {
                slot.decoder = slot.clip.open(offset).ok()
            }
            let mut buf = [[0.; 6]; BLOCK];
            let n = slot
                .decoder
                .as_mut()
                .and_then(|d| d.pull(&mut buf[..count]).ok())
                .unwrap_or(0);
            if n == 0 {
                skipped.insert(slot.clip.id);
                self.slots.pop_front();
                continue;
            }
            let gain = slot.clip.gain();
            let floor = 10_f32.powf(-slot.clip.duck / 20.);
            let base = (start - position) as usize;
            for (i, (dst, src)) in dest[base..].iter_mut().zip(&buf[..n]).enumerate() {
                let at = start + i as u64;
                let ramp = ((at - slot.at + 1) as f32 / 1920.)
                    .min((slot.end - at) as f32 / 9600.)
                    .min(1.);
                *dst = [src[0] * gain, src[1] * gain, (1. - floor) * ramp];
            }
            id = slot.clip.id;
            if end < slot.end && n == count {
                break;
            }
            self.slots.pop_front();
        }
        id
    }
}

// A break advances the output clock while leaving the deck's source
// position unchanged. A missing file must not interrupt the next song.
pub(super) fn play_break(clip: &Clip, sink: &mut impl Write, elapsed: &mut u64) -> Result<bool> {
    let Ok(mut decoder) = clip.open(0) else {
        return Ok(false);
    };
    let mut voice = [[0.; 6]; BLOCK];
    let gain = clip.gain();
    let mut lane = [EMPTY; BLOCK];
    let mut played = false;
    while let Ok(count) = decoder.pull(&mut voice) {
        if count == 0 {
            break;
        }
        for (out, src) in lane.iter_mut().zip(&voice[..count]) {
            *out = [src[0] * gain, src[1] * gain, 0.];
        }
        write(sink, &[0; BLOCK * 8][..count * 8], &lane)?;
        *elapsed += count as u64;
        played = true;
    }
    Ok(played)
}
