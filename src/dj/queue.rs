use super::{Brief, MIX, Plan};
use crate::{
    cloud,
    domain::{Job, Recipe, Track, now},
    library::Library,
};
use anyhow::{Context, Result, ensure};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior::Immediate, params};
use serde::Serialize;

#[derive(Debug, Serialize)]
pub struct Submission {
    pub playlist: i64,
    pub batch: i64,
    pub queued: Vec<i64>,
    pub mix_job: i64,
}

impl Library {
    pub fn enqueue_set(&mut self, plan: &Plan, allow_cloud: bool) -> Result<Submission> {
        let brief = &plan.brief;
        self.config()?.require_enabled(&brief.model)?;
        let source = &plan.parts[0].recipe;
        cloud::authorize(source, allow_cloud, false)?;
        let remote = cloud::model(&brief.model).is_some();
        let master = Recipe {
            title: format!("{} · DJ set", brief.title),
            model: MIX.into(),
            seconds: plan.seconds,
            genre: brief.genre.clone(),
            prompt: brief.prompt.clone(),
            bpm: brief.bpm,
            key: brief.key.clone(),
            ..Default::default()
        };
        let tx = self.db.transaction_with_behavior(Immediate)?;
        tx.execute("INSERT INTO playlists(name) VALUES(?)", [&brief.title])
            .context("A playlist with this name already exists. Choose another set name.")?;
        let playlist = tx.last_insert_rowid();
        let position: i64 =
            tx.query_row("SELECT coalesce(max(position),0) FROM jobs", [], |r| {
                r.get(0)
            })?;
        let total = plan.parts.len() + 1;
        let time = now();
        let mut ids = Vec::with_capacity(total);
        for recipe in plan.parts.iter().map(|part| &part.recipe).chain([&master]) {
            let number = ids.len() + 1;
            let list = (number != total).then_some(playlist);
            tx.execute(
                "INSERT INTO jobs(recipe,created,number,total,batch,position,playlist)
                VALUES(?,?,?,?,?,?,?)",
                params![
                    serde_json::to_string(recipe)?,
                    time,
                    number,
                    total,
                    ids.first().unwrap_or(&0),
                    position + number as i64,
                    list
                ],
            )?;
            let id = tx.last_insert_rowid();
            if ids.is_empty() {
                tx.execute("UPDATE jobs SET batch=id WHERE id=?", [id])?;
            }
            if remote && list.is_some() {
                tx.execute("INSERT INTO cloud_requests(job) VALUES(?)", [id])?;
            }
            ids.push(id);
        }
        let batch = ids[0];
        let mix_job = ids[total - 1];
        tx.execute(
            "INSERT INTO dj_sets(batch,playlist,brief,planned,mix_job) VALUES(?,?,?,?,?)",
            params![
                batch,
                playlist,
                serde_json::to_string(brief)?,
                plan.parts.len(),
                mix_job
            ],
        )?;
        tx.commit()?;
        Ok(Submission {
            playlist,
            batch,
            queued: ids,
            mix_job,
        })
    }

    pub fn set_name(&self, batch: i64) -> Result<Option<String>> {
        Ok(self
            .db
            .query_row(
                "SELECT json_extract(brief,'$.title') FROM dj_sets WHERE batch=?",
                [batch],
                |r| r.get(0),
            )
            .optional()?)
    }

    pub(super) fn sources(&self, job: &Job) -> Result<(Brief, Option<i64>, Vec<Track>)> {
        let (raw, playlist): (String, Option<i64>) = self.db.query_row(
            "SELECT brief,playlist FROM dj_sets WHERE mix_job=? AND batch=?",
            params![job.id, job.batch],
            |r| Ok((r.get(0)?, r.get(1)?)),
        )?;
        let mut q = self.db.prepare(
            "SELECT track FROM jobs WHERE batch=? AND id<>? AND state='complete' ORDER BY number",
        )?;
        let mut tracks = vec![];
        for row in q.query_map(params![job.batch, job.id], |r| r.get::<_, Option<i64>>(0))? {
            let track = self.track(row?.context("A set track was removed from the library.")?)?;
            ensure!(
                !track.meta.trashed,
                "Restore “{}” from Trash before retrying the mix.",
                track.meta.title
            );
            tracks.push(track);
        }
        ensure!(
            tracks.len() + 1 == job.total as usize,
            "Retry the missing tracks to finish this set."
        );
        Ok((serde_json::from_str(&raw)?, playlist, tracks))
    }
}

// Run in the same transaction as finish_track. A retry or "render next"
// must not change playlist order, and a master is never a playlist member.
pub(crate) fn finish(tx: &Connection, id: i64, track: i64) -> Result<bool> {
    let set = tx
        .query_row(
            "SELECT d.batch,d.mix_job,j.number,d.playlist FROM jobs j
        JOIN dj_sets d ON j.batch=d.batch WHERE j.id=?",
            [id],
            |r| {
                Ok((
                    r.get::<_, i64>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, u32>(2)?,
                    r.get::<_, Option<i64>>(3)?,
                ))
            },
        )
        .optional()?;
    let Some((batch, master, number, playlist)) = set else {
        return Ok(false);
    };
    if id == master {
        tx.execute(
            "UPDATE dj_sets SET mix=? WHERE batch=?",
            params![track, batch],
        )?;
        return Ok(true);
    }
    if let Some(list) = playlist {
        tx.execute(
            "INSERT INTO members(playlist,track,position) VALUES(?,?,?)",
            params![list, track, number],
        )?;
    }
    // When tiny duration errors can be absorbed by slightly shorter
    // crossfades, prefer those over another generation. Automatic recovery
    // is local only, one track at a time, with a cap on model attempts.
    let pending: bool = tx.query_row(
        "SELECT state='queued' FROM jobs WHERE id=?",
        [master],
        |r| r.get(0),
    )?;
    if pending
        && let Some(gap) = Gap::measure(tx, master)?
        && gap.count < gap.planned + gap.planned.div_ceil(2)
        && cloud::model(&gap.brief.model).is_none()
    {
        gap.insert(tx, 1)?;
    }
    Ok(true)
}

#[derive(Debug, Clone, Serialize)]
pub struct Extra {
    pub model: String,
    pub count: u32,
    pub seconds: u32,
}

struct Gap {
    batch: i64,
    master: i64,
    playlist: Option<i64>,
    planned: u32,
    count: u32,
    brief: Brief,
    extra: Extra,
}

impl Gap {
    fn measure(db: &Connection, master: i64) -> Result<Option<Self>> {
        let row = db
            .query_row(
                "SELECT d.batch,d.playlist,d.planned,d.brief,json_extract(j.recipe,'$.seconds'),
                    count(*),sum(json_extract(t.document,'$.duration'))
             FROM dj_sets d JOIN jobs j ON d.mix_job=j.id
             JOIN jobs p ON p.batch=d.batch AND p.id<>j.id
             JOIN tracks t ON p.track=t.id
             WHERE d.mix_job=? GROUP BY d.batch HAVING count(*)=j.total-1",
                [master],
                |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, Option<i64>>(1)?,
                        r.get::<_, u32>(2)?,
                        r.get::<_, String>(3)?,
                        r.get::<_, u32>(4)?,
                        r.get::<_, u32>(5)?,
                        r.get::<_, f64>(6)?,
                    ))
                },
            )
            .optional()?;
        let Some((batch, playlist, planned, raw, target, count, seconds)) = row else {
            return Ok(None);
        };
        let brief: Brief = serde_json::from_str(&raw)?;
        let fade = brief.crossfade;
        let minimum = (fade / 2).min(2);
        if count >= 100 || seconds >= f64::from(target + minimum * (count - 1)) {
            return Ok(None);
        }
        let need = (f64::from(target + fade * (count - 1)) - seconds).ceil() as u32;
        let n = need.div_ceil(brief.track_seconds - fade);
        if count + n > 100 {
            return Ok(None);
        }
        let min = cloud::model(&brief.model).map_or(30, |m| m.min.max(30));
        let extra = Extra {
            model: brief.model.clone(),
            count: n,
            seconds: (need + n * fade).max(n * min),
        };
        Ok(Some(Self {
            batch,
            master,
            playlist,
            planned,
            count,
            brief,
            extra,
        }))
    }

    // Keep the ending last, including when the queue was manually reordered.
    // Preserve source job IDs, take history, and the original master job.
    fn insert(&self, tx: &Connection, n: u32) -> Result<Vec<i64>> {
        let batch = self.batch;
        let place = self.count;
        let position: i64 = tx.query_row("SELECT max(position) FROM jobs", [], |r| r.get(0))?;
        for table in ["jobs", "takes"] {
            tx.execute(
                &format!(
                    "UPDATE {table} SET total=total+?1,number=number+iif(number>=?2,?1,0)
                         WHERE batch=?3"
                ),
                params![n, place, batch],
            )?;
        }
        tx.execute(
            "UPDATE members SET position=position+? WHERE playlist=? AND position>=?",
            params![n, self.playlist, place],
        )?;
        let mut ids = Vec::with_capacity(n as usize);
        let total = self.extra.seconds.min(n * self.brief.track_seconds);
        for i in 0..n {
            let seconds = total / n + u32::from(i < total % n);
            let bridge = self.brief.bridge(place + i + 1, seconds)?;
            tx.execute(
                "INSERT INTO jobs(recipe,created,number,total,batch,position,playlist)
                VALUES(?,?,?,?,?,?,?)",
                params![
                    serde_json::to_string(&bridge)?,
                    now(),
                    place + i,
                    place + n + 1,
                    batch,
                    position + i64::from(i) + 1,
                    self.playlist
                ],
            )?;
            let id = tx.last_insert_rowid();
            if cloud::model(&self.brief.model).is_some() {
                tx.execute("INSERT INTO cloud_requests(job) VALUES(?)", [id])?;
            }
            ids.push(id);
        }
        tx.execute("UPDATE jobs SET state='queued',stage='',progress=0,error='',started=0,finished=0,position=? WHERE id=?",
            params![position+i64::from(n)+1,self.master])?;
        Ok(ids)
    }
}

impl Library {
    pub fn missing_audio(&self, id: i64) -> Result<Option<Extra>> {
        Ok(Gap::measure(&self.db, id)?.map(|g| g.extra))
    }

    pub fn finish_set(&mut self, id: i64, expected: u32, allow_cloud: bool) -> Result<Vec<i64>> {
        let job = self.job(id)?;
        ensure!(
            job.state == "failed" && job.stage == "shortSet",
            "Choose a mix that needs more audio."
        );
        let extra = self
            .missing_audio(id)?
            .context("No additional tracks are available for this set.")?;
        ensure!(expected == extra.count, "Review the new track count first.");
        let r = Recipe {
            model: extra.model.clone(),
            ..Default::default()
        };
        cloud::authorize(&r, allow_cloud, false)?;
        self.config()?.check(&extra.model)?;
        cloud::preflight(&self.dir, &r)?;
        let tx = self.db.transaction_with_behavior(Immediate)?;
        let gap = Gap::measure(&tx, id)?.context("This set has already changed.")?;
        let current: bool = tx.query_row(
            "SELECT state='failed' AND stage='shortSet' FROM jobs WHERE id=?",
            [id],
            |r| r.get(0),
        )?;
        ensure!(
            current
                && gap.extra.model == extra.model
                && gap.extra.count == expected
                && gap.extra.seconds == extra.seconds,
            "This set has changed. Review the new plan first."
        );
        let ids = gap.insert(&tx, expected)?;
        tx.commit()?;
        Ok(ids)
    }
}
