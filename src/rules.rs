use crate::{
    domain::{MODELS, Track},
    library::{Library, checked_name},
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, TransactionBehavior::Immediate, params};
use serde::{Deserialize, Serialize};

/// Empty criteria are wildcards. A saved list is evaluated against current
/// tracks, so a metadata change and its undo always have the same effect.
#[derive(Debug, Default, Serialize, Deserialize, Clone)]
#[serde(default, deny_unknown_fields)]
pub struct Rule {
    pub genre: String,
    pub model: String,
    pub album: String,
    pub review: String,
    pub text: String,
    pub min_rating: u8,
    pub favorite: bool,
    pub bpm_min: u16,
    pub bpm_max: u16,
}

impl Rule {
    pub fn validate(&self) -> Result<()> {
        ensure!(self.min_rating <= 5, "Choose a rating from 0 to 5.");
        ensure!(
            self.bpm_min <= 999
                && self.bpm_max <= 999
                && (self.bpm_max == 0 || self.bpm_min <= self.bpm_max),
            "Choose a valid tempo range."
        );
        ensure!(
            matches!(
                self.review.as_str(),
                "" | "unreviewed" | "winner" | "shortlist"
            ),
            "Unknown review."
        );
        ensure!(
            self.model.is_empty()
                || self.model == "import"
                || MODELS.iter().any(|m| m.0 == self.model),
            "Unknown model."
        );
        ensure!(
            self.genre.chars().count() <= 80
                && self.album.len() <= 32768
                && self.text.chars().count() <= 240,
            "Shorten your playlist criteria."
        );
        Ok(())
    }
    pub fn matches(&self, t: &Track) -> bool {
        let m = &t.meta;
        if m.trashed
            || m.review == "archive"
            || m.rating < self.min_rating
            || (self.favorite && !m.favorite)
            || (self.bpm_min > 0 && m.bpm < self.bpm_min)
            || (self.bpm_max > 0 && (m.bpm == 0 || m.bpm > self.bpm_max))
            || (!self.genre.is_empty() && m.genre.to_lowercase() != self.genre.to_lowercase())
            || (!self.album.is_empty() && m.album != self.album)
            || (!self.model.is_empty()
                && if self.model == "import" {
                    !t.recipe.model.is_empty()
                } else {
                    t.recipe.model != self.model
                })
            || (!self.review.is_empty()
                && if self.review == "unreviewed" {
                    !m.review.is_empty()
                } else {
                    m.review != self.review
                })
        {
            return false;
        }
        if self.text.trim().is_empty() {
            return true;
        }
        let text = [
            &m.title,
            &m.artist,
            &m.album,
            &m.genre,
            &m.tags,
            &m.notes,
            &m.key,
            &t.recipe.prompt,
        ]
        .map(String::as_str)
        .join(" ")
        .to_lowercase();
        self.text
            .to_lowercase()
            .split_whitespace()
            .all(|w| text.contains(w))
    }
}

pub fn manual(db: &Connection, list: i64) -> Result<()> {
    let dynamic: bool = db.query_row(
        "SELECT EXISTS(SELECT 1 FROM smart_rules WHERE playlist=?)",
        [list],
        |r| r.get(0),
    )?;
    ensure!(
        !dynamic,
        "Smart playlists are updated by their rules. Choose a regular playlist."
    );
    Ok(())
}

impl Library {
    pub fn smart(&mut self, id: Option<i64>, name: &str, rule: &Rule) -> Result<i64> {
        let name = checked_name(name)?;
        rule.validate()?;
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let hint = "Choose a unique playlist name.";
        let list = if let Some(id) = id {
            ensure!(tx.execute("UPDATE playlists SET name=?1 WHERE id=?2 AND id IN (SELECT playlist FROM smart_rules)",
                params![name,id]).context(hint)?==1, "Smart playlist not found.");
            id
        } else {
            tx.execute("INSERT INTO playlists(name) VALUES(?)", [name])
                .context(hint)?;
            tx.last_insert_rowid()
        };
        tx.execute("INSERT INTO smart_rules(playlist,rule) VALUES(?,?) ON CONFLICT(playlist) DO UPDATE SET rule=excluded.rule",
            params![list,serde_json::to_string(rule)?])?;
        tx.commit()?;
        Ok(list)
    }
}
