//! Queue a single local master from existing recordings. The queue freezes
//! membership and order, so later playlist edits cannot change the output.
use super::{Brief, MIX, queue::Submission};
use crate::{
    domain::{Recipe, now},
    library::Library,
    rules,
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior::Immediate, params};
use serde::{Deserialize, Serialize};

#[derive(Clone, Debug, Deserialize, clap::Args)]
pub struct PlaylistMix {
    /// ID of a regular playlist. Archived tracks, Trash and masters are excluded.
    pub playlist: i64,
    /// Preferred length of each transition in seconds (2–32).
    #[arg(long, default_value_t = 8)]
    pub crossfade: u32,
    /// Shorten or fit the mix to this many minutes (1–240).
    #[arg(long)]
    pub minutes: Option<u32>,
}

#[derive(Debug, Serialize)]
pub struct Preview {
    pub playlist: i64,
    pub title: String,
    pub tracks: Vec<i64>,
    pub seconds: u32,
    pub crossfade: u32,
    pub source_seconds: f64,
}

impl PlaylistMix {
    pub fn preview(&self, db: &Connection) -> Result<Preview> {
        rules::manual(db, self.playlist)?;
        ensure!(
            (2..=32).contains(&self.crossfade),
            "Choose a crossfade from 2 to 32 seconds."
        );
        let title: String = db
            .query_row(
                "SELECT name FROM playlists WHERE id=?",
                [self.playlist],
                |r| r.get(0),
            )
            .optional()?
            .context("This playlist no longer exists.")?;
        let mut query = db.prepare(
            "SELECT t.id,json_extract(t.document,'$.duration'),json_extract(t.document,'$.meta.title')
             FROM members m JOIN tracks t ON m.track=t.id LEFT JOIN reviews r ON r.track=t.id
             WHERE m.playlist=? AND coalesce(json_extract(t.document,'$.meta.trashed'),0)=0
             AND coalesce(r.decision,'')<>'archive' AND json_extract(t.document,'$.dj') IS NULL
             AND NOT EXISTS (SELECT 1 FROM media_kinds k WHERE k.track=t.id)
             ORDER BY m.position, m.track LIMIT 101")?;
        let mut tracks = Vec::new();
        let mut total = 0.;
        let mut overlap = f64::from(self.crossfade);
        let mut rows = query.query([self.playlist])?;
        while let Some(row) = rows.next()? {
            let duration: f64 = row.get(1)?;
            ensure!(
                (2.0..=900.0).contains(&duration),
                "“{}” must be between 2 seconds and 15 minutes long.",
                row.get::<_, String>(2)?
            );
            tracks.push(row.get(0)?);
            total += duration;
            overlap = overlap.min(duration / 3.);
        }
        ensure!(
            tracks.len() >= 2,
            "Add at least two active recordings to this playlist."
        );
        ensure!(
            tracks.len() <= 100,
            "Choose a playlist with up to 100 recordings."
        );
        let joins = (tracks.len() - 1) as f64;
        let seconds = if let Some(minutes) = self.minutes {
            ensure!(
                (1..=240).contains(&minutes),
                "Choose a length from 1 to 240 minutes."
            );
            ensure!(
                total >= f64::from(minutes * 60) + 0.51 * joins,
                "There is not enough audio. Add recordings or choose a shorter mix."
            );
            minutes * 60
        } else {
            (total - joins * overlap).floor() as u32
        };
        ensure!(
            seconds <= 4 * 3600,
            "Choose a target length of up to four hours."
        );
        Ok(Preview {
            playlist: self.playlist,
            title,
            tracks,
            seconds,
            crossfade: self.crossfade,
            source_seconds: total,
        })
    }

    pub fn enqueue(&self, lib: &mut Library, expected: &[i64]) -> Result<Submission> {
        let tx = lib.db.transaction_with_behavior(Immediate)?;
        let plan = self.preview(&tx)?;
        ensure!(
            plan.tracks == expected,
            "The playlist changed. Review the running order again."
        );
        let brief = Brief {
            title: plan.title.clone(),
            model: "playlist".into(),
            minutes: self.minutes,
            crossfade: self.crossfade,
            ..Default::default()
        };
        let master = Recipe {
            title: format!("{} · DJ set", plan.title),
            model: MIX.into(),
            seconds: plan.seconds,
            ..Default::default()
        };
        tx.execute(
            "INSERT INTO jobs(recipe,created,number,total,batch,position,playlist)
            VALUES(?,?,1,1,0,(SELECT coalesce(max(position),0)+1 FROM jobs),?)",
            params![serde_json::to_string(&master)?, now(), self.playlist],
        )?;
        let job = tx.last_insert_rowid();
        tx.execute("UPDATE jobs SET batch=id WHERE id=?", [job])?;
        tx.execute(
            "INSERT INTO dj_sets(batch,playlist,brief,planned,mix_job,sources)
            VALUES(?1,?2,?3,?4,?1,?5)",
            params![
                job,
                self.playlist,
                serde_json::to_string(&brief)?,
                plan.tracks.len(),
                serde_json::to_string(&plan.tracks)?
            ],
        )?;
        tx.commit()?;
        Ok(Submission {
            playlist: self.playlist,
            batch: job,
            queued: vec![job],
            mix_job: job,
        })
    }
}
