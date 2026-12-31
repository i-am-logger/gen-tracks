//! An episode has an editable plan, an ordered set of cues, and a playable master.
//! No writer can name a path, select a recording, or start playback.
pub mod cli;
mod managed;
pub(crate) use managed::write_titles;
mod mix;
#[cfg(test)]
mod tests;
pub(crate) mod voice;
mod writer;

use crate::{edit::Preview, engine::Report, library::Library};
use anyhow::{Context, Result, ensure};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(default, deny_unknown_fields)]
pub struct Host {
    pub name: String,
    pub engine: String,
    pub voice: String,
    pub speed: f32,
}
impl Default for Host {
    fn default() -> Self {
        Self {
            name: "Alex".into(),
            engine: "kokoro".into(),
            voice: "af_heart".into(),
            speed: 1.,
        }
    }
}

#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Kind {
    #[default]
    Talk,
    Station,
    Music,
    Recording,
}

#[derive(Debug, Deserialize, Serialize, Clone, Copy, Default, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub enum Placement {
    #[default]
    After,
    Intro,
    Outro,
}

#[derive(Debug, Default, Deserialize, Serialize, Clone)]
#[serde(default, deny_unknown_fields, rename_all = "camelCase")]
pub struct Segment {
    kind: Kind,
    // The UI, scripts and CLI all use 1-based speaker numbers.
    host: usize,
    text: String,
    track: i64,
    placement: Placement,
    offset_ms: u32,
    citations: Vec<usize>,
}

#[derive(Debug, Default, Deserialize, Serialize, Clone)]
#[serde(default, deny_unknown_fields)]
struct Source {
    title: String,
    url: String,
    published: String,
    summary: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(default, deny_unknown_fields, rename_all = "camelCase")]
pub struct Project {
    title: String,
    topic: String,
    content: String,
    direct: Option<bool>,
    music_list: Option<i64>,
    seed: Option<u32>,
    minutes: u16,
    writer: String,
    writer_context: u32,
    model: String,
    endpoint: String,
    lookup: String,
    search: String,
    links: String,
    sources: Vec<Source>,
    hosts: Vec<Host>,
    segments: Vec<Segment>,
    duck_db: u8,
    gap_ms: u16,
    cpu: bool,
}

impl Default for Project {
    fn default() -> Self {
        Self {
            title: String::new(),
            topic: String::new(),
            content: String::new(),
            direct: None,
            music_list: None,
            seed: None,
            minutes: 3,
            writer: "omarchy".into(),
            writer_context: 0,
            model: String::new(),
            endpoint: String::new(),
            lookup: "none".into(),
            search: String::new(),
            links: String::new(),
            sources: vec![],
            hosts: vec![Host::default()],
            segments: vec![],
            duck_db: 14,
            gap_ms: 300,
            cpu: false,
        }
    }
}

impl Project {
    pub fn check_limits(&self) -> Result<()> {
        ensure!(
            self.seed.is_none_or(|v| v <= 0x7fff_ffff),
            "Choose a voice seed between 0 and 2147483647."
        );
        ensure!(
            (1..=3).contains(&self.hosts.len()),
            "Choose one, two or three hosts."
        );
        ensure!(
            self.segments.len() <= 400
                && self.content.len() <= 100_000
                && self.topic.len() <= 8000
                && self.links.len() <= 12_000
                && self.search.len() <= 600
                && self.sources.len() <= 24
                && self.model.len() <= 180
                && self.writer.len() <= 48
                && self.lookup.len() <= 32
                && self.endpoint.len() <= 2048
                && self.title.chars().count() <= 160
                && !self.title.contains(['\0', '\n', '\r']),
            "This episode is too large. Shorten the script, title or source list."
        );
        ensure!(
            self.hosts.iter().all(|h| h.name.chars().count() <= 48
                && h.engine.len() < 32
                && h.voice.len() < 64
                && !h.name.contains(['\0', '\n', '\r', ':'])),
            "Use short host names without colons."
        );
        if !self.endpoint.trim().is_empty() {
            let addr = self.endpoint.trim().trim_end_matches('/');
            let addr = addr
                .strip_suffix("/v1")
                .unwrap_or(addr)
                .strip_prefix("http://")
                .and_then(|s| s.rsplit_once(':'));
            ensure!(
                addr.is_some_and(|(host, port)| matches!(
                    host,
                    "localhost" | "127.0.0.1" | "[::1]"
                ) && port.parse::<u16>().is_ok_and(|p| p >= 1024)),
                "Use a local HTTP writer address with a port from 1024 to 65535. Leave out passwords and tokens."
            );
        }
        ensure!(
            self.sources.iter().all(|s| s.title.len() <= 1500
                && s.url.len() <= 4096
                && s.summary.len() <= 12_000
                && s.published.len() <= 160
                && s.url.starts_with("https://")
                && !s.url.contains(['\r', '\n', '\\'])
                && !s.url[8..]
                    .split('/')
                    .next()
                    .unwrap_or_default()
                    .contains('@')),
            "Invalid source list."
        );
        ensure!(
            self.segments.iter().map(|s| s.text.len()).sum::<usize>() <= 120_000
                && self.segments.iter().all(|s| s.citations.len() <= 24
                    && s.text.len() <= 12_000
                    && !s.text.contains('\0')),
            "Shorten the dialogue or split it into smaller turns."
        );
        Ok(())
    }
    fn check_hosts(&self) -> Result<()> {
        self.check_limits()?;
        for (i, h) in self.hosts.iter().enumerate() {
            ensure!(
                !h.name.trim().is_empty()
                    && !self.hosts[..i]
                        .iter()
                        .any(|x| x.name.trim().eq_ignore_ascii_case(h.name.trim())),
                "Give each host a different name."
            );
        }
        Ok(())
    }
    fn validate(&self) -> Result<()> {
        self.check_hosts()?;
        ensure!(!self.title.trim().is_empty(), "Give the episode a title.");
        ensure!(
            (4..=32).contains(&self.duck_db) && self.gap_ms <= 3000,
            "Choose 4–32 dB of ducking and a pause of up to three seconds."
        );
        ensure!(
            !self.segments.is_empty(),
            "Add dialogue or a voice recording to the show."
        );
        let mut speech = false;
        for (i, s) in self.segments.iter().enumerate() {
            if s.placement != Placement::After {
                ensure!(
                    s.kind != Kind::Music && i > 0 && self.segments[i - 1].kind == Kind::Music,
                    "Place part {} immediately after a song to speak over it.",
                    i + 1
                );
                ensure!(s.offset_ms <= 3_600_000, "Use an offset of up to an hour.");
            }
            match s.kind {
                Kind::Talk | Kind::Station => {
                    ensure!(!s.text.trim().is_empty(), "Part {} has no words.", i + 1);
                    ensure!(
                        (1..=self.hosts.len()).contains(&s.host),
                        "Select a host for part {}.",
                        i + 1
                    );
                    ensure!(
                        s.citations
                            .iter()
                            .all(|&id| (1..=self.sources.len()).contains(&id)),
                        "Check sources for part {}.",
                        i + 1
                    );
                    voice::validate(&self.hosts[s.host - 1])?;
                }
                _ => ensure!(s.track > 0, "Choose a recording for part {}.", i + 1),
            }
            speech |= s.kind != Kind::Music;
        }
        ensure!(
            speech,
            "Add a voice, station ID or recorded introduction to the music."
        );
        Ok(())
    }
}

#[derive(Debug, Deserialize)]
#[serde(
    tag = "action",
    rename_all = "camelCase",
    rename_all_fields = "camelCase"
)]
pub enum Task {
    TextModel {
        operation: String,
        model: String,
    },
    Sources {
        project: Project,
        #[serde(default)]
        allow_network: bool,
    },
    Install {
        engine: String,
    },
    InstallWriter {
        model: String,
    },
    Script {
        project: Project,
    },
    Write {
        project: Project,
        #[serde(default)]
        allow_network: bool,
    },
    Render {
        project: Project,
    },
    Sample {
        host: Host,
        text: String,
        seed: Option<u32>,
        #[serde(default)]
        cpu: bool,
    },
    SaveVoice {
        preview_token: u64,
        title: String,
        playlist: Option<i64>,
    },
    NewsKey {
        service: String,
        operation: String,
        key: Option<crate::cloud::Key>,
    },
}

pub fn status(lib: &Library) -> Result<Value> {
    let cfg = lib.config()?;
    Ok(
        json!({"engines":voice::catalog(&cfg),"writers":writer::available(),
        "localWriters":managed::catalog(&cfg)}),
    )
}

pub fn history(lib: &Library) -> Result<Value> {
    let mut stmt=lib.db.prepare("SELECT e.master,e.playlist,json_extract(t.document,'$.meta.title') FROM episodes e JOIN tracks t ON t.id=e.master WHERE NOT json_extract(t.document,'$.meta.trashed') ORDER BY e.master DESC")?;
    let list=stmt.query_map([],|row|Ok(json!({"id":row.get::<_,i64>(0)?,"playlist":row.get::<_,Option<i64>>(1)?,"title":row.get::<_,String>(2)?})))?.collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(json!(list))
}
pub fn episode(lib: &Library, id: i64) -> Result<Value> {
    let (project, timeline, playlist): (String, String, Option<i64>) = lib
        .db
        .query_row(
            "SELECT project,timeline,playlist FROM episodes WHERE master=?",
            [id],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?)),
        )
        .context("This episode is no longer in the library.")?;
    Ok(
        json!({"master":id,"project":serde_json::from_str::<Project>(&project)?,
        "timeline":serde_json::from_str::<Value>(&timeline)?,"playlist":playlist}),
    )
}

pub fn execute(
    lib: &Library,
    task: &Task,
    token: u64,
    report: &mut Report<'_>,
    preview: &mut Option<Preview>,
) -> Result<Value> {
    match task {
        Task::TextModel { operation, model } => writer::text_models(lib, operation, model, report),
        Task::Sources {
            project,
            allow_network,
        } => writer::research(lib, project, *allow_network, report),
        Task::Install { engine } => {
            voice::install(lib, engine, report)?;
            status(lib)
        }
        Task::InstallWriter { model } => {
            managed::install(lib, model, report)?;
            status(lib)
        }
        Task::Script { project } => writer::parse(project, &project.content, false, &[]),
        Task::Write {
            project,
            allow_network,
        } => writer::draft(lib, project, *allow_network, report),
        Task::Render { project } => mix::render(lib, project, report),
        Task::Sample {
            host,
            text,
            cpu,
            seed,
        } => {
            *preview = None;
            let (track, folder) = voice::sample(lib, host, text, *cpu, *seed, report)?;
            let result = json!({"track":track});
            *preview = Some(Preview {
                token,
                parts: vec![track],
                _temp: folder,
            });
            Ok(result)
        }
        Task::SaveVoice {
            preview_token,
            title,
            playlist,
        } => {
            let take = preview
                .as_ref()
                .filter(|p| p.token == *preview_token)
                .context("This take has expired. Generate a new voice-over.")?;
            let result = voice::save(lib, take, title, *playlist)?;
            *preview = None;
            Ok(result)
        }
        Task::NewsKey {
            service,
            operation,
            key,
        } => writer::news_key(lib, service, operation, key.as_ref()),
    }
}
