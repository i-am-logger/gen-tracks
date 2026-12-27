//! A cleanup action has a specific target. No file, playlist, track or
//! credential is removed, and an active writer never loses its receipt.
use crate::{domain::now, library::Library};
use anyhow::{Result, ensure};
use rusqlite::TransactionBehavior::Immediate;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};

#[derive(Debug, Clone, Copy, Deserialize, Serialize, clap::ValueEnum)]
#[serde(rename_all = "camelCase")]
pub enum Target {
    Waiting,
    Covers,
    Jobs,
    Errors,
    Listening,
    Usage,
}

impl Library {
    pub fn cleanup(&mut self, targets: &[Target]) -> Result<Value> {
        ensure!(!targets.is_empty(), "Choose something to clear.");
        let _guard = targets
            .iter()
            .any(|t| matches!(t, Target::Usage))
            .then(|| crate::cloud::router::text_receipts(self, true))
            .transpose()?;
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let mut counts = json!({});
        // Removing waiting jobs directly would leave DJ sets in an
        // indeterminate state. Record their cancellation before pruning.
        if targets.iter().any(|k| matches!(k, Target::Waiting)) {
            counts["waiting"] = json!(tx.execute(
                "UPDATE jobs SET state='canceled',finished=? WHERE state='queued'",
                [now()]
            )?);
        }
        for &key in targets {
            let n=match key {
                Target::Waiting=>continue,
                Target::Covers=>tx.execute("DELETE FROM cover_queue WHERE stage='queued'",[])?,
                Target::Jobs=>Self::prune_jobs(&tx)?,
                Target::Errors=>tx.execute("UPDATE jobs SET error='' WHERE state IN ('failed','canceled','complete') AND error<>''",[])?,
                Target::Listening=>tx.execute("UPDATE tracks SET document=json_set(document,'$.played',0)
                      WHERE json_extract(document,'$.played')>0",[])?,
                Target::Usage=>tx.execute("DELETE FROM cloud_usage WHERE state<>'running'",[])?,
            };
            counts[serde_json::to_value(key)?.as_str().unwrap()] = json!(n);
        }
        tx.commit()?;
        Ok(counts)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{Recipe, Track};
    #[test]
    fn clears_only_chosen_history_preserving_work_audio_and_play_counts() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let mut lib = Library::open(dir.path())?;
        let r = Recipe {
            prompt: "test".into(),
            genre: "ambient".into(),
            model: "flash".into(),
            seconds: 30,
            ..Default::default()
        };
        let ids = lib.enqueue(r, 3, None, &[])?;
        lib.claim()?.unwrap();
        lib.failed(ids[0], "technical debug detail")?;
        lib.claim()?.unwrap();
        let t = Track {
            path: dir.path().join("speech.wav"),
            played: 1111,
            plays: 7,
            ..Default::default()
        };
        let id = crate::library::store_new(&lib.db, &t)?.unwrap();
        lib.db.execute(
            "INSERT INTO cover_queue(track,model,cover) VALUES(?1,'flux',1)",
            [id],
        )?;
        lib.db.execute_batch(
            "INSERT INTO cloud_usage(job,provider,model,started,requested,reference,state)
            VALUES (1,'test','test',1,1,0,'failed'), (2,'test','test',1,1,0,'running')",
        )?;
        lib.cleanup(&[Target::Errors, Target::Listening])?;
        assert_eq!(lib.job(ids[0])?.error, "");
        assert_eq!(lib.job(ids[2])?.state, "queued");
        assert_eq!((lib.track(id)?.played, lib.track(id)?.plays), (0, 7));
        let writing = crate::cloud::router::text_receipts(&lib, false)?;
        assert!(lib.cleanup(&[Target::Waiting, Target::Usage]).is_err());
        assert_eq!(lib.job(ids[2])?.state, "queued");
        drop(writing);
        let stats = lib.cleanup(&[Target::Jobs, Target::Waiting, Target::Covers, Target::Usage])?;
        assert_eq!(stats, json!({"waiting":1,"jobs":2,"covers":1,"usage":1}));
        assert!(lib.running(ids[1])?);
        assert_eq!(lib.track(id)?.path, t.path);
        let state: String = lib
            .db
            .query_row("SELECT state FROM cloud_usage", [], |r| r.get(0))?;
        assert_eq!(state, "running");
        Ok(())
    }
}
