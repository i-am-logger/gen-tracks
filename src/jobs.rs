use crate::{
    domain::{Job, Recipe, Track, now},
    library::{Library, store_new},
};
use anyhow::{Context, Result, ensure};
use rusqlite::{OptionalExtension, Row, TransactionBehavior::Immediate, params};
use serde_json::{Value, json};

const SELECT: &str = "SELECT id,recipe,state,created,started,finished,error,track,stage,progress,number,total,batch,playlist FROM jobs";

fn parse(row: &Row<'_>) -> rusqlite::Result<Job> {
    let raw: String = row.get(1)?;
    let recipe = serde_json::from_str(&raw).map_err(|e| {
        rusqlite::Error::FromSqlConversionFailure(1, rusqlite::types::Type::Text, Box::new(e))
    })?;
    Ok(Job {
        id: row.get(0)?,
        recipe,
        state: row.get(2)?,
        created: row.get(3)?,
        started: row.get(4)?,
        finished: row.get(5)?,
        error: row.get(6)?,
        track: row.get(7)?,
        stage: row.get(8)?,
        progress: row.get(9)?,
        number: row.get(10)?,
        total: row.get(11)?,
        batch: row.get(12)?,
        playlist: row.get(13)?,
    })
}

impl Library {
    pub fn enqueue(
        &mut self,
        mut recipe: Recipe,
        count: u32,
        playlist: Option<i64>,
    ) -> Result<Vec<i64>> {
        ensure!(
            (1..=100).contains(&count),
            "Choose 1 to 100 tracks per batch."
        );
        if recipe.settings.is_none() {
            recipe.settings = Some(self.saved_tuning(&recipe.model)?);
        }
        recipe.validate()?;
        if let Some(reference) = &recipe.reference {
            crate::audio::check_reference(reference)?;
        }
        let tx = self.db.transaction_with_behavior(Immediate)?;
        if let Some(list) = playlist {
            crate::rules::manual(&tx, list)?;
        }
        let position: i64 =
            tx.query_row("SELECT coalesce(max(position),0) FROM jobs", [], |r| {
                r.get(0)
            })?;
        let mut ids = vec![];
        let mut seeds = std::collections::BTreeSet::new();
        let created = now();
        for i in 0..count {
            let mut take = recipe.take(i, count)?;
            while !seeds.insert(take.seed) {
                take = recipe.take(i, count)?;
            }
            tx.execute("INSERT INTO jobs(recipe,created,number,total,batch,position,playlist) VALUES(?,?,?,?,?,?,?)",
                params![serde_json::to_string(&take)?,created,i+1,count,ids.first().unwrap_or(&0),position+i64::from(i)+1,playlist])
                .context("Cannot save the batch. Check the destination playlist.")?;
            let id = tx.last_insert_rowid();
            if i == 0 {
                tx.execute("UPDATE jobs SET batch=id WHERE id=?", [id])?;
            }
            ids.push(id);
        }
        tx.commit()?;
        Ok(ids)
    }

    pub fn jobs(&self) -> Result<Vec<Job>> {
        let mut stmt = self.db.prepare(&format!(
            "{SELECT} ORDER BY
           CASE state WHEN 'running' THEN 0 WHEN 'canceling' THEN 0 WHEN 'queued' THEN 1 ELSE 2 END,
           CASE WHEN state='queued' THEN position ELSE -finished END, id DESC"
        ))?;
        Ok(stmt
            .query_map([], parse)?
            .collect::<rusqlite::Result<Vec<_>>>()?)
    }
    pub fn snapshot(&self) -> Result<Value> {
        Ok(json!({"jobs":self.jobs()?,"paused":self.get::<bool>("paused")?.unwrap_or(false)}))
    }
    pub fn job(&self, id: i64) -> Result<Job> {
        Ok(self
            .db
            .query_row(&format!("{SELECT} WHERE id=?1"), [id], parse)?)
    }
    pub fn claim(&mut self) -> Result<Option<Job>> {
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let id: Option<i64> = tx
            .query_row(
                "SELECT id FROM jobs WHERE state='queued'
                AND NOT EXISTS (SELECT 1 FROM settings WHERE key='paused' AND value='true')
                AND NOT EXISTS (SELECT 1 FROM jobs WHERE state IN ('running','canceling'))
                ORDER BY position,id LIMIT 1",
                [],
                |r| r.get(0),
            )
            .optional()?;
        if let Some(id) = id {
            tx.execute(
                "UPDATE jobs SET state='running',started=?,stage='loading' WHERE id=?",
                params![now(), id],
            )?;
        }
        tx.commit()?;
        id.map(|i| self.job(i)).transpose()
    }
    pub fn recover_jobs(&self) -> Result<usize> {
        Ok(self.db.execute("UPDATE jobs SET
          error=CASE WHEN state='running' THEN 'Generation was interrupted. Retry to use the same settings.' ELSE '' END,
          state=CASE WHEN state='running' THEN 'failed' ELSE 'canceled' END,finished=? WHERE state IN ('running','canceling')",[now()])?)
    }
    pub fn cancel_job(&self, id: i64) -> Result<()> {
        let n=self.db.execute("UPDATE jobs SET state=CASE WHEN state='queued' THEN 'canceled' ELSE 'canceling' END,
               finished=CASE WHEN state='queued' THEN ?2 ELSE 0 END WHERE id=?1 AND state IN ('running','queued')",params![id,now()])?;
        ensure!(n > 0, "This job already ended.");
        Ok(())
    }
    pub fn cancel_waiting(&self, batch: Option<i64>) -> Result<usize> {
        Ok(self.db.execute("UPDATE jobs SET state='canceled',finished=?1 WHERE state='queued' AND (?2 IS NULL OR batch=?2)",params![now(),batch])?)
    }
    pub fn retry(&self, id: i64) -> Result<()> {
        let n=self.db.execute("UPDATE jobs SET state='queued',stage='',progress=0,error='',started=0,finished=0,
            position=(SELECT max(position)+1 FROM jobs) WHERE id=? AND state IN ('failed','canceled')",[id])?;
        ensure!(n == 1, "Only failed or canceled jobs can be retried.");
        Ok(())
    }
    pub fn move_next(&self, id: i64) -> Result<()> {
        let n=self.db.execute("UPDATE jobs SET position=(SELECT min(position)-1 FROM jobs WHERE state='queued') WHERE id=?1 AND state='queued'",[id])?;
        ensure!(n == 1, "Only waiting jobs can change position.");
        Ok(())
    }
    pub fn progress(&self, id: i64, stage: &str, value: f32) -> Result<bool> {
        let n = self.db.execute(
            "UPDATE jobs SET stage=?,progress=max(progress,?) WHERE id=? AND state='running'",
            params![stage, value, id],
        )?;
        Ok(n == 1)
    }
    pub fn running(&self, id: i64) -> Result<bool> {
        Ok(self
            .db
            .query_row("SELECT state='running' FROM jobs WHERE id=?", [id], |row| {
                row.get(0)
            })?)
    }
    pub fn finish_track(&mut self, id: i64, track: &Track) -> Result<i64> {
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let track_id =
            store_new(&tx, track)?.context("That take already exists in your library.")?;
        let n = tx.execute(
            "UPDATE jobs SET state='complete',stage='ready',progress=1,track=?,finished=?
                   WHERE id=? AND state IN ('running','canceling')",
            params![track_id, now(), id],
        )?;
        ensure!(n == 1, "Unknown generation.");
        tx.execute("INSERT INTO members(playlist,track,position)
            SELECT playlist,?2,coalesce((SELECT max(position)+1 FROM members WHERE playlist=jobs.playlist),1)
            FROM jobs WHERE id=?1 AND playlist IS NOT NULL", params![id,track_id])?;
        tx.commit()?;
        Ok(track_id)
    }
    pub fn failed(&self, id: i64, error: &str) -> Result<()> {
        self.db.execute("UPDATE jobs SET error=CASE WHEN state='canceling' THEN '' ELSE ? END,
            state=CASE WHEN state='canceling' THEN 'canceled' ELSE 'failed' END,finished=? WHERE id=? AND state IN ('running','canceling')",
            params![error,now(),id])?;
        Ok(())
    }
    pub fn clear_history(&self) -> Result<()> {
        self.db.execute(
            "DELETE FROM jobs WHERE state IN ('failed','canceled','complete')",
            [],
        )?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tuning::Tuning;
    #[test]
    fn queue_is_serial_persistent_and_editable() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let mut lib = Library::open(dir.path())?;
        let list = lib.playlist(None, "Rough mixes", &[])?;
        let r = Recipe {
            model: "turbo".into(),
            seed: Some(0),
            prompt: "Strings".into(),
            ..Recipe::default()
        };
        let ids = lib.enqueue(r, 3, Some(list))?;
        let mut t = Tuning::defaults("turbo");
        t.steps = 17;
        lib.set_tuning("turbo", &t)?;
        let first = lib.claim()?.unwrap();
        assert_eq!(first.id, ids[0]);
        assert_eq!(first.recipe.tuning().steps, 8);
        assert!(lib.claim()?.is_none());
        lib.set("paused", &true)?;
        let tid = lib.finish_track(
            first.id,
            &Track {
                path: "song.flac".into(),
                ..Track::default()
            },
        )?;
        assert_eq!(lib.playlists()?[0].members, [tid]);
        assert!(lib.claim()?.is_none());
        drop(lib);
        let mut lib = Library::open(dir.path())?;
        assert!(lib.claim()?.is_none());
        lib.set("paused", &false)?;
        lib.move_next(ids[2])?;
        assert_eq!(lib.claim()?.unwrap().recipe.seed, Some(2));
        lib.cancel_job(ids[2])?;
        assert!(!lib.running(ids[2])?);
        assert!(lib.claim()?.is_none());
        lib.failed(ids[2], "interrupt")?;
        assert_eq!(lib.job(ids[2])?.state, "canceled");
        lib.retry(ids[2])?;
        assert_eq!(lib.claim()?.unwrap().recipe.seed, Some(1));
        lib.recover_jobs()?;
        assert_eq!(lib.job(ids[1])?.state, "failed");
        assert_eq!(lib.claim()?.unwrap().recipe.seed, Some(2));
        Ok(())
    }
    #[test]
    fn invalid_batch_never_enqueues_partial_work() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let mut lib = Library::open(dir.path())?;
        let r = Recipe {
            prompt: "Groove".into(),
            ..Default::default()
        };
        assert!(lib.enqueue(r.clone(), 0, None).is_err());
        assert!(lib.enqueue(r.clone(), 3, Some(42)).is_err());
        assert!(lib.jobs()?.is_empty());
        lib.enqueue(r, 100, None)?;
        assert_eq!(lib.jobs()?.len(), 100);
        assert_eq!(lib.cancel_waiting(None)?, 100);
        assert!(lib.claim()?.is_none());
        Ok(())
    }
}
