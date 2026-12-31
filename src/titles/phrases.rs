//! Prefer a hook, scene or musical detail that is actually in the brief.
//! Keep Unicode words intact. Never slice a sentence after N words.
use super::{Source, key};
use std::collections::HashMap;

fn clean(s: &str) -> String {
    s.trim_matches(|c: char| c.is_whitespace() || ",.!?;:…-–—|/\"'“”‘’«»。！？،".contains(c))
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

pub(super) fn usable(text: &str, words: usize) -> bool {
    let t = text.trim();
    !t.is_empty()
        && t.chars().count() <= 64
        && !t.chars().any(char::is_control)
        && t.chars().any(char::is_alphabetic)
        && t.split_whitespace().count() <= words
        && !t.contains(['[', ']', '{', '}', '<', '>', '_'])
        && !matches!(
            key(t).as_str(),
            "untitled"
                | "untitled track"
                | "instrumental"
                | "chorus"
                | "verse"
                | "intro"
                | "outro"
                | "bridge"
                | "hook"
                | "music"
                | "track"
                | "song"
                | "dj set"
        )
}

fn title_case(s: &str) -> String {
    // Keep mixed-case names, acronyms and scripts with their own conventions.
    s.split_whitespace()
        .enumerate()
        .map(|(i, w)| {
            if i > 0
                && matches!(
                    w,
                    "a" | "an"
                        | "the"
                        | "on"
                        | "of"
                        | "at"
                        | "in"
                        | "with"
                        | "to"
                        | "from"
                        | "and"
                        | "for"
                        | "by"
                        | "over"
                        | "under"
                        | "through"
                        | "into"
                        | "or"
                )
            {
                return w.to_owned();
            }
            let mut chars = w.chars();
            let Some(c) = chars.next() else {
                return String::new();
            };
            c.to_uppercase().chain(chars).collect()
        })
        .collect::<Vec<_>>()
        .join(" ")
}

pub(super) fn writer_title(name: &str, source: &Source) -> Option<String> {
    let name = name.trim().trim_matches(['"', '“', '”', '«', '»']).trim();
    if !usable(name, 7) || name.contains("://") || name.contains("**") {
        return None;
    }
    let lower = key(name);
    let words = tokens(&lower);
    let first = lower.split_whitespace().next()?;
    let numbered = first.trim_end_matches(['.', ')', ':']);
    if (first != numbered && numbered.chars().all(|c| c.is_ascii_digit()))
        || has(
            &words,
            "bpm|time signature|chord progression|song title|track title|hi hat pattern|tempo shift|studio recording|production notes|mixing instructions",
        )
        || matches!(lower.as_str(), "final chorus" | "drum solo" | "the end")
        || lower == key(&source.genre)
        || lower == key(&prompt_style(&source.prompt))
        || lower == key(&source.arrangement)
        || matches!(first, "track" | "song" | "take" | "title")
            && words.chars().any(char::is_numeric)
    {
        return None;
    }
    // Preserve deliberately stylized names, punctuation and non-Latin scripts.
    Some(
        if name.is_ascii() && name.chars().all(|c| !c.is_ascii_uppercase()) {
            title_case(name)
        } else {
            name.to_owned()
        },
    )
}

fn quoted(text: &str) -> Vec<String> {
    let mut found = vec![];
    for (left, right) in [('"', '"'), ('“', '”'), ('«', '»'), ('‘', '’'), ('「', '」')]
    {
        let mut rest = text;
        while let Some((before, tail)) = rest.split_once(left) {
            let Some((inside, next)) = tail.split_once(right) else {
                break;
            };
            let value = clean(inside);
            let before = key(before);
            if usable(&value, 7)
                && ![
                    "like",
                    "similar to",
                    "in the style of",
                    "inspired by",
                    "sound of",
                ]
                .iter()
                .any(|s| before.ends_with(s))
            {
                found.push(value);
            }
            rest = next;
        }
    }
    found
}

pub(super) fn hooks(text: &str) -> Vec<String> {
    let mut chorus = false;
    let mut phrases: Vec<(bool, String)> = Vec::new();
    let mut repeated = HashMap::new();
    for raw in text.lines() {
        let mut line = raw.trim();
        while line.starts_with('[') {
            let Some((section, rest)) = line.split_once(']') else {
                break;
            };
            let marker = section[1..].to_lowercase();
            if !marker.starts_with(|c: char| c.is_ascii_digit()) {
                chorus = ["chorus", "hook", "refrain", "omkvæd", "لازمة", "coro"]
                    .iter()
                    .any(|s| marker.starts_with(s));
            }
            line = rest.trim();
        }
        if line.starts_with('(') || line.ends_with(':') {
            continue;
        }
        for phrase in line.split([',', '!', '?', ';', '—', '。', '،']) {
            let phrase = clean(phrase);
            if usable(&phrase, 6)
                && !phrase.split_whitespace().all(|w| {
                    matches!(
                        w.to_lowercase().as_str(),
                        "oh" | "oooh" | "ah" | "la" | "na" | "hey" | "yeah" | "ooh" | "mm"
                    )
                })
            {
                *repeated.entry(key(&phrase)).or_insert(0u32) += 1;
                phrases.push((chorus, phrase));
            }
        }
    }
    phrases.sort_by_cached_key(|(hook, t)| {
        std::cmp::Reverse((
            u8::from(*hook) * 3 + u8::from(repeated[&key(t)] > 1) * 2,
            (2..=5).contains(&t.split_whitespace().count()),
        ))
    });
    phrases
        .into_iter()
        .map(|(_, text)| title_case(&text))
        .collect()
}

fn tokens(text: &str) -> String {
    format!(
        " {} ",
        text.to_lowercase()
            .split(|c: char| !c.is_alphanumeric())
            .filter(|p| !p.is_empty())
            .collect::<Vec<_>>()
            .join(" ")
    )
}

fn has(text: &str, words: &str) -> bool {
    words.split('|').any(|w| text.contains(&format!(" {w} ")))
}

// Names and aliases of sounds, not prewritten song titles. A specific phrase
// such as "muted trumpet" takes priority over its shorter match.
const SOUNDS: &[(&str, &str)] = &[
    ("rhodes|electric piano", "Rhodes"),
    ("hammond|organ", "Organ"),
    ("honky tonk|piano|keys", "Piano"),
    ("trumpet|flugelhorn", "Trumpet"),
    ("saxophone|sax|tenor|alto sax", "Sax"),
    ("horn|horns|brass", "Brass"),
    ("harmonica", "Harmonica"),
    ("guitar|guitars", "Guitar"),
    ("mandolin", "Mandolin"),
    ("banjo", "Banjo"),
    ("cello", "Cello"),
    ("violin|fiddle", "Violin"),
    ("strings|orchestra", "Strings"),
    ("flute", "Flute"),
    ("harp", "Harp"),
    ("congas|conga", "Congas"),
    ("bongos|bongo", "Bongos"),
    ("percussion|percussive", "Percussion"),
    ("timbales", "Timbales"),
    ("claps|handclaps", "Handclaps"),
    ("kick|kicks", "Kick"),
    ("hi hats|hats|hi hat", "Hi-Hats"),
    ("snare", "Snare"),
    ("drums|drum|drumkit", "Drums"),
    ("bassline|basslines|bass|sub bass|808", "Bass"),
    ("synths|synth|synthesizer", "Synths"),
    ("arpeggio|arpeggios|arps", "Arpeggios"),
    ("pads|pad", "Pads"),
    ("vinyl", "Vinyl"),
    ("chimes|bells", "Bells"),
    ("choir", "Choir"),
    ("chant|chants|chanting", "Chants"),
    ("vocal chops", "Chopped Voices"),
    ("vocal|vocals|voice", "Voice"),
    ("claves|clave", "Clave"),
];
fn sounds(text: &str) -> Vec<String> {
    let mut found = Vec::new();
    for &(patterns, default) in SOUNDS {
        if let Some(i) = patterns
            .split('|')
            .filter_map(|x| text.find(&format!(" {x} ")))
            .min()
        {
            let before = text[..i].split_whitespace().next_back().unwrap_or("");
            if matches!(
                before,
                "no" | "without" | "avoid" | "exclude" | "never" | "not"
            ) || default == "Piano" && matches!(before, "electric" | "rhodes")
                || default == "Voice" && has(text, "vocal chops")
            {
                continue;
            }
            let label = match default {
                "Organ" if has(text, "hammond") => "Hammond",
                "Rhodes" if !has(text, "rhodes") => "Electric Keys",
                "Piano" if has(text, "honky tonk") => "Honky-Tonk",
                "Sax" if has(text, "tenor") => "Tenor",
                "Bass" if has(text, "808") => "808",
                "Trumpet" if before == "muted" => "Muted Trumpet",
                "Bass" if before == "double" => "Double Bass",
                _ => default,
            };
            found.push((i, label.to_owned()));
        }
    }
    found.sort_by_key(|e| e.0);
    found.into_iter().map(|(_, s)| s).collect()
}

// Strip directions at phrase boundaries without losing "the" in the
// middle of a hook. The fallback is intentionally conservative for other
// languages and uses their original words.
fn filler(w: &str) -> bool {
    const WORDS:&str = "a an the song songs instrumental track tracks music please my our me us new original
        make create generate give build compose write produce want need continuous seamless brief high
        quality very starts start then gradually soft use add play played dj mix set intro middle ending
        outro only some no like with and or in at to for on into beside from by about of through over under";
    WORDS.split_ascii_whitespace().any(|item| w == item)
}

fn instruction(w: &str) -> bool {
    static WORDS: std::sync::LazyLock<std::collections::HashSet<&str>> = std::sync::LazyLock::new(
        || {
            "bpm tempo minutes minute hour hours seconds min major minor chord chords interlocking repeating
        intro ending outro mastering fidelity high-quality energy intensity singer melody section sections
        lyrics phrases theme mixing breakdown mix one vibes version style feel sound sounds vibe hooks hook
        chorus verse production arrangement dj transitions groove melodic rhythm beat beats introductory
        background instrument instruments energetic vocal vocals warm gentle slow fast punchy great quiet
        live loud tight soft rhythmic steady slower ambient ambiently strong low medium smooth triumphant
        with featuring and include including feels about called titled named beside like as but that while
        to by for or towards should be transition overlaid start end make build bring into imagine playing
        give way lead driven trading comes is are it this taking each enters using keep leave can would
        avoid without no do from between adds note notes bars bar riser risers sidechain arpeggiator
        reverb pumping tail tails drumbeat sung layering key sampled then gradually loop loops
        starts ends stops rises intensifies fades bit per measure vocals mixdown release eq
        crescendo climax hook syncopated layer layers groove synths mixed captivating listener"
        .split_ascii_whitespace().collect()
        },
    );
    WORDS.contains(w)
}

// Break on musical directions and technical parameters, preserving complete
// images such as "rain on the window" in any part of the prompt.
fn images(text: &str) -> Vec<String> {
    let mut out = vec![];
    let mut phrase = Vec::new();
    let flush = |words: &mut Vec<&str>, out: &mut Vec<String>| {
        while words.last().is_some_and(|w| filler(&w.to_lowercase())) {
            words.pop();
        }
        let raw = words.join(" ");
        words.clear();
        if !usable(&raw, 6) {
            return;
        }
        let t = tokens(&raw);
        let generic = has(
            &t,
            "follow|starts|rises|four on the floor|mastered|club ready|english|minor|major|electronic|dreamy|melodic|no silence|short|steady|vibrant|intimate|slowly|very|pulsing|bright|high tempo|gradual|powerful|softly|finish|key|plays|open into|stripping|shifting|sweeping|chopped|eight|every|rides|measures|featuring|reverb|masteringcals",
        );
        if generic
            || !sounds(&t).is_empty()
            || crate::assist::GENRES
                .iter()
                .any(|g| has(&t, tokens(g).trim()))
        {
            return;
        }
        out.push(title_case(&raw));
    };
    for clause in text.split([
        ',', '!', ';', '.', '?', '\n', '|', ':', '—', '[', ']', '(', ')', '。', '،', '，',
    ]) {
        for word in clause.split_whitespace() {
            let word = word.trim_matches(|c: char| !c.is_alphanumeric());
            let w = &*word.to_lowercase();
            if word.is_empty() || word.chars().any(char::is_numeric) || instruction(w) {
                flush(&mut phrase, &mut out);
            } else if !phrase.is_empty() || !filler(w) {
                phrase.push(word)
            }
        }
        flush(&mut phrase, &mut out);
    }
    out.sort_by_key(|s| {
        std::cmp::Reverse((s.split_whitespace().count() > 1, s.chars().count().min(24)))
    });
    out
}

// A subject supplied by the musician outranks the technical instructions.
pub(super) fn subject(text: &str) -> Option<&str> {
    let lower = text.to_ascii_lowercase();
    [
        "lyrics are about ",
        "song about ",
        "track about ",
        "story of ",
        "theme is ",
        "about ",
    ]
    .iter()
    .find_map(|term| {
        let start = lower.rfind(term)?;
        if start > 0 && lower[..start].ends_with(char::is_alphanumeric) {
            return None;
        }
        let what = text[start + term.len()..]
            .split(['.', ';', '\n', '!', '?', '['])
            .next()?
            .trim();
        (!what.is_empty() && !what.starts_with(char::is_numeric)).then_some(what)
    })
}

// Very literal small models will name an instrumental "122 BPM" or
// "Vocal Chop" when given a production checklist. Keep the relevant style
// and imagery, and let the writer imagine the listener's experience.
pub(super) fn setting(text: &str) -> Option<String> {
    let normalized = tokens(text);
    let style = style(&normalized);
    let dance = has(
        &normalized,
        "house|techno|dance|club|disco|trance|edm|garage|dnb|reggaeton",
    );
    if !dance || style.is_empty() || !text.is_ascii() {
        return None;
    }
    let mut places = quoted(text);
    places.extend(
        images(text)
            .into_iter()
            .filter(|s| meaningful(s) && s.split_whitespace().count() > 1),
    );
    if !places.is_empty() {
        return Some(format!("A {style} night. {}", places.join(". ")));
    }
    if !has(
        &normalized,
        "bpm|groove|beats|tempo|kick|mix|bassline|percussion|synths",
    ) {
        return None;
    }
    let feel = [
        "latin",
        "electro",
        "deep",
        "hypnotic",
        "tribal",
        "soulful",
        "melodic",
        "euphoric",
        "disco",
        "progressive",
        "dark",
        "funky",
        "summer",
    ]
    .into_iter()
    .filter(|s| has(&normalized, s) && !style.to_lowercase().contains(s))
    .take(3)
    .collect::<Vec<_>>()
    .join(", ");
    let mood = if feel.is_empty() {
        String::new()
    } else {
        format!(" The mood is {feel}.")
    };
    Some(format!(
        "A night on a packed {style} dance floor.{mood} What the dancers see and say, from arrival to the walk home."
    ))
}

pub(super) fn prompt_style(text: &str) -> String {
    style(&tokens(text))
}

fn style(text: &str) -> String {
    let candidates = [
        ("blues house|bluesy house", "Blues House"),
        ("latin deep house|latin house|electro latin", "Latin House"),
        ("acid house", "Acid House"),
        ("jazzy|jazz", "Jazz"),
        ("electro house", "Electro House"),
        ("nu disco", "Nu Disco"),
        ("hip hop", "Hip Hop"),
        ("lo fi|lofi", "Lo-Fi"),
        ("drum and bass|drum bass|dnb", "Drum & Bass"),
    ];
    if let Some((_, name)) = candidates.iter().find(|(k, _)| has(text, k)) {
        return (*name).into();
    }
    crate::assist::GENRES
        .iter()
        .find(|g| has(text, tokens(g).trim()))
        .copied()
        .unwrap_or_default()
        .to_owned()
}

fn meaningful(s: &str) -> bool {
    let t = tokens(s);
    has(
        &t,
        "midnight|sunrise|sunset|dawn|dusk|twilight|summer|winter|spring|autumn|ocean|sea|desert|beach|sun|moon|night|stars|rain|rainy|storm|snow|wind|river|riverboat|tide|water|waves|mountains|hills|forest|flowers|garden|window|street|streets|neon|light|lights|shadows|city|sky|clouds|road|highway|station|train|dancefloor|home|hearts|heart|love|lost|memories|fire|dreams|dream|goodbye|eyes|morning|evening|horizon|harbor|coast|pier|docks|port|shore|room|club|skyline|glass|summer|floor|festival|field|island|station|train|mist|frost|ocean|lights|dance|sunday|saturday|friday|monday",
    )
}

fn colors(text: &str) -> Vec<&'static str> {
    [
        ("blue|blues|bluesy", "Blue"),
        ("midnight|nighttime|nocturnal", "Midnight"),
        ("neon|synthwave", "Neon"),
        ("gold|golden", "Golden"),
        ("purple", "Purple"),
        ("silver", "Silver"),
        ("sunset", "Sunset"),
        ("sunrise", "Sunrise"),
        ("red", "Red"),
        ("violet", "Violet"),
        ("dark|deep", "Deep"),
        ("latin", "Latin"),
        ("disco", "Disco"),
        ("velvet", "Velvet"),
        ("electric|electro", "Electric"),
        ("dreamy|dream", "Dream"),
        ("dusty", "Dusty"),
        ("tribal", "Tribal"),
        ("swung|swing", "Swing"),
        ("analog", "Analog"),
        ("soul|soulful", "Soul"),
    ]
    .into_iter()
    .filter_map(|(s, c)| has(text, s).then_some(c))
    .collect()
}

// When a brief supplies a genre but no scene, use its musical vocabulary.
// Each concept needs a cue from this specific prompt.
fn cues(context: &str) -> Vec<&'static str> {
    [
        ("latin|salsa|reggaeton|bossa nova", "Clave"),
        ("electro|electronic|electric", "Voltage"),
        ("disco|nu disco", "Mirrorball"),
        ("groove|funk|soul|swing", "Pocket"),
        ("progressive|build|rising", "Ascent"),
        ("blues|bluesy|jam", "Blue Note"),
        ("jazz|jazzy|jam", "Back Room"),
        ("tribal|chants|chanting", "Circle"),
        ("deep house|underground", "Underground"),
        ("house|dance|dancefloor|club|disco|edm", "Dancefloor"),
        (
            "four on the floor|techno|tech house|house|kick|bassline",
            "Downbeat",
        ),
        ("deep house|garage|bassline|house", "Bassline"),
        ("high energy|tempo|driving|house|pulse", "Pulse"),
        ("trance|hypnotic|synthwave|techno", "Strobe"),
        ("techno|analog|synths|synth", "Circuit"),
        ("piano|keys|keyboard", "Ivory"),
        ("lo fi|lofi|vinyl|boom bap", "Needle"),
        ("ambient|quiet|dreamy", "Stillness"),
        ("country|road|acoustic", "Open Road"),
        ("meditative|airy|atmospheric", "Breath"),
    ]
    .into_iter()
    .filter_map(|(cue, word)| has(context, cue).then_some(word))
    .collect()
}

fn feature(name: &str, s: &Source, context: &str) -> String {
    let movement = tokens(&s.arrangement);
    if s.section == "ending" {
        if has(&movement, "opening|return") {
            return format!("Back to the {name}");
        }
        if has(&movement, "echoes|echo") {
            return format!("Echoes of {name}");
        }
        return format!("Last Call for {name}");
    }
    if s.section == "intro" && has(&movement, "single|motif") {
        return format!("Just the {name}");
    }
    if has(&movement, "alternating|two note") {
        return format!("{name} for Two");
    }
    if has(&movement, "echo|echoes") {
        return format!("Echoes of {name}");
    }
    if has(&movement, "call|answer") {
        return format!("Answering the {name}");
    }
    if has(&movement, "crescendo|rising|tension") {
        return format!("{name} Rising");
    }
    if has(&movement, "repeating groove|rhythmic|syncopated") {
        return format!("Offbeat {name}");
    }
    match name {
        "Kick" | "Drums" | "Bass" | "Percussion" | "Bassline" => format!("{name} on the One"),
        "Hi-Hats" | "Handclaps" | "Chants" | "Congas" | "Bongos" => {
            format!("In Time with the {name}")
        }
        "Trumpet" | "Muted Trumpet" | "Tenor" | "Sax" | "Brass" => format!("{name} After Hours"),
        "Guitar" | "Banjo" | "Mandolin" => format!("Strings of the {name}"),
        "Vinyl" => "Under the Needle".into(),
        _ if has(context, "jazz|blues|bluesy|soul") => format!("{name} After Hours"),
        _ if has(context, "house|disco|dance|club") => format!("{name} in Motion"),
        _ if has(context, "ambient|quiet|soft|gentle|mellow") => format!("{name} at Rest"),
        _ => format!("{name} Alone"),
    }
}
pub(super) fn choices(s: &Source) -> Vec<String> {
    let context = tokens(&format!("{} {} {}", s.note, s.prompt, s.genre));
    let mut list = quoted(&s.prompt);
    list.extend(hooks(&s.lyrics));
    let note = images(&s.note);
    let images = images(subject(&s.prompt).unwrap_or(&s.prompt));
    let color = colors(&context);
    let style = style(&context);
    let set = s.section == "set";
    let instruments = sounds(&context);
    let cues = cues(&context);
    let mut add = |name: String| {
        if usable(&name, 7) && !list.contains(&name) {
            list.push(name)
        }
    };
    let local = sounds(&tokens(&s.note));
    if matches!(s.section.as_str(), "intro" | "ending") {
        for name in &local {
            add(feature(name, s, &context));
        }
    }
    for phrase in note.iter().chain(&images).filter(|p| {
        meaningful(p) && !matches!(key(p).as_str(), "club" | "dance" | "floor" | "room")
    }) {
        add(phrase.clone());
    }
    if set && !style.is_empty() {
        add(format!("{style} Sessions"))
    }
    if s.section.is_empty()
        && (instruments.is_empty() || has(&context, "about|inspired by|journey|scene"))
    {
        for phrase in &images {
            if phrase.split_whitespace().count() > 1 || !phrase.is_ascii() {
                add(phrase.clone())
            }
        }
    }
    let lead = if local.is_empty() {
        &instruments
    } else {
        &local
    };
    // Each track gets a different lead before a sound is reused. Section
    // notes take precedence over the set-wide instrument list.
    if !s.section.is_empty() && !set {
        for name in lead {
            add(feature(name, s, &context));
        }
    }
    // A sound like "muted trumpet" already has a modifier. Adding
    // another (e.g. "blue muted trumpet") reads like a production tag.
    for name in &instruments {
        if !name.contains(' ')
            && let Some(c) = color.iter().find(|c| !name.contains(**c))
        {
            add(format!("{c} {name}"));
        } else {
            add(feature(name, s, &context));
        }
    }
    for name in &cues {
        let phrase = match *name {
            "Pocket" | "Circle" => format!("In the {name}"),
            "Downbeat" | "Dancefloor" => format!("On the {name}"),
            "Mirrorball" | "Needle" => format!("Under the {name}"),
            "Pulse" => format!("Feel the {name}"),
            "Voltage" => format!("High {name}"),
            "Bassline" | "Clave" | "Circuit" | "Strobe" => format!("{name} in Motion"),
            _ => (*name).to_owned(),
        };
        add(phrase);
        if let Some(c) = color.iter().find(|c| !name.contains(**c)) {
            add(format!("{c} {name}"));
        }
    }
    if instruments.len() >= 2 {
        for pair in instruments.windows(2) {
            add(format!("{} & {}", pair[0], pair[1]));
        }
    }
    for name in &instruments {
        add(feature(name, s, &context));
    }
    for c in color.iter().skip(1) {
        for name in instruments
            .iter()
            .map(String::as_str)
            .chain(cues.iter().copied())
        {
            if !name.contains(' ') && !name.contains(c) {
                add(format!("{c} {name}"))
            }
        }
    }
    for cue in &cues {
        add((*cue).to_string())
    }
    if !style.is_empty() && (s.section.is_empty() || set || cues.is_empty()) {
        add(style);
    }
    if list.is_empty() {
        for phrase in note.into_iter().chain(images) {
            if usable(&phrase, 6) {
                list.push(phrase)
            }
        }
    }
    if list.is_empty() {
        let g = clean(&s.genre);
        if usable(&g, 5) {
            list.push(title_case(&g))
        }
    }
    list
}
