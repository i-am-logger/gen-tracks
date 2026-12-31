//! A process for one live playback session. Qt drives the clock by pulling
//! stereo PCM from the output pipe. Commands arrive on stdin, and small
//! timestamped progress events on stderr. No library writes, model or network.
mod audio;
mod plan;
mod probe;
mod voices;

use anyhow::{Result, ensure};
use audio::{BLOCK, Blend, Deck};
use plan::{Info, Join};
use probe::Profile;
use serde::Deserialize;
use serde_json::json;
use std::{
    collections::{HashMap, HashSet},
    io::{self, BufRead, IsTerminal, Read, Write},
    path::PathBuf,
    process::{Command, Stdio},
    sync::{
        Arc, Mutex,
        atomic::{AtomicU64, Ordering},
        mpsc::{self, Receiver, SyncSender, TryRecvError, TrySendError},
    },
    thread,
    time::Duration,
};

const RATE: u32 = 48_000;
fn frames(t: f64) -> u64 {
    (t * f64::from(RATE)).round() as u64
}

fn ffmpeg() -> Command {
    let mut cmd = Command::new("ffmpeg");
    cmd.args([
        "-nostdin",
        "-hide_banner",
        "-nostats",
        "-filter_threads",
        "1",
        "-filter_complex_threads",
        "1",
    ])
    .stdin(Stdio::null());
    #[cfg(target_os = "linux")]
    {
        use std::os::unix::process::CommandExt;
        // A paused/closed player can discard its worker even during a probe.
        // Do not leave a decoder blocked on an orphaned audio pipe.
        let parent = std::process::id() as libc::pid_t;
        unsafe {
            cmd.pre_exec(move || {
                if libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGKILL) < 0 {
                    return Err(io::Error::last_os_error());
                }
                if libc::getppid() != parent {
                    return Err(io::Error::from_raw_os_error(libc::ESRCH));
                }
                Ok(())
            });
        }
    }
    cmd
}

#[derive(Debug, Clone, Default, Deserialize, PartialEq)]
#[serde(default)]
struct Song {
    id: i64,
    path: PathBuf,
    duration: f64,
    key: String,
    bpm: u16,
    vocal: PathBuf,
    bass: PathBuf,
    vocal_gain: f64,
    bass_gain: f64,
    voices: Vec<voices::Clip>,
}

impl Song {
    fn available(&self) -> bool {
        self.id > 0
            && (0.1..=86400.).contains(&self.duration)
            && self.path.is_absolute()
            && self.path.is_file()
    }
}

#[derive(Debug, Clone, Default, Deserialize, PartialEq)]
struct Settings {
    fade: f64,
    sync: f64,
    beats: f64,
    bass: f64,
    vocal: f64,
    energy: f64,
    smart: bool,
    stems: bool,
    trim: bool,
    level: bool,
    repeat: u8,
}
impl Settings {
    fn valid(&self) -> bool {
        (2.0..=32.).contains(&self.fade)
            && (0.0..=8.).contains(&self.sync)
            && (0.0..=8.).contains(&self.beats)
            && (0.1..=1.).contains(&self.bass)
            && (0.28..=0.72).contains(&self.vocal)
            && (0.0..=1.).contains(&self.energy)
            && self.repeat <= 2
    }
}

#[derive(Debug, Clone, Deserialize, PartialEq)]
struct Queue {
    tracks: Vec<Song>,
    settings: Settings,
}

#[derive(Deserialize)]
struct Start {
    #[serde(default)]
    radio: bool,
    #[serde(default)]
    straight: bool,
    track: Song,
    offset: f64,
    #[serde(default)]
    history: Vec<i64>,
    #[serde(default)]
    speed: f64,
    queue: Queue,
}
#[derive(Deserialize)]
struct Control {
    queue: Option<Queue>,
    reserve: Option<i64>,
    #[serde(default)]
    mix: bool,
}

type Cache = HashMap<i64, (Song, Profile)>;
fn scan(cache: &mut Cache, song: &Song) -> Result<Profile> {
    if let Some((old, profile)) = cache.get(&song.id)
        && old == song
        && song.available()
    {
        return Ok(profile.clone());
    }
    let profile = probe::measure(song)?;
    cache.insert(song.id, (song.clone(), profile.clone()));
    Ok(profile)
}

fn cue(song: Song, profile: Profile, s: &Settings, offset: f64, speed: f64) -> Info {
    // Placement times refer to the original song. Preserve its clock and
    // learned boundaries wherever the presenter has authored speech.
    if !song.voices.is_empty() {
        return Info {
            from: offset.clamp(0., song.duration),
            end: song.duration,
            speed: 1.,
            song,
            profile,
        };
    }
    let from = if offset <= 0. && s.trim {
        profile.head
    } else {
        offset.max(0.)
    }
    .min((song.duration - 0.04).max(0.));
    let end = if s.trim && song.duration - profile.tail > from + 0.1 {
        song.duration - profile.tail
    } else {
        song.duration
    };
    Info {
        song,
        profile,
        from,
        end,
        speed,
    }
}

struct Task {
    revision: u64,
    current: Info,
    queue: Arc<Queue>,
    history: Vec<i64>,
}
struct Ready {
    revision: u64,
    deck: Option<Deck>,
    reset: bool,
    skipped: Vec<i64>,
}

// Select and prime the second deck outside the audio loop. A queue edit
// invalidates outstanding work, even if an earlier decoder is still starting.
fn prepare(task: Task, cache: &mut Cache, active: &AtomicU64) -> Option<Ready> {
    let Task {
        revision,
        current,
        queue,
        history,
    } = task;
    let stale = || active.load(Ordering::Relaxed) != revision;
    if stale() {
        return None;
    }
    let settings = &queue.settings;
    let sort = |choices: &mut [&Song], cache: &Cache| {
        // Scores are positive finite floats. Compute the harmonic and
        // tempo costs just once per track, even for a very large queue.
        choices.sort_by_cached_key(|song| {
            plan::score(&current, song, cache.get(&song.id).map(|s| &s.1), settings).to_bits()
        });
    };
    let mut ready = Ready {
        revision,
        deck: None,
        reset: false,
        skipped: vec![],
    };
    for (mut choices, reset) in plan::candidates(&queue, &history, current.song.id) {
        let smart = settings.smart && choices.len() > 1;
        if smart {
            sort(&mut choices, cache);
        }
        // Look ahead just a few tracks, including untagged imports. A large
        // playlist must never require a batch scan before the first transition.
        let window = if !smart || current.duration() < 9. {
            1
        } else if current.duration() < 24. {
            2
        } else {
            5
        };
        for group in choices.chunks_mut(window) {
            if smart {
                for song in group.iter() {
                    if stale() {
                        return None;
                    }
                    let _ = scan(cache, song);
                }
                sort(group, cache);
            }
            for song in group.iter() {
                if stale() {
                    return None;
                }
                let Some(profile) = scan(cache, song)
                    .ok()
                    .filter(|p| !settings.trim || !p.silent)
                else {
                    ready.skipped.push(song.id);
                    continue;
                };
                let (speed, _) = plan::sync_speed(&current, &profile, settings.sync);
                if stale() {
                    return None;
                }
                let info = cue((*song).clone(), profile, settings, 0., speed);
                if let Ok(deck) = Deck::open(info, settings) {
                    ready.deck = Some(deck);
                    ready.reset = reset;
                    return Some(ready);
                }
                ready.skipped.push(song.id);
            }
        }
    }
    Some(ready)
}

struct Planner {
    tx: SyncSender<()>,
    pending: Arc<Mutex<Option<Task>>>,
    rx: Receiver<Ready>,
    active: Arc<AtomicU64>,
}
impl Planner {
    fn new(mut cache: Cache) -> Self {
        // Keep only the last edit while the decoder prepares a track.
        let (tx, jobs) = mpsc::sync_channel(1);
        let pending = Arc::new(Mutex::new(None));
        let slot = pending.clone();
        let (done, rx) = mpsc::sync_channel(1);
        let active = Arc::new(AtomicU64::new(0));
        let latest = active.clone();
        thread::spawn(move || {
            while jobs.recv().is_ok() {
                let Some(task) = slot.lock().unwrap().take() else {
                    continue;
                };
                if let Some(result) = prepare(task, &mut cache, &latest)
                    && done.send(result).is_err()
                {
                    break;
                }
            }
        });
        Self {
            tx,
            rx,
            active,
            pending,
        }
    }
    fn schedule(&self, current: &Info, queue: &Arc<Queue>, history: &[i64]) -> Result<()> {
        let revision = self.active.fetch_add(1, Ordering::Relaxed) + 1;
        *self.pending.lock().unwrap() = Some(Task {
            revision,
            current: current.clone(),
            queue: queue.clone(),
            history: history.to_vec(),
        });
        match self.tx.try_send(()) {
            Ok(()) | Err(TrySendError::Full(_)) => Ok(()),
            Err(TrySendError::Disconnected(_)) => anyhow::bail!("Planner ended"),
        }
    }
    fn receive(&self, wait: bool) -> Option<Ready> {
        loop {
            let ready = if wait {
                // A seek to the last instant leaves no pre-roll. Give a
                // busy disk a chance to deliver the next deck before EOF.
                self.rx.recv_timeout(Duration::from_secs(6)).ok()?
            } else {
                self.rx.try_recv().ok()?
            };
            if self.active.load(Ordering::Relaxed) == ready.revision {
                return Some(ready);
            }
        }
    }
}

struct Show {
    radio: bool,
    reserved: bool,
    timeline: voices::Timeline,
    voice: i64,
    in_break: bool,
    queue: Arc<Queue>,
    history: Vec<i64>,
    current: Deck,
    next: Option<Deck>,
    join: Option<Join>,
    reset: bool,
    waiting: bool,
    force: bool,
    skipped: HashSet<i64>,
    elapsed: u64,
    blend: Blend,
    fading: Option<Settings>,
    planner: Planner,
}

impl Show {
    fn new(start: Start) -> Result<Self> {
        let Start {
            radio,
            straight,
            track,
            queue,
            offset,
            mut history,
            speed,
        } = start;
        ensure!(queue.settings.valid() && track.id > 0, "Invalid start");
        let mut cache = Cache::new();
        let speed = if (0.92..=1.08).contains(&speed) {
            speed
        } else {
            1.
        };
        let mut skipped = HashSet::new();
        let mut open = |song: &Song, from, rate| {
            if let Ok(profile) = if straight {
                Ok(Profile::default())
            } else {
                scan(&mut cache, song)
            } && (!queue.settings.trim || !profile.silent)
                && let Ok(deck) = Deck::open(
                    cue(song.clone(), profile, &queue.settings, from, rate),
                    &queue.settings,
                )
            {
                return Some(deck);
            }
            skipped.insert(song.id);
            None
        };
        let current = if let Some(first) = open(&track, offset, speed) {
            first
        } else {
            // A moved file at the top of a playlist must not silence the
            // entire show. Only candidates within this queue are eligible.
            let (deck, reset) = plan::candidates(&queue, &history, track.id)
                .into_iter()
                .find_map(|(songs, reset)| {
                    songs
                        .into_iter()
                        .filter(|s| s.id != track.id)
                        .find_map(|s| open(s, 0., 1.))
                        .map(|deck| (deck, reset))
                })
                .ok_or_else(|| anyhow::anyhow!("No playable tracks"))?;
            if reset {
                history.clear();
            }
            deck
        };
        if !history.contains(&current.info.song.id) {
            history.push(current.info.song.id);
        }
        let planner = Planner::new(cache);
        let timeline = voices::Timeline::for_song(&current.info, &mut skipped);
        Ok(Self {
            radio,
            reserved: false,
            timeline,
            voice: 0,
            in_break: false,
            queue: Arc::new(queue),
            history,
            current,
            planner,
            next: None,
            join: None,
            reset: false,
            waiting: false,
            force: false,
            skipped,
            elapsed: 0,
            blend: Blend::default(),
            fading: None,
        })
    }
    fn schedule(&mut self, pass: bool) -> Result<()> {
        self.next = None;
        self.join = None;
        self.blend = Blend::default();
        self.waiting = true;
        self.planner
            .schedule(&self.current.info, &self.queue, &self.history)?;
        self.announce(pass);
        Ok(())
    }

    fn announce(&self, pass: bool) {
        let now = &self.current;
        let next = self.next.as_ref();
        let seconds = |n: u64| n as f64 / f64::from(RATE);
        let source = |n: u64| now.info.from + seconds(n) * now.info.speed;
        let s = json!({
            "at":self.elapsed,"id":now.info.song.id,"offset":now.source_time(),
            "speed":if self.in_break{0.}else{now.info.speed},"bpm":now.info.bpm(),"key":now.info.key(),
            "voice":self.voice,"break":self.in_break,
            "layers":now.layers,"db":20.*now.gain.log10(),"pass":pass,"waiting":self.waiting,
            "skipped":self.skipped.len(),"fading":self.fading.is_some(),
            "stems":self.fading.as_ref().unwrap_or(&self.queue.settings).stems,
            "next":next.map(|d|d.info.song.id),"nextLayers":next.map(|d|d.layers),
            "nextBpm":next.map(|d|d.info.profile.intro.map_or(d.info.profile.bpm,|g|g.bpm)),
            "nextKey":next.map(|d|d.info.key()),"nextSpeed":next.map(|d|d.info.speed),
            "sync":self.join.as_ref().is_some_and(|j|j.synced),
            "start":self.join.as_ref().map(|j|source(j.at)),
            "span":self.join.as_ref().map(|j|seconds(j.length)),
        });
        eprintln!("{s}");
    }

    fn plan_join(&mut self) {
        if let Some(next) = &self.next {
            let plan = plan::transition(
                &self.current.info,
                &next.info,
                self.current.played,
                &self.queue.settings,
                self.force,
            );
            self.join = Some(
                if self.radio
                    && (self.reserved || voices::overlaps(&self.current.info, &next.info, &plan))
                {
                    Join {
                        at: self.current.info.len(),
                        length: 0,
                        synced: false,
                    }
                } else {
                    plan
                },
            );
        }
        self.announce(false);
    }

    fn on_control(&mut self, control: Control) -> Result<()> {
        // A one-off pad queued by the host needs a clean handoff to the
        // next deck. Do not rewind a crossfade that has already started.
        if let Some(id) = control.reserve
            && self.fading.is_none()
            && (id == 0 || id == self.current.info.song.id)
        {
            self.reserved = id != 0;
            if self.next.is_some() {
                self.plan_join();
            }
        }
        if let Some(queue) = control.queue
            && queue.settings.valid()
            && queue != *self.queue
        {
            self.queue = Arc::new(queue);
            if self.fading.is_none() {
                self.schedule(false)?;
            }
        }
        if control.mix && self.fading.is_none() {
            self.force = true;
            if self.next.is_some() {
                self.plan_join();
            }
        }
        Ok(())
    }
    fn advance(&mut self) -> Result<bool> {
        let Some(deck) = self.next.take() else {
            return Ok(false);
        };
        self.current = deck;
        self.reserved = false;
        self.timeline = voices::Timeline::for_song(&self.current.info, &mut self.skipped);
        self.voice = 0;
        self.force = false;
        self.fading = None;
        if self.reset {
            self.history.clear();
        }
        self.history.push(self.current.info.song.id);
        self.schedule(self.reset)?;
        Ok(true)
    }
    fn breaks(&mut self, opening: bool, sink: &mut impl Write) -> Result<()> {
        if !self.radio {
            return Ok(());
        }
        let cues = if opening {
            &mut self.timeline.before
        } else {
            &mut self.timeline.after
        };
        if cues.is_empty() {
            return Ok(());
        }
        self.in_break = true;
        for clip in std::mem::take(cues) {
            self.voice = clip.id;
            self.announce(false);
            if !voices::play_break(&clip, sink, &mut self.elapsed)? {
                self.skipped.insert(clip.id);
            }
        }
        self.voice = 0;
        self.in_break = false;
        self.announce(false);
        Ok(())
    }
    fn run(&mut self, controls: Receiver<Control>, mut sink: impl Write) -> Result<()> {
        self.schedule(false)?;
        self.breaks(true, &mut sink)?;
        let mut out = [0u8; BLOCK * 8];
        loop {
            loop {
                match controls.try_recv() {
                    Ok(c) => self.on_control(c)?,
                    Err(TryRecvError::Empty) => break,
                    Err(TryRecvError::Disconnected) => return Ok(()),
                }
            }
            if self.waiting
                && let Some(ready) = self.planner.receive(self.current.remaining() == 0)
            {
                self.waiting = false;
                self.skipped.extend(ready.skipped);
                self.reset = ready.reset;
                self.next = ready.deck;
                self.plan_join();
            }
            let position = self.current.played;
            let mut n = self.current.remaining().min(BLOCK as u64);
            if let Some(join) = &self.join {
                if position >= join.at + join.length || n == 0 {
                    self.breaks(false, &mut sink)?;
                    if !self.advance()? {
                        break;
                    }
                    self.breaks(true, &mut sink)?;
                    continue;
                }
                if position >= join.at {
                    if self.fading.is_none() {
                        self.fading = Some(self.queue.settings.clone());
                        self.announce(false);
                    }
                    n = n.min(join.at + join.length - position);
                } else {
                    n = n.min(join.at - position);
                }
            }
            if n == 0 {
                self.breaks(false, &mut sink)?;
                break;
            }
            let n = n as usize;
            let mut a = [[0.; 6]; BLOCK];
            let mut b = [[0.; 6]; BLOCK];
            let n = self.current.pull(&mut a[..n])?;
            if n == 0 {
                continue;
            }
            if let (Some(join), Some(next), Some(settings)) =
                (&self.join, self.next.as_mut(), &self.fading)
            {
                let received = next.pull(&mut b[..n])?;
                for (index, bytes) in out[..n * 8].as_chunks_mut::<8>().0.iter_mut().enumerate() {
                    let time = (position + index as u64 - join.at) as f32
                        / join.length.saturating_sub(1).max(1) as f32;
                    let frame = if index >= received {
                        [a[index][0], a[index][1]]
                    } else {
                        self.blend.stereo(
                            &a[index],
                            &b[index],
                            time,
                            [self.current.layers, next.layers],
                            settings,
                        )
                    };
                    audio::encode(frame, bytes);
                }
            } else {
                for (frame, bytes) in a.iter().zip(out[..n * 8].as_chunks_mut::<8>().0) {
                    audio::encode([frame[0], frame[1]], bytes);
                }
            }
            if self.radio {
                let mut lane = [voices::EMPTY; BLOCK];
                let at = frames(self.current.info.from) + position;
                let voice = self.timeline.fill(at, &mut lane[..n], &mut self.skipped);
                if self.voice != voice {
                    self.voice = voice;
                    self.announce(false);
                }
                voices::write(&mut sink, &out[..n * 8], &lane)?;
            } else {
                sink.write_all(&out[..n * 8])?;
            }
            sink.flush()?;
            self.elapsed += n as u64;
        }
        Ok(())
    }
}

const MAX_LINE: u64 = 16 * 1024 * 1024;
fn line() -> Result<Vec<u8>> {
    let mut bytes = vec![];
    io::stdin()
        .lock()
        .take(MAX_LINE + 1)
        .read_until(b'\n', &mut bytes)?;
    ensure!(
        bytes.last() == Some(&b'\n') && bytes.len() as u64 <= MAX_LINE,
        "Invalid message"
    );
    Ok(bytes)
}
fn read_commands(channel: SyncSender<Control>) {
    while let Ok(input) = line() {
        if let Ok(c) = serde_json::from_slice(&input)
            && channel.send(c).is_err()
        {
            break;
        }
    }
}
fn run() -> Result<()> {
    ensure!(
        !io::stdin().is_terminal() && !io::stdout().is_terminal(),
        "A player pipe is required"
    );
    let start: Start = serde_json::from_slice(&line()?)?;
    let (tx, rx) = mpsc::sync_channel(8);
    thread::spawn(move || read_commands(tx));
    Show::new(start)?.run(rx, io::stdout().lock())
}
pub(crate) fn worker() -> i32 {
    #[cfg(target_os = "linux")]
    unsafe {
        libc::prctl(libc::PR_SET_PDEATHSIG, libc::SIGTERM);
    }
    if run().is_ok() { 0 } else { 1 }
}
