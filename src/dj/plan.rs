use crate::{
    cloud,
    domain::{MODELS, Recipe, random_seed},
    library::{Library, checked_name},
    tuning::Tuning,
};
use anyhow::{Result, ensure};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Idea {
    pub title: String,
    pub arrangement: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields)]
pub struct Brief {
    pub title: String,
    pub prompt: String,
    pub intro: String,
    pub middle: String,
    pub ending: String,
    pub model: String,
    pub genre: String,
    pub key: String,
    pub bpm: u16,
    pub minutes: Option<u32>,
    pub track_seconds: u32,
    pub crossfade: u32,
    pub seed: Option<u32>,
    #[serde(skip_serializing_if = "std::ops::Not::not")]
    pub same_seed: bool,
    pub settings: Option<Tuning>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    pub ideas: Vec<Option<Idea>>,
}

impl Default for Brief {
    fn default() -> Self {
        Self {
            title: String::new(),
            prompt: String::new(),
            intro: String::new(),
            middle: String::new(),
            ending: String::new(),
            model: "flash".into(),
            genre: String::new(),
            key: String::new(),
            minutes: None,
            track_seconds: 300,
            crossfade: 16,
            bpm: 0,
            seed: None,
            same_seed: false,
            settings: None,
            ideas: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, Serialize)]
pub struct Part {
    pub section: &'static str,
    pub energy: u32,
    pub start: u32,
    pub arrangement: String,
    pub recipe: Recipe,
}

#[derive(Debug, Clone, Serialize)]
pub struct Plan {
    pub brief: Brief,
    pub seconds: u32,
    pub source_seconds: u32,
    pub parts: Vec<Part>,
}

// Recognise explicit units, never bare numbers. A time in the duration control
// always wins. Remove the *set* time from the individual generation prompts.
fn quantity(text: &str, units: &[&str]) -> Option<(f64, std::ops::Range<usize>, bool)> {
    for (start, first) in text.char_indices() {
        if !first.is_ascii_alphanumeric() || text[..start].ends_with(char::is_alphanumeric) {
            continue;
        }
        let s = &text[start..];
        let n = s
            .find(|c: char| {
                if first.is_ascii_digit() {
                    !c.is_ascii_digit() && c != '.'
                } else {
                    !c.is_ascii_alphabetic()
                }
            })
            .unwrap_or(s.len());
        let amount = match s[..n].to_ascii_lowercase().as_str() {
            "an" | "one" | "en" => 1.,
            "two" | "to" => 2.,
            "three" | "tre" => 3.,
            "four" | "fire" => 4.,
            other => match other.parse::<f64>() {
                Ok(n) if n.is_finite() => n,
                _ => continue,
            },
        };
        let rest = s[n..].trim_start_matches([' ', '-', '\t']);
        for unit in units {
            if let Some(word) = rest.get(..unit.len())
                && word.eq_ignore_ascii_case(unit)
                && !rest[unit.len()..].starts_with(char::is_alphabetic)
            {
                let end = text.len() - rest.len() + unit.len();
                return Some((
                    amount,
                    start..end,
                    unit.starts_with('h') || unit.starts_with("time") || unit.starts_with('س'),
                ));
            }
        }
    }
    None
}

// Only infer a single, explicit tempo. A multi-tempo description should
// stay in the prompt instead of locking the whole song to its first number.
pub(crate) fn prompt_tempo(text: &str) -> Option<u16> {
    let (bpm, range, _) = quantity(text, &["bpm"])?;
    // In "118–124 BPM" only the second number carries a unit.
    let prefix = text[..range.start].trim_end().to_ascii_lowercase();
    let range_start = prefix
        .strip_suffix(['-', '–', '—', '/'])
        .or_else(|| prefix.strip_suffix(" to"));
    if range_start.is_some_and(|s| s.trim_end().ends_with(|c: char| c.is_ascii_digit()))
        || !(30.0..=300.0).contains(&bpm)
        || quantity(&text[range.end..], &["bpm"]).is_some()
    {
        return None;
    }
    Some(bpm.round() as u16)
}

// Keep an explicit tempo in an enhanced prompt even when the writer omitted
// it or guessed another one. Leave instrument names such as "909" alone.
pub(crate) fn keep_tempo(mut caption: &str, bpm: u16) -> String {
    let mut result = String::new();
    let tempo = format!("{bpm} BPM");
    while let Some((_, range, _)) = quantity(caption, &["bpm"]) {
        result.push_str(&caption[..range.start]);
        result.push_str(&tempo);
        caption = &caption[range.end..];
    }
    if result.is_empty() {
        result.push_str(&tempo);
        result.push_str(". ");
    }
    result.push_str(caption);
    result
}

fn set_length(text: &mut String) -> Option<u32> {
    *text = text
        .chars()
        .map(|c| match c {
            '٠'..='٩' => char::from(b'0' + (c as u32 - '٠' as u32) as u8),
            '٫' => '.',
            _ => c,
        })
        .collect();
    // Expand multi-word quantities before looking for shorter matches like
    // "an hour". ASCII folding preserves byte offsets in mixed-language text.
    let lower = text.to_ascii_lowercase();
    for (phrase, replacement) in [
        ("an hour and a half", "90 min"),
        ("one hour and a half", "90 min"),
        ("1 hour and a half", "90 min"),
        ("one and a half hours", "90 min"),
        ("an hour and a quarter", "75 min"),
        ("half an hour", "30 min"),
        ("a half-hour", "30 min"),
        ("half hour", "30 min"),
        ("half-hour", "30 min"),
        ("ninety minutes", "90 min"),
        ("sixty minutes", "60 min"),
        ("thirty minutes", "30 min"),
    ] {
        if let Some(start) = lower.find(phrase)
            && !text[..start].ends_with(char::is_alphanumeric)
            && !text[start + phrase.len()..].starts_with(char::is_alphanumeric)
        {
            text.replace_range(start..start + phrase.len(), replacement);
            break;
        }
    }
    let (n, mut range, hours) = quantity(
        text,
        &[
            "hours",
            "hour",
            "hrs",
            "hr",
            "h",
            "minutes",
            "minute",
            "mins",
            "min",
            "m",
            "time",
            "timer",
            "minut",
            "minutter",
            "دقيقة",
            "دقائق",
            "ساعات",
            "ساعة",
        ],
    )?;
    let mut minutes = if hours { n * 60. } else { n };
    if hours {
        let tail = &text[range.end..];
        let offset = tail.len() - tail.trim_start().len();
        if let Some((m, extra, _)) = quantity(
            tail,
            &[
                "minutes",
                "minute",
                "mins",
                "min",
                "m",
                "minutter",
                "minut",
                "دقيقة",
                "دقائق",
            ],
        ) && (extra.start == offset
            || matches!(
                tail[..extra.start].trim().to_ascii_lowercase().as_str(),
                "and" | "og" | "و"
            ))
        {
            minutes += m;
            range.end += extra.end;
        } else if tail.starts_with(|c: char| c.is_ascii_digit()) {
            let digits = tail.bytes().take_while(u8::is_ascii_digit).count();
            if digits == 2 {
                minutes += tail[..digits].parse::<f64>().ok()?;
                range.end += digits;
            }
        }
    }
    if text[..range.start].trim().is_empty()
        && text[range.end..]
            .get(..4)
            .is_some_and(|s| s.eq_ignore_ascii_case(" of "))
    {
        range.end += 4;
    }
    text.replace_range(range, " ");
    Some(minutes.round() as u32)
}

// A pasted brief can use the same three named parts as the form.
fn split_prompt(brief: &mut Brief) {
    let raw = brief.prompt.clone();
    let lower = raw.to_ascii_lowercase();
    let mut markers = vec![];
    for (section, labels) in [
        (0, &["intro:", "opening:", "مقدمة:"][..]),
        (1, &["middle:", "mid:", "peak:", "midte:", "الوسط:"][..]),
        (
            2,
            &[
                "ending:",
                "end:",
                "outro:",
                "closing:",
                "afslutning:",
                "الخاتمة:",
            ][..],
        ),
    ] {
        for label in labels {
            if let Some(pos) = lower.find(label)
                && !raw[..pos].ends_with(char::is_alphanumeric)
            {
                markers.push((pos, pos + label.len(), section));
            }
        }
    }
    markers.sort_unstable();
    let clean = |s: &str| {
        s.trim_matches(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | '|' | '-'))
            .to_owned()
    };
    if let Some(first) = markers.first() {
        brief.prompt = clean(&raw[..first.0]);
        for (i, &(_, start, section)) in markers.iter().enumerate() {
            let end = markers.get(i + 1).map_or(raw.len(), |m| m.0);
            let field = match section {
                0 => &mut brief.intro,
                1 => &mut brief.middle,
                _ => &mut brief.ending,
            };
            if field.trim().is_empty() {
                *field = clean(&raw[start..end])
            }
        }
    } else {
        brief.prompt = clean(&raw);
    }
}

fn tempo(brief: &Brief) -> u16 {
    if brief.bpm != 0 {
        return brief.bpm;
    }
    let style = format!("{} {}", brief.genre, brief.prompt).to_lowercase();
    if let Some((bpm, ..)) = quantity(&style, &["bpm"]) {
        return bpm.round() as u16;
    }
    genre_tempo(&style)
}

pub(crate) fn genre_tempo(style: &str) -> u16 {
    for (names, bpm) in [
        (&["drum and bass", "drum & bass", "dnb", "jungle"][..], 174),
        (&["hardstyle", "hard techno"], 150),
        (&["trance", "psytrance"], 138),
        (&["melodic techno", "progressive house"], 124),
        (&["techno"], 132),
        (&["deep house", "organic house", "afro house"], 120),
        (&["house", "dance", "garage"], 126),
        (&["disco", "funk"], 116),
        (&["dubstep", "trap"], 140),
        (&["afrobeat", "amapiano"], 110),
        (&["hip-hop", "hip hop", "jazz", "downtempo", "chill"], 90),
        (&["ambient", "lo-fi", "lofi"], 78),
    ] {
        if names.iter().any(|s| style.contains(s)) {
            return bpm;
        }
    }
    120
}

pub(crate) fn explicit_key(prompt: &str) -> Option<String> {
    let mut words = prompt
        .split_whitespace()
        .map(|s| s.trim_matches([',', '.', ';', ':', '!', '(', ')']));
    let mut previous = words.next()?;
    for mode in words {
        if (mode.eq_ignore_ascii_case("major") || mode.eq_ignore_ascii_case("minor"))
            && previous.starts_with(['A', 'B', 'C', 'D', 'E', 'F', 'G'])
            && matches!(&previous[1..], "" | "#" | "b" | "♭" | "♯")
        {
            return Some(format!("{} {}", previous, mode.to_ascii_lowercase()));
        }
        previous = mode;
    }
    None
}

// Each cue has its own arrangement. Keep instrumentation genre-neutral so
// the arc also works with acoustic, ambient and non-club briefs.
pub(crate) fn stock_cue(text: &str) -> bool {
    MOTIFS.contains(&text.trim().trim_end_matches('.'))
}

const MOTIFS: &[&str] = &[
    "introduce a single recurring motif in open space",
    "let a low ostinato answer the main phrase",
    "weave syncopated accents through a steady pulse",
    "echo a short motif over changing chords",
    "pass a two-note figure between alternating rhythmic layers",
    "build tension by layering interlocking rhythms",
    "alternate short phrases between high and low registers",
    "open up the harmony above a rolling bass figure",
    "use call and response over a repeating groove",
    "interleave a rising melody with a descending bass line",
    "let a recurring low accent push against syncopated stabs",
    "strip back to the rhythm, then reveal a new countermelody",
    "bring in a wide, memorable melodic hook",
    "open the texture from a single rhythmic figure into a full ensemble",
    "contrast a spacious breakdown with a full return",
    "build a long crescendo around a new rhythmic figure",
    "answer the main theme with a sustained upper voice",
    "keep the bass pulse moving while the melody dissolves into echoes",
    "let the chords breathe between short rhythmic phrases",
    "return to the opening texture with a softer variation",
    "resolve the opening motif with a lingering final chord",
];
const KEYS: [&str; 10] = [
    "A minor", "E minor", "B minor", "D major", "A major", "E major", "C# minor", "F# minor",
    "B minor", "E minor",
];

fn energy(section: &str, note: &str, i: u32, n: u32) -> u32 {
    let note = note.to_lowercase();
    let baseline = match section {
        "intro" => 24 + 110 * i / n,
        "ending" => 20 + 150 * (n - 1 - i) / n,
        _ => (96. - 64. * (i as f32 / (n - 1) as f32 - 0.62).abs()).round() as u32,
    };
    if ["peak", "explosive", "high energy", "intense", "euphoric"]
        .iter()
        .any(|s| note.contains(s))
    {
        return 58 + baseline * 42 / 100;
    }
    if [
        "gentle",
        "ambient",
        "quiet",
        "calm",
        "soft",
        "low energy",
        "chill",
    ]
    .iter()
    .any(|s| note.contains(s))
    {
        return 12 + baseline / 3;
    }
    baseline
}

impl Brief {
    fn part(
        &self,
        index: u32,
        count: u32,
        seconds: u32,
        start: u32,
        names: &mut crate::titles::Names,
    ) -> Result<Part> {
        let edge = (count / 5).max(1);
        let (section, custom, default) = if index < edge {
            (
                "intro",
                &self.intro,
                "Gradually introduce the pulse and leave room to build",
            )
        } else if index >= count - edge {
            (
                "ending",
                &self.ending,
                "Ease out of the peak and bring the theme home",
            )
        } else {
            (
                "middle",
                &self.middle,
                "Develop the groove into a dancefloor peak",
            )
        };
        let custom = custom.trim();
        let energy = energy(section, custom, index, count);
        let last = MOTIFS.len() - 1;
        let motif = if index == 0 {
            0
        } else if index + 1 == count {
            last
        } else if count as usize <= MOTIFS.len() {
            (index * last as u32 + (count - 1) / 2) as usize / (count - 1) as usize
        } else {
            1 + (index - 1) as usize % (last - 1)
        };
        let motif_note = MOTIFS[motif];
        let (title, idea) = if let Some(Some(change)) = self.ideas.get(index as usize) {
            let title = change.title.trim();
            let text = change.arrangement.trim();
            ensure!(
                !title.is_empty()
                    && !title.chars().any(char::is_control)
                    && !text.is_empty()
                    && text.chars().count() <= 200,
                "Give track {} a title and an arrangement of up to 200 characters.",
                index + 1
            );
            (title.to_owned(), text)
        } else {
            (
                names.pick(&crate::titles::Source {
                    prompt: self.prompt.clone(),
                    genre: self.genre.clone(),
                    note: custom.to_string(),
                    section: section.into(),
                    arrangement: motif_note.into(),
                    ..Default::default()
                }),
                motif_note,
            )
        };
        let cue = if index == 0 {
            "Start clean, finish on a steady beat"
        } else if index + 1 == count {
            "Mix in on the beat, give the set a deliberate final resolution"
        } else {
            "Steady, uncluttered beats at both ends for DJ mixing"
        };
        let note = if custom.is_empty() { default } else { custom };
        let mut prompt = String::new();
        for line in [self.prompt.trim(), note] {
            if !line.is_empty() {
                prompt.push_str(line);
                if !line.ends_with(['.', '!', '?', '。']) {
                    prompt.push('.')
                }
                prompt.push(' ');
            }
        }
        prompt.push_str(&format!(
            "DJ set {section}, energy {energy}/100, {}. {cue}.",
            idea.trim_end_matches('.')
        ));
        let key = if self.key.trim().is_empty() {
            KEYS[(index as usize / 2) % KEYS.len()].to_owned()
        } else {
            self.key.trim().to_owned()
        };
        let recipe = Recipe {
            title,
            model: self.model.clone(),
            genre: self.genre.clone(),
            bpm: self.bpm,
            key,
            seconds,
            prompt,
            seed: if self.same_seed {
                self.seed
            } else {
                self.seed.map(|s| (s + index) & 0x7fff_ffff)
            },
            same_seed: self.same_seed,
            settings: self.settings.clone(),
            ..Default::default()
        };
        recipe.validate()?;
        Ok(Part {
            section,
            arrangement: idea.to_owned(),
            energy,
            start,
            recipe,
        })
    }

    pub fn plan(mut self) -> Result<Plan> {
        let cloud_model = cloud::model(&self.model);
        ensure!(
            cloud_model.is_some() || MODELS.iter().any(|m| m.0 == self.model),
            "Choose a music model."
        );
        // A duration inside "Intro: …" applies to the section, never to the
        // whole mix. The track model can still use those words as guidance.
        split_prompt(&mut self);
        let inferred = set_length(&mut self.prompt);
        let minutes = self.minutes.or(inferred).unwrap_or(60);
        ensure!(
            (1..=240).contains(&minutes),
            "Choose a set length from 1 to 240 minutes."
        );
        self.minutes = Some(minutes);
        self.prompt = self
            .prompt
            .trim_matches(|c: char| c.is_whitespace() || matches!(c, ',' | ';' | '|' | '-'))
            .split_whitespace()
            .collect::<Vec<_>>()
            .join(" ");
        ensure!(
            [
                &self.prompt,
                &self.intro,
                &self.middle,
                &self.ending,
                &self.genre
            ]
            .iter()
            .any(|s| !s.trim().is_empty()),
            "Describe a DJ set or one of its sections."
        );
        if self.genre.is_empty() {
            let genre = crate::assist::labels(&self.prompt).0;
            if genre != "Instrumental" {
                self.genre = genre.to_owned();
            }
        }
        if self.bpm != 0
            && let Some((_, range, _)) = quantity(&self.prompt, &["bpm"])
        {
            self.prompt
                .replace_range(range, &format!("{} BPM", self.bpm));
        }
        self.bpm = tempo(&self);
        if self.key.trim().is_empty() {
            self.key = explicit_key(&self.prompt).unwrap_or_default();
        }
        ensure!(
            (30..=300).contains(&self.bpm),
            "Choose a tempo from 30 to 300 BPM."
        );
        ensure!(
            self.seed.is_none_or(|s| s <= 0x7fff_ffff),
            "Invalid starting seed."
        );
        if self.title.trim().is_empty() {
            self.title = crate::titles::Source {
                prompt: self.prompt.clone(),
                genre: self.genre.clone(),
                note: format!("{}. {}. {}", self.intro, self.middle, self.ending),
                section: "set".into(),
                ..Default::default()
            }
            .first();
            if self.title == "Untitled" {
                self.title = format!("{minutes} min DJ set");
            }
        }
        self.title = checked_name(&self.title)?.to_owned();
        ensure!(
            !self.title.chars().any(char::is_control),
            "Use a single line for the set name."
        );
        let seconds = minutes * 60;
        let minimum = cloud_model.map_or(10, |m| m.min);
        let cap = self.track_seconds.min(cloud_model.map_or(300, |m| m.max));
        ensure!(
            (30..=300).contains(&self.track_seconds) && cap >= minimum,
            "Choose a track length between 30 and 300 seconds, within the model’s range."
        );
        self.track_seconds = cap;
        ensure!(
            (2..=32).contains(&self.crossfade),
            "Choose a transition between 2 and 32 seconds."
        );
        // At least three parts, even in a one-minute audition. A short set
        // gets shorter blends so there is always some solo time in each cue.
        let fade = self.crossfade.min(cap / 3).min(seconds / 9);
        self.crossfade = fade;
        let count = (seconds - fade).div_ceil(cap - fade).max(3);
        ensure!(
            count <= 100,
            "This would need over 100 tracks. Increase the track length or choose a shorter set."
        );
        let total = seconds + (count - 1) * fade;
        ensure!(
            self.ideas.len() <= count as usize,
            "There are more track ideas than slots in this set."
        );
        ensure!(
            total >= count * minimum,
            "This set is too short for the model’s minimum track length. Choose a longer set."
        );
        // The playlist and album already carry the set name. Preserve
        // reviewed names, even when a later slot has a manual override.
        let mut names = crate::titles::Names::default();
        names.reserve(&self.title);
        for idea in self.ideas.iter().flatten() {
            names.reserve(&idea.title);
        }
        let mut parts = Vec::with_capacity(count as usize);
        let mut start = 0;
        let mut seeds = std::collections::BTreeSet::new();
        for i in 0..count {
            let duration = total / count + u32::from(i < total % count);
            let mut part = self.part(i, count, duration, start, &mut names)?;
            if cloud_model.is_none() && self.seed.is_none() {
                let mut value = random_seed()?;
                while !seeds.insert(value) {
                    value = random_seed()?
                }
                part.recipe.seed = Some(value);
            }
            parts.push(part);
            start += duration - fade;
        }
        Ok(Plan {
            brief: self,
            seconds,
            source_seconds: total,
            parts,
        })
    }

    pub(super) fn bridge(&self, number: u32, seconds: u32) -> Result<Recipe> {
        let mut base = self.clone();
        base.ideas.clear();
        let mut r = base
            .part(number / 2, number, seconds, 0, &mut Default::default())?
            .recipe;
        r.title = format!("{} · Bridge {number:02}", self.title);
        r.seed = if self.seed.is_none() && cloud::model(&self.model).is_none() {
            Some(random_seed()?)
        } else if self.same_seed {
            self.seed
        } else {
            self.seed.map(|s| (s + number) & 0x7fff_ffff)
        };
        r.key = if self.key.is_empty() {
            KEYS[(((number - 1) / 2) as usize) % KEYS.len()].into()
        } else {
            self.key.clone()
        };
        Ok(r)
    }
}

impl Library {
    pub fn plan_set(&self, mut brief: Brief) -> Result<Plan> {
        if cloud::model(&brief.model).is_none() && brief.settings.is_none() {
            brief.settings = Some(self.saved_tuning(&brief.model)?)
        }
        brief.plan()
    }
}
