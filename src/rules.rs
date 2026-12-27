use crate::{
    domain::{MODELS, Track},
    library::{Library, checked_name},
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, TransactionBehavior::Immediate, params};
use serde::{Deserialize, Serialize};
use std::cell::OnceCell;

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
                || self.model == crate::dj::MIX
                || MODELS.iter().any(|m| m.0 == self.model)
                || crate::cloud::model(&self.model).is_some(),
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
    pub fn members(&self, tracks: &[Track], index: &[OnceCell<String>]) -> Vec<i64> {
        let query = self.text.to_lowercase();
        let words: Vec<_> = query.split_whitespace().collect();
        tracks
            .iter()
            .zip(index)
            .filter(|(t, cache)| {
                self.matches(t)
                    && (words.is_empty() || {
                        let text = cache.get_or_init(|| t.search_text());
                        words.iter().all(|word| text.contains(word))
                    })
            })
            .map(|(t, _)| t.id)
            .collect()
    }

    fn matches(&self, t: &Track) -> bool {
        let m = &t.meta;
        let model = if t.recipe.model.is_empty() {
            "import"
        } else {
            &t.recipe.model
        };
        let review = if m.review.is_empty() {
            "unreviewed"
        } else {
            &m.review
        };
        !m.trashed
            && m.review != "archive"
            && m.rating >= self.min_rating
            && (!self.favorite || m.favorite)
            && m.bpm >= self.bpm_min
            && (self.bpm_max == 0 || (1..=self.bpm_max).contains(&m.bpm))
            && (self.genre.is_empty() || m.genre.to_lowercase() == self.genre.to_lowercase())
            && (self.album.is_empty() || m.album == self.album)
            && (self.model.is_empty() || model == self.model)
            && (self.review.is_empty() || review == self.review)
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
