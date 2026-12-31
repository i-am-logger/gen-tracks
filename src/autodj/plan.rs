//! Queue selection, harmonic compatibility and beat-aware transition times.
use super::{Queue, RATE, Settings, Song, frames, probe::Profile};
use std::collections::HashSet;

#[derive(Clone, Debug)]
pub(super) struct Info {
    pub song: Song,
    pub profile: Profile,
    pub from: f64,
    pub end: f64,
    pub speed: f64,
}

impl Info {
    pub fn key(&self) -> &str {
        if self.song.key.trim().is_empty() {
            &self.profile.key
        } else {
            &self.song.key
        }
    }
    pub fn bpm(&self) -> f64 {
        self.profile
            .outro
            .or(self.profile.intro)
            .map_or(self.profile.bpm, |g| g.bpm)
            * self.speed
    }
    pub fn len(&self) -> u64 {
        frames((self.end - self.from) / self.speed)
    }
    pub fn duration(&self) -> f64 {
        (self.end - self.from) / self.speed
    }
}

// Position on the circle of fifths, with relative minors on the inner ring.
// Accept both Camelot labels and common library key spellings.
fn wheel(key: &str) -> Option<(i32, bool)> {
    let label = key
        .trim()
        .to_ascii_lowercase()
        .replace('♭', "b")
        .replace('♯', "#")
        .replace(' ', "");
    if let Some(digits) = label.strip_suffix(['a', 'b'])
        && let Ok(n) = digits.parse::<i32>()
        && (1..=12).contains(&n)
    {
        return Some(((n - 8).rem_euclid(12), label.ends_with('a')));
    }
    let mut letters = label.chars();
    let mut root = match letters.next()? {
        'c' => 0,
        'd' => 2,
        'e' => 4,
        'f' => 5,
        'g' => 7,
        'a' => 9,
        'b' => 11,
        _ => return None,
    };
    let rest = letters.as_str();
    let rest = if let Some(s) = rest.strip_prefix('#') {
        root += 1;
        s
    } else if let Some(s) = rest.strip_prefix('b') {
        root -= 1;
        s
    } else {
        rest
    };
    let minor = match rest {
        "" | "maj" | "major" => false,
        "m" | "min" | "minor" => true,
        _ => return None,
    };
    let pitch: i32 = if minor { root + 3 } else { root };
    Some(((pitch * 7).rem_euclid(12), minor))
}

fn key_distance(left: &str, right: &str) -> f64 {
    match (wheel(left), wheel(right)) {
        (Some((a, minor)), Some((b, other))) => {
            let diff = (a - b).abs().min(12 - (a - b).abs());
            match (diff, minor == other) {
                (0, true) => 0.,
                (0, false) => 0.04,
                (1, true) => 0.08,
                (1, false) => 0.32,
                _ => 0.68 + 0.05 * f64::from(diff),
            }
        }
        _ => 0.48,
    }
}

fn ratio(a: f64, b: f64) -> f64 {
    // Half/double time labels can describe the same rhythm. Never actually
    // double or halve playback speed.
    let r = a / b;
    if r > 1.5 {
        r / 2.
    } else if r < 0.7 {
        r * 2.
    } else {
        r
    }
}

pub(super) fn score(
    current: &Info,
    song: &Song,
    profile: Option<&Profile>,
    settings: &Settings,
) -> f64 {
    let bpm = profile.map_or(f64::from(song.bpm), |p| p.intro.map_or(p.bpm, |g| g.bpm));
    let key = if song.key.trim().is_empty() {
        profile.map_or("", |p| p.key.as_str())
    } else {
        &song.key
    };
    let pace = if current.bpm() > 0. && bpm > 0. {
        ((ratio(current.bpm(), bpm) - 1.).abs() * 5.).min(1.)
    } else {
        0.48
    };
    let energy = profile.map_or_else(
        || {
            if bpm > 0. {
                ((bpm - 60.) / 115.).clamp(0., 1.)
            } else {
                0.5
            }
        },
        |p| p.energy,
    );
    let target = (0.45 * current.profile.energy + 0.55 * settings.energy).clamp(0., 1.);
    let rhythm = if settings.sync > 0. { 0.45 } else { 0.2 };
    rhythm * pace
        + 0.32 * key_distance(current.key(), key)
        + (0.68 - rhythm) * (energy - target).abs()
}

pub(super) fn candidates<'a>(
    queue: &'a Queue,
    played: &[i64],
    current: i64,
) -> Vec<(Vec<&'a Song>, bool)> {
    let tracks = &queue.tracks;
    let index = tracks.iter().position(|s| s.id == current);
    if queue.settings.repeat == 2 {
        return index
            .map(|i| vec![(vec![&tracks[i]], true)])
            .unwrap_or_default();
    }
    let mut heard: HashSet<_> = played.iter().copied().collect();
    heard.insert(current);
    let (before, after) = tracks.split_at(index.map_or(0, |i| i + 1));
    let wrap = queue.settings.repeat == 1 || queue.settings.smart;
    let choices: Vec<_> = after
        .iter()
        .chain(if wrap { before } else { &[] })
        .filter(|s| !heard.contains(&s.id))
        .collect();
    let mut passes = Vec::new();
    if !choices.is_empty() {
        passes.push((choices, false));
    }
    if queue.settings.repeat == 1 {
        // If all remaining tracks are unavailable we can still loop through
        // playable entries. Retry the current one only as a last resort.
        let again: Vec<_> = tracks
            .iter()
            .filter(|s| s.id != current && heard.contains(&s.id))
            .collect();
        if !again.is_empty() {
            passes.push((again, true));
        }
        if let Some(i) = index {
            passes.push((vec![&tracks[i]], true));
        }
    }
    passes
}

pub(super) fn sync_speed(current: &Info, next: &Profile, limit: f64) -> (f64, bool) {
    if limit > 0.
        && let (Some(a), Some(b)) = (current.profile.outro, next.intro)
    {
        let speed = ratio(a.bpm * current.speed, b.bpm);
        if (speed - 1.).abs() <= limit / 100. {
            return (speed, true);
        }
    }
    (1., false)
}

#[derive(Debug)]
pub(super) struct Join {
    pub at: u64,
    pub length: u64,
    pub synced: bool,
}

pub(super) fn transition(
    current: &Info,
    next: &Info,
    played: u64,
    settings: &Settings,
    manual: bool,
) -> Join {
    let rate = f64::from(RATE);
    let end = current.duration();
    let position = played as f64 / rate;
    let remaining = (end - position).max(0.);
    let cap = (current.duration() / 3.)
        .min(next.duration() / 3.)
        .min(remaining);
    let mut span = settings.fade.min(cap);
    let mut at = if manual { position } else { end - span };
    let mut synced = false;
    let (matched_speed, can_sync) = sync_speed(current, &next.profile, settings.sync);
    if let (Some(a), Some(b)) = (current.profile.outro, next.profile.intro)
        && can_sync
        && (matched_speed - next.speed).abs() < 0.00001
        && cap > 1.
    {
        let pulse = 60. / (a.bpm * current.speed);
        let anchor = (a.beat - current.from) / current.speed - (b.beat - next.from) / next.speed;
        // Round to the profile's preferred number of beats when there's room,
        // then move the start by less than one pulse. Never cut the opening.
        let group = settings.beats * pulse;
        if group > 0. && group <= cap && (span / group).round() >= 1. {
            span = ((span / group).round() * group).min(cap);
        }
        let target = if manual { position } else { end - span };
        let low = if manual { position } else { end - cap };
        let first = anchor + ((low - anchor) / pulse).ceil() * pulse;
        let start = first.max(anchor + ((target - anchor) / pulse).round() * pulse);
        if start + 0.5 <= end {
            at = start;
            span = if manual { span.min(end - at) } else { end - at };
            synced = true;
        }
    }
    let at = frames(at).max(played);
    Join {
        at,
        length: frames(span)
            .min(current.len().saturating_sub(at))
            .min(next.len() / 3),
        synced,
    }
}

#[cfg(test)]
mod tests {
    use super::super::probe::Grid;
    use super::*;
    fn track(id: i64) -> Song {
        Song {
            id,
            duration: 36.,
            ..Song::default()
        }
    }
    fn deck(bpm: f64, beat: f64) -> Info {
        let g = Some(Grid { bpm, beat });
        Info {
            song: track(1),
            profile: Profile {
                intro: g,
                outro: g,
                bpm,
                ..Profile::default()
            },
            from: 0.,
            end: 36.,
            speed: 1.,
        }
    }
    #[test]
    fn key_names_and_relative_minors() {
        assert_eq!(wheel("D♭ Major"), wheel("C#"));
        assert_eq!(wheel("E♭m"), wheel("D# min"));
        assert_eq!(wheel("8A"), wheel("A minor"));
        assert_eq!(wheel("C major"), wheel("8B"));
        assert!(key_distance("A minor", "C") < key_distance("A minor", "D#"));
        assert!(key_distance("C", "G") < key_distance("C", "?"));
        assert!(wheel("14B").is_none());
    }
    #[test]
    fn matches_phase_and_tempo_without_rushing_extreme_pairs() {
        let settings = Settings {
            sync: 5.,
            fade: 8.,
            beats: 4.,
            ..Settings::default()
        };
        let a = deck(120., 0.13);
        let mut b = deck(124., 0.28);
        let (speed, matched) = sync_speed(&a, &b.profile, settings.sync);
        assert!(matched);
        b.speed = speed;
        let join = transition(&a, &b, 0, &settings, false);
        assert!(join.synced && join.length.abs_diff(frames(8.)) < frames(0.5));
        let error = join.at as f64 / f64::from(RATE) + 0.28 / speed - 0.13;
        assert!((error * 2. - (error * 2.).round()).abs() < 0.0001);
        assert_eq!(join.at + join.length, a.len());
        assert_eq!(sync_speed(&a, &deck(92., 0.).profile, 6.), (1., false));
        assert_eq!(sync_speed(&a, &deck(60., 0.).profile, 6.), (1., true));
        assert_eq!(sync_speed(&a, &b.profile, 0.), (1., false));
        let now = transition(&a, &b, frames(12.), &settings, true);
        assert!(now.at >= frames(12.) && now.at <= frames(12.5));
    }
    #[test]
    fn fair_passes_with_live_changes() {
        let mut q = Queue {
            tracks: (1..=4).map(track).collect(),
            settings: Settings {
                repeat: 1,
                ..Settings::default()
            },
        };
        let ids = |q: &Queue, heard: &[i64], now| {
            candidates(q, heard, now)
                .into_iter()
                .map(|(v, p)| (v.iter().map(|s| s.id).collect::<Vec<_>>(), p))
                .collect::<Vec<_>>()
        };
        assert_eq!(
            ids(&q, &[1, 3], 3),
            vec![(vec![4, 2], false), (vec![1], true), (vec![3], true)]
        );
        q.tracks.remove(1);
        q.tracks.push(track(9));
        assert_eq!(ids(&q, &[1, 3, 4], 4)[0], (vec![9], false));
        assert_eq!(
            ids(&q, &[1, 3, 4, 9], 9),
            vec![(vec![1, 3, 4], true), (vec![9], true)]
        );
        q.settings.repeat = 0;
        assert!(ids(&q, &[1, 3, 4, 9], 9).is_empty());
        assert_eq!(ids(&q, &[4], 4), vec![(vec![9], false)]);
        q.settings.smart = true;
        assert_eq!(ids(&q, &[4], 4), vec![(vec![9, 1, 3], false)]);
        q.settings.repeat = 2;
        assert_eq!(ids(&q, &[1, 3], 3), vec![(vec![3], true)]);
    }
}
