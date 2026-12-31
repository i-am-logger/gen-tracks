//! A complete offline arrangement, also used as musical direction for writers.
//! Tempo and register vary less within an album, and a recurring production
//! detail connects its opener, central peak and closing track.
use super::{Mode, Request, Song, pinned};
use crate::dj;

const MELODIES: [&str; 10] = [
    "a rising three-note question with a low reply",
    "a descending hook that lands just behind the beat",
    "a long held tone over changing chords",
    "a skipping melody with wide intervals",
    "short repeated notes resolving into a high refrain",
    "a circular figure whose last note changes on every pass",
    "two interlocking lines in different registers",
    "a low, unhurried tune with a bright answering phrase",
    "a syncopated hook with a beat of silence before each return",
    "a high, arching line that gradually falls into the bass",
];
const SHAPES: [&str; 10] = [
    "Open with the hook alone, then build layers in pairs.",
    "Start in full flow and strip back to a bare pulse halfway through.",
    "Hold back the main theme until a sudden lift in the last third.",
    "Trade short phrases between foreground and background, then stop cleanly.",
    "Move from a close, dry sound into a wide, reverberant finish.",
    "Interrupt the groove with a suspended chord, then return in half time.",
    "Let the bass introduce the theme before the lead takes it over.",
    "Alternate long flowing passages with sharp, clipped accents.",
    "Start softly, crest early, then end on a sparse reprise.",
    "Build a slow crescendo around a steady ostinato and leave the last note hanging.",
];
const FEELS: [&str; 8] = [
    "weightless, with a soft rolling pulse",
    "restless, driven by offbeat accents",
    "intimate, with a spacious backbeat",
    "playful, with a lazy swing",
    "urgent, with a tightly clipped rhythm",
    "wistful, with a swaying bass figure",
    "hypnotic, with shifting cross accents",
    "expansive, with a steady low pulse",
];
const THREADS: [&str; 5] = [
    "warm tape grain and a distant echo",
    "a dry foreground against a shimmering backdrop",
    "soft saturation and tightly framed bass",
    "a close, breathy texture with a long reverb tail",
    "rounded attacks and luminous upper harmonies",
];
const KEYS: [&str; 12] = [
    "A minor",
    "C major",
    "G major",
    "E minor",
    "B minor",
    "D major",
    "A major",
    "F# minor",
    "C# minor",
    "E major",
    "B major",
    "A♭ minor",
];

// Keep unusual or tightly specified styles instrument-neutral.
fn leads(style: &str, prompt: &str) -> &'static [&'static str] {
    let has = |items: &[&str]| items.iter().any(|word| style.contains(word));
    if prompt.contains("a cappella")
        || prompt
            .split(|c: char| !c.is_alphabetic())
            .any(|word| matches!(word, "only" | "solo" | "without" | "no" | "acapella"))
    {
        return &[];
    }
    if has(&["afrobeat", "amapiano", "afro house"]) {
        &[
            "bright guitar",
            "rolling bass",
            "electric piano",
            "pitched percussion",
            "brass stabs",
            "plucked strings",
            "organ",
            "airy synth",
        ]
    } else if has(&["reggae", "latin", "salsa", "bachata"]) {
        &[
            "muted guitar",
            "electric bass",
            "syncopated piano",
            "brass stabs",
            "organ",
            "pitched percussion",
            "nylon guitar",
            "saxophone",
        ]
    } else if has(&["jazz", "swing", "bossa", "blues", "soul", "r&b", "gospel"]) {
        &[
            "muted trumpet",
            "upright bass",
            "electric piano",
            "tenor sax",
            "hollow-body guitar",
            "vibraphone",
            "alto sax",
            "organ",
        ]
    } else if has(&["classical", "orchestra", "cinematic", "chamber", "symphon"]) {
        &[
            "solo cello",
            "grand piano",
            "woodwinds",
            "violas",
            "harp",
            "French horn",
            "violins",
            "clarinet",
        ]
    } else if has(&["acoustic", "folk", "country", "bluegrass"]) {
        &[
            "fingerpicked guitar",
            "fiddle",
            "upright bass",
            "mandolin",
            "upright piano",
            "harmonica",
            "nylon strings",
            "slide guitar",
        ]
    } else if has(&["metal", "rock", "punk", "grunge"]) {
        &[
            "overdriven guitar",
            "picked bass",
            "doubled guitars",
            "guitar harmonics",
            "fuzz bass",
            "palm-muted guitar",
            "octave guitars",
            "sustained guitar",
        ]
    } else if has(&[
        "hip hop",
        "hip-hop",
        "trap",
        "lo-fi",
        "lofi",
        "rap",
        "downtempo",
    ]) {
        &[
            "filtered keys",
            "sub bass",
            "muted strings",
            "chopped piano",
            "plucked guitar",
            "synth brass",
            "electric piano",
            "pitched percussion",
        ]
    } else if has(&["house", "disco", "funk", "garage"]) {
        &[
            "electric piano",
            "rubbery synth bass",
            "muted guitar",
            "organ stabs",
            "glass plucks",
            "pitched percussion",
            "string swells",
            "dub chords",
        ]
    } else if has(&["ambient", "drone", "new age"]) {
        &[
            "bowed glass",
            "soft pads",
            "plucked harmonics",
            "felt piano",
            "layered strings",
            "low drones",
            "tape loops",
            "chimes",
        ]
    } else if has(&[
        "techno",
        "electro",
        "synth",
        "trance",
        "drum and bass",
        "drum & bass",
        "jungle",
        "dnb",
        "edm",
        "dubstep",
        "dance",
    ]) {
        &[
            "resonant synth",
            "deep sub bass",
            "metallic plucks",
            "detuned saws",
            "stereo arpeggios",
            "FM bells",
            "gated pads",
            "pulsing square waves",
        ]
    } else if has(&["pop"]) {
        &[
            "bright piano",
            "clean guitar",
            "pulsing synth",
            "muted bass",
            "layered keys",
            "string accents",
            "acoustic guitar",
            "plucked synth",
        ]
    } else {
        &[]
    }
}

// Starting points for styles outside the DJ set planner. These influence
// suggestions only. An explicit tempo always wins.
fn tempo(style: &str) -> u16 {
    for (terms, bpm) in [
        (&["reggaeton"][..], 96),
        (&["reggae", "dub reggae"], 78),
        (&["punk"], 164),
        (&["metal"], 144),
        (&["synthwave", "funk rock"], 106),
        (&["r&b", "soul", "blues", "rap"], 88),
        (
            &[
                "folk",
                "acoustic",
                "country",
                "classical",
                "orchestra",
                "cinematic",
            ],
            96,
        ),
    ] {
        if terms.iter().any(|tag| crate::assist::mentions(style, tag)) {
            return bpm;
        }
    }
    dj::genre_tempo(style)
}

pub(super) fn arrange(request: &Request, seed: u32) -> Vec<Song> {
    let r = &request.recipe;
    let album = request.mode == Mode::Album;
    let diversity = request.diversity as usize;
    let count = request.count as usize;
    let prompt = r.prompt.trim();
    let style = if r.genre.trim().is_empty() {
        prompt
    } else {
        r.genre.trim()
    }
    .to_lowercase();
    let leads = leads(&style, &prompt.to_lowercase());
    let (fixed_bpm, fixed_key) = pinned(r);
    let base = tempo(&style) as i32;
    let spread = (if album { 5 } else { 9 }) * diversity as i32;
    let start = seed as usize;
    let thread = THREADS[start % THREADS.len()];
    let center = start % KEYS.len();
    let peak = (count * 2 / 3).min(count.saturating_sub(2));
    let mut tracks = Vec::with_capacity(count);
    for i in 0..count {
        let offset = if album {
            if i == 0 {
                -75
            } else if i + 1 == count {
                -100
            } else if i == peak {
                100
            } else {
                (i as i32 * 47 % 121) - 54
            }
        } else {
            ((i * 13 + start % 19) % 19) as i32 * 11 - 99
        };
        let bpm = fixed_bpm.unwrap_or_else(|| {
            (base + (offset as f64 * spread as f64 / 10000.).round() as i32).clamp(30, 300) as u16
        });
        let key_count = 1 + diversity * (if album { 5 } else { KEYS.len() - 1 }) / 100;
        let key = fixed_key.clone().unwrap_or_else(|| {
            let step = if album && i + 1 == count {
                0
            } else {
                i % key_count
            };
            KEYS[(center + step) % KEYS.len()].to_owned()
        });
        // Each block of ten cycles the form relative to the melody, giving
        // 100 distinct pairs even with fixed tempo, key and low diversity.
        let melody = MELODIES[(start + i * 3) % MELODIES.len()];
        let shape = SHAPES[(start / 10 + i * 7 + i / 10) % SHAPES.len()];
        let lead_count = 1 + diversity * (if album { 3 } else { 7 }) / 100;
        let lead = if leads.is_empty() {
            String::new()
        } else {
            format!(
                " on {}",
                leads[(start / 100 + i % lead_count) % leads.len()]
            )
        };
        let feel = if diversity < 20 {
            String::new()
        } else {
            // Shift the groove after each full rotation of the rhythms.
            // Otherwise every return of a given instrument gets the same pulse.
            let feel_count = 1 + 7 * diversity / 100;
            format!(
                ", {}",
                FEELS[(start / 1000 + i + i / feel_count) % feel_count]
            )
        };
        let mut text = format!(
            "{}{}",
            prompt,
            if prompt.ends_with(['.', '!', '?']) {
                ""
            } else {
                "."
            }
        );
        if album {
            let role = if i == 0 {
                "Opening track"
            } else if i + 1 == count {
                "Closing reprise"
            } else if i == peak {
                "Emotional peak"
            } else {
                "Album cut"
            };
            text.push_str(&format!(" {role} with {thread}."));
        }
        let mut target = r.clone();
        target.bpm = bpm;
        target.key = key.clone();
        let extra = target
            .caption()
            .chars()
            .count()
            .saturating_sub(prompt.chars().count());
        let budget = target
            .caption_limit()
            .unwrap_or(usize::MAX)
            .saturating_sub(extra)
            .min(2000);
        let detailed = format!(" Feature {melody}{lead}{feel}. {shape}");
        if text.chars().count() + detailed.chars().count() <= budget {
            text.push_str(&detailed);
        } else {
            // Keep the user's complete brief. Drop optional production cues
            // first for long prompts on models with a short context.
            text = format!("{prompt} · {melody}. {shape}");
        }
        tracks.push(Song {
            title: String::new(),
            prompt: text,
            bpm,
            key,
        });
    }
    tracks
}
