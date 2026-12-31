//! A DJ set is an ordered group of original tracks and a separate final master.
//! Only the music models generate audio. Planning and mixing run locally.
mod cli;
mod export;
mod mix;
mod plan;
mod playlist;
mod queue;
#[cfg(test)]
mod tests;

pub use cli::Options;
pub use export::export;
pub use mix::render;
pub(crate) use plan::stock_cue;
pub use plan::{Brief, Idea, Plan};
pub(crate) use plan::{explicit_key, genre_tempo, keep_tempo, prompt_tempo};
pub use playlist::PlaylistMix;
pub use queue::Extra;
pub(crate) use queue::finish;
pub const MIX: &str = "dj-mix";

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Cue {
    pub track: i64,
    pub title: String,
    pub start: f64,
    pub overlap: f64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Set {
    pub playlist: Option<i64>,
    pub brief: Brief,
    pub cues: Vec<Cue>,
}
