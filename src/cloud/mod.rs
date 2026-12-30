//! Cloud models share the local, single-consumer queue. Credentials and HTTP
//! responses are short lived. Only public model IDs and recovery IDs persist.
pub(crate) mod credentials;
mod hermes;
mod http;
mod render;
mod requests;
pub mod router;
pub mod usage;

use crate::domain::Recipe;
use anyhow::{Context, Result, ensure};
pub use credentials::Key;
pub use render::{generate, reference_stamp};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::path::Path;

#[derive(Clone, Copy, Debug, Deserialize, Serialize, PartialEq, Eq, clap::ValueEnum)]
#[serde(rename_all = "lowercase")]
pub enum Provider {
    Ace,
    Lyria,
    Elevenlabs,
    Openrouter,
    Hermes,
}

impl Provider {
    fn id(self) -> &'static str {
        match self {
            Self::Ace => "ace",
            Self::Lyria => "lyria",
            Self::Elevenlabs => "elevenlabs",
            Self::Openrouter => "openrouter",
            Self::Hermes => "hermes",
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::Ace => "ACE Cloud",
            Self::Lyria => "Google Lyria",
            Self::Elevenlabs => "ElevenLabs",
            Self::Openrouter => "OpenRouter",
            Self::Hermes => "ACE via Agent DJ",
        }
    }
}

#[derive(Debug, Serialize)]
pub struct Model {
    pub id: &'static str,
    pub name: &'static str,
    pub provider: Provider,
    pub remote: &'static str,
    pub min: u32,
    pub max: u32,
    pub reference: bool,
}

macro_rules! model {
    ($id:literal,$name:literal,$provider:ident,$remote:literal,$min:literal,$max:literal,$reference:literal) => {
        Model {
            id: $id,
            name: $name,
            provider: Provider::$provider,
            remote: $remote,
            min: $min,
            max: $max,
            reference: $reference,
        }
    };
}

pub const MODELS: &[Model] = &[
    model!(
        "ace-cloud",
        "ACE Music 1.0",
        Ace,
        "acemusic1.0",
        30,
        360,
        false
    ),
    model!(
        "ace-cloud-1.1",
        "ACE Music 1.1 Preview",
        Ace,
        "acemusic1.1-preview",
        30,
        360,
        false
    ),
    model!(
        "ace-hermes",
        "ACE Music · Agent DJ",
        Hermes,
        "acemusic-v1",
        30,
        480,
        false
    ),
    model!("lyria-4", "Google Lyria 4", Lyria, "lyria-4", 45, 300, true),
    model!(
        "lyria-3.5",
        "Google Lyria 3.5",
        Lyria,
        "lyria-3.5",
        30,
        180,
        false
    ),
    model!(
        "lyria-clip",
        "Google Lyria 3 Clip",
        Lyria,
        "lyria-3-clip-preview",
        30,
        30,
        false
    ),
    model!(
        "elevenlabs",
        "Eleven Music 2.5",
        Elevenlabs,
        "music_v2_5",
        3,
        600,
        false
    ),
    model!(
        "elevenlabs-v2",
        "Eleven Music 2",
        Elevenlabs,
        "music_v2",
        3,
        600,
        false
    ),
];

pub fn model(id: &str) -> Option<&'static Model> {
    MODELS.iter().find(|m| m.id == id)
}

pub fn check_support(m: &Model) -> Result<()> {
    use crate::config::installed;
    ensure!(
        installed("ffmpeg") && installed("ffprobe"),
        "Install FFmpeg and ffprobe to process audio."
    );
    if m.provider == Provider::Hermes {
        ensure!(
            crate::config::is_executable(&crate::config::system_tool("ssh")),
            "Install OpenSSH to use ACE through Agent DJ."
        );
    } else {
        ensure!(
            crate::config::is_executable(&crate::config::system_tool("secret-tool")),
            "Install libsecret (secret-tool) to use API keys."
        );
    }
    Ok(())
}

pub fn authorize(r: &Recipe, allow_cloud: bool, allow_reference: bool) -> Result<()> {
    if model(&r.model).is_some() {
        ensure!(
            allow_cloud,
            "Cloud generation may incur charges. Confirm the batch or use --allow-cloud."
        );
        ensure!(
            r.reference.is_none() || allow_reference,
            "Confirm the instrumental reference upload or use --allow-reference-upload."
        );
    }
    Ok(())
}

pub fn preflight(dir: &Path, r: &Recipe) -> Result<()> {
    if let Some(m) = model(&r.model)
        && m.provider != Provider::Hermes
    {
        credentials::require(dir, m.provider)?;
    }
    Ok(())
}

pub fn validate(m: &Model, r: &Recipe) -> Result<()> {
    ensure!(
        r.change.is_none(),
        "Use a local ACE-Step model for section edits."
    );
    ensure!(
        r.reference.is_none() || m.reference,
        "Use a local ACE-Step model or Lyria 4 for reference audio."
    );
    ensure!(
        r.settings.is_none(),
        "Local model settings do not apply to cloud generation."
    );
    ensure!(
        r.seed.is_none(),
        "Cloud prompts do not support a fixed starting seed."
    );
    ensure!(
        (m.min..=m.max).contains(&r.seconds),
        "{} needs a target of {} to {} seconds.",
        m.name,
        m.min,
        m.max
    );
    requests::validate(m, r)
}

#[derive(Debug, Deserialize, Clone, Copy)]
#[serde(rename_all = "camelCase")]
pub enum Operation {
    Status,
    Save,
    Remove,
    Test,
}

pub fn manage(dir: &Path, provider: Provider, op: Operation, key: Option<Key>) -> Result<Value> {
    let mut quota = Value::Null;
    let mut connected = false;
    let configured = match op {
        Operation::Status if provider == Provider::Hermes => false,
        Operation::Status => credentials::lookup(dir, provider)?.is_some(),
        Operation::Save => {
            credentials::save(dir, provider, &key.context("Enter a key to save.")?)?;
            true
        }
        Operation::Remove => {
            credentials::remove(dir, provider)?;
            false
        }
        Operation::Test => {
            if provider == Provider::Hermes {
                hermes::probe()?;
            } else {
                let key = credentials::require(dir, provider)?;
                quota = http::probe(provider, key)?;
            }
            connected = true;
            true
        }
    };
    Ok(json!({"provider":provider,"configured":configured,"connected":connected,"quota":quota}))
}

pub fn event(dir: &Path, provider: Provider, operation: Operation, key: Option<Key>) -> Value {
    let mut out = manage(dir, provider, operation, key)
        .unwrap_or_else(|e| json!({"provider":provider,"error":e.to_string()}));
    out["event"] = json!("cloud");
    out
}
