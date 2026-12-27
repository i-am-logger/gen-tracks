use super::{Project, Report, episode, history, managed, mix, status, voice, writer};
use crate::{cloud::Key, library::Library};
use anyhow::{Context, Result, ensure};
use serde_json::{Value, json};
use std::{
    fs,
    path::{Path, PathBuf},
};

#[derive(clap::Args)]
pub struct Options {
    #[command(subcommand)]
    action: Command,
}
#[derive(clap::Subcommand)]
enum Command {
    /// Show local speech engines, voices and writer clients.
    Voices,
    /// Install an isolated, verified local voice engine.
    Install {
        #[arg(value_parser=["kokoro","chatterbox","qwen"])]
        engine: String,
    },
    /// List installed Omarchy text models and running state.
    Models,
    /// List built-in script writers, supported contexts and setup status.
    Writers,
    /// Download and verify a local script writer and any missing runtime.
    InstallWriter { model: String },
    /// Read, set (from stdin), or remove a key from the desktop keyring.
    NewsKey {
        #[arg(value_parser=["newsapi","tavily"])]
        service: String,
        #[arg(value_parser=["status","save","remove"])]
        operation: String,
    },
    /// Parse pasted content without using AI. Returns an editable project.
    Script { file: PathBuf },
    /// Fetch source excerpts for review, without calling the writer.
    Sources {
        file: PathBuf,
        #[arg(long)]
        allow_network: bool,
    },
    /// Write a script with a selected text provider. No audio is rendered.
    Write {
        file: PathBuf,
        #[arg(long)]
        allow_network: bool,
    },
    /// Render a reviewed plan or verbatim script locally. No online requests.
    Render { file: PathBuf },
    /// List the saved episodes.
    List,
    /// Show the plan and timing for a finished episode.
    Show { master: i64 },
}

fn read(path: &Path) -> Result<Project> {
    ensure!(
        path.is_file() && path.metadata()?.len() < 2_000_000,
        "Choose a project JSON file under 2 MB."
    );
    let project: Project =
        serde_json::from_reader(fs::File::open(path)?).context("Invalid episode JSON.")?;
    project.check_limits()?;
    Ok(project)
}
fn apply(mut project: Project, plan: Value) -> Result<Project> {
    project.segments = serde_json::from_value(plan["segments"].clone())?;
    project.sources = serde_json::from_value(plan["sources"].clone())?;
    if !project.sources.is_empty() {
        project.lookup = "reviewed".into();
    }
    project.check_limits()?;
    Ok(project)
}
fn script(project: Project) -> Result<Project> {
    let plan = writer::parse(&project, &project.content, false, &[])?;
    apply(project, plan)
}
impl Options {
    pub fn execute(self, lib: &Library) -> Result<Value> {
        let report: &mut Report<'_> = &mut |_, _| Ok(());
        match self.action {
            Command::Voices => status(lib),
            Command::Models => writer::text_models(lib, "list", "", report),
            Command::Writers => Ok(json!(managed::catalog(&lib.config()?))),
            Command::InstallWriter { model } => {
                managed::install(lib, &model, report)?;
                Ok(json!(managed::catalog(&lib.config()?)))
            }
            Command::Install { engine } => {
                voice::install(lib, &engine, report)?;
                status(lib)
            }
            Command::NewsKey { service, operation } => {
                let key = (operation == "save").then(Key::read).transpose()?;
                writer::news_key(lib, &service, &operation, key.as_ref())
            }
            Command::Script { file } => Ok(json!(script(read(&file)?)?)),
            Command::Sources {
                file,
                allow_network,
            } => {
                let mut p = read(&file)?;
                let data = writer::research(lib, &p, allow_network, report)?;
                p.sources = serde_json::from_value(data["sources"].clone())?;
                p.lookup = "reviewed".into();
                Ok(json!(p))
            }
            Command::Write {
                file,
                allow_network,
            } => {
                let p = read(&file)?;
                let plan = writer::draft(lib, &p, allow_network, report)?;
                Ok(json!(apply(p, plan)?))
            }
            Command::Render { file } => {
                let mut p = read(&file)?;
                if p.segments.is_empty() && !p.content.trim().is_empty() {
                    p = script(p)?;
                }
                mix::render(lib, &p, report)
            }
            Command::List => history(lib),
            Command::Show { master } => episode(lib, master),
        }
    }
}
