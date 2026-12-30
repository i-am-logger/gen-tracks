//! Catalog capabilities describe the runners shipped or installed by this app.
//! A supported target is independent of the device available on the current host.
use super::{ARTWORK_MODELS, bundled, gguf, is_artwork};
use crate::{config::Config, domain::MODELS};
use anyhow::Context;
use serde_json::{Value, json};

#[derive(Clone, Copy, clap::ValueEnum, Debug, PartialEq, Eq, serde::Serialize)]
#[serde(rename_all = "lowercase")]
enum Target {
    Cpu,
    Amd,
    Nvidia,
    Vulkan,
    Cuda,
}

#[derive(clap::Args, Default)]
pub struct Query {
    /// Match any hardware target or backend, e.g. --device cpu,amd.
    #[arg(
        long,
        visible_alias = "hardware",
        value_enum,
        value_delimiter = ',',
        ignore_case = true
    )]
    device: Vec<Target>,
    /// Show only models that pass the checks on this machine.
    #[arg(long)]
    compatible: bool,
    /// Limit results to a single catalog.
    #[arg(long, value_parser = ["music", "artwork"], ignore_case = true)]
    kind: Option<String>,
    /// Search names, IDs, devices and backends.
    #[arg(long, short = 'q', default_value = "")]
    query: String,
}

impl Query {
    pub fn list(&self, cfg: &Config) -> Value {
        let mut entries = Vec::new();
        let include = |kind| {
            self.kind
                .as_deref()
                .is_none_or(|k| k.eq_ignore_ascii_case(kind))
        };
        if include("music") {
            entries.extend(MODELS.map(|(id, name)| cfg.model_info(id, name)));
        }
        if include("artwork") {
            entries.extend(ARTWORK_MODELS.map(|(id, name)| cfg.model_info(id, name)));
        }
        let words = self.query.to_lowercase();
        entries.retain(|entry| {
            (!self.compatible || entry["compatible"] == true)
                && (self.device.is_empty()
                    || self.device.iter().any(|d| {
                        entry["hardware"]
                            .as_array()
                            .is_some_and(|hw| hw.contains(&json!(d)))
                    }))
                && words.split_whitespace().all(|word| {
                    entry["search"]
                        .as_str()
                        .is_some_and(|text| text.contains(word))
                })
        });
        Value::Array(entries)
    }
}

pub(crate) fn describe(cfg: &Config, id: &str, info: &mut Value) {
    use Target::*;
    let (kind, targets, device): (_, &[Target], _) = match id {
        _ if bundled(id) => (
            if is_artwork(id) { "artwork" } else { "music" },
            if cfg!(ggml_vulkan) {
                &[Cpu, Amd, Nvidia, Vulkan]
            } else {
                &[Cpu]
            },
            gguf::device(cfg, id, false),
        ),
        _ => (
            "music",
            &[Nvidia, Cuda],
            gguf::nvidia().context("An NVIDIA GPU with a working CUDA driver is required."),
        ),
    };
    info["kind"] = json!(kind);
    info["hardware"] = json!(targets);
    let needs_tools = info["requires"]
        .as_array()
        .is_some_and(|list| !list.is_empty());
    info["compatible"] = json!(device.is_ok() && !needs_tools);
    match device {
        Ok(device) => info["device"] = json!(device),
        Err(error) => {
            info["deviceError"] = json!(error.to_string());
            if bundled(id) {
                info["enabled"] = json!(false);
                if info["ready"] == true {
                    info["reason"] = json!(error.to_string());
                }
            }
        }
    }
    // Both the desktop and CLI use this offline search index. Avoid matching
    // unrelated strings such as a username in a path or an error message.
    let mut search = format!("{id} {} {kind}", info["name"].as_str().unwrap_or_default());
    for field in ["hardware", "voices"] {
        if let Some(items) = info[field].as_array() {
            for label in items.iter().filter_map(Value::as_str) {
                search.push(' ');
                search.push_str(label);
            }
        }
    }
    info["search"] = json!(search.to_lowercase());
}
