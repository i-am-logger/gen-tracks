//! Per-playlist speech placements. Ordinary playlists and smart rules
//! retain their existing membership format, including on older releases.
use crate::library::{Library, update_members};
use anyhow::{Result, ensure};
use rusqlite::{Connection, params};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Cue {
    #[serde(default)]
    pub id: i64,
    pub voice: i64,
    pub anchor: i64,
    pub placement: String,
    pub gain: f64,
    pub duck: f64,
}

pub fn read_all(db: &Connection) -> Result<HashMap<i64, Vec<Cue>>> {
    let mut query = db.prepare(
        "SELECT playlist,id,voice,anchor,placement,gain,duck FROM voice_cues ORDER BY id",
    )?;
    let mut rows = query.query([])?;
    let mut out = HashMap::<i64, Vec<Cue>>::new();
    while let Some(row) = rows.next()? {
        out.entry(row.get(0)?).or_default().push(Cue {
            id: row.get(1)?,
            voice: row.get(2)?,
            anchor: row.get(3)?,
            placement: row.get(4)?,
            gain: row.get(5)?,
            duck: row.get(6)?,
        });
    }
    Ok(out)
}
impl Library {
    pub fn save_cue(&self, list: i64, cue: &Cue) -> Result<i64> {
        let Cue {
            id,
            voice,
            anchor,
            placement,
            gain,
            duck,
        } = cue;
        ensure!(
            matches!(placement.as_str(), "intro" | "outro" | "before" | "after")
                && (-36.0..=6.).contains(gain)
                && (0.0..=30.).contains(duck),
            "Choose a valid voice placement and level."
        );
        let tx = self.db.unchecked_transaction()?;
        let song = self.track(*anchor)?;
        let clip = self.track(*voice)?;
        ensure!(
            song.meta.kind.is_empty()
                && !song.meta.trashed
                && song.meta.review != "archive"
                && song.dj.is_none()
                && song.stem.is_none(),
            "Choose an available song for this voice-over."
        );
        ensure!(
            clip.meta.kind == "speech" && !clip.meta.trashed && clip.meta.review != "archive",
            "Choose an available speech recording."
        );
        let member: bool = tx.query_row(
            "SELECT EXISTS(SELECT 1 FROM members WHERE playlist=? AND track=?)",
            params![list, anchor],
            |r| r.get(0),
        )?;
        ensure!(member, "The song is no longer in this playlist.");
        update_members(&tx, list, &[*voice], true)?;
        if matches!(placement.as_str(), "intro" | "outro") {
            let used: f64 = tx.query_row(
                "SELECT coalesce(sum(json_extract(t.document,'$.duration')),0) FROM voice_cues c
                 JOIN tracks t ON t.id=c.voice WHERE c.playlist=? AND c.anchor=? AND c.id!=?
                 AND c.placement IN ('intro','outro')",
                params![list, anchor, id],
                |r| r.get(0),
            )?;
            ensure!(
                used + clip.duration <= song.duration,
                "The voices would overlap or run past this song. Choose Before or After, or use a shorter clip."
            );
        }
        let saved = if *id == 0 {
            tx.execute("INSERT INTO voice_cues(playlist,voice,anchor,placement,gain,duck) VALUES(?,?,?,?,?,?)",
                       params![list,voice,anchor,placement,gain,duck])?;
            tx.last_insert_rowid()
        } else {
            ensure!(
                tx.execute(
                    "UPDATE voice_cues SET voice=?,anchor=?,placement=?,gain=?,duck=?
                                WHERE id=? AND playlist=?",
                    params![voice, anchor, placement, gain, duck, id, list]
                )? == 1,
                "This placement has changed. Reopen Voice-overs."
            );
            *id
        };
        tx.commit()?;
        Ok(saved)
    }
    pub fn remove_cue(&self, list: i64, id: i64) -> Result<()> {
        ensure!(
            self.db.execute(
                "DELETE FROM voice_cues WHERE id=? AND playlist=?",
                params![id, list]
            )? == 1,
            "This placement no longer exists."
        );
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        domain::{Metadata, Track},
        library::Destination,
    };
    use serde_json::json;

    #[test]
    fn placements_belong_to_one_playlist_and_survive_reordering() -> Result<()> {
        let temp = tempfile::tempdir()?;
        let mut lib = Library::open(temp.path())?;
        for (name, kind, duration) in [
            ("First", "", 6.),
            ("Second", "", 10.),
            ("ID", "speech", 2.),
            ("Long", "speech", 5.),
            ("Episode", "show", 31.),
        ] {
            lib.add_track(&Track {
                path: format!("{name}.flac").into(),
                duration,
                meta: Metadata {
                    title: name.into(),
                    kind: kind.into(),
                    ..Default::default()
                },
                ..Default::default()
            })?;
        }
        let list = lib.playlist(None, "A", &[1, 2])?;
        let other = lib.playlist(None, "B", &[2])?;
        let mut cue = Cue {
            id: 0,
            voice: 3,
            anchor: 1,
            placement: "intro".into(),
            gain: -1.5,
            duck: 12.5,
        };
        let intro = lib.save_cue(list, &cue)?;
        cue.placement = "outro".into();
        let outro = lib.save_cue(list, &cue)?;
        assert_ne!(intro, outro);
        assert!(lib.save_cue(other, &cue).is_err());
        cue.anchor = 2;
        lib.save_cue(other, &cue)?;
        lib.save_cue(list, &cue)?;
        lib.move_track(list, 3, Destination::Track(1))?;
        drop(lib);
        let mut lib = Library::open(temp.path())?;
        let lists = lib.playlists()?;
        assert_eq!(lists[0].members, [3, 1, 2]);
        assert_eq!(lists[0].cues.len(), 3);
        assert_eq!(lists[0].cues[0].duck, 12.5);
        assert_eq!(lists[1].cues.len(), 1);
        assert!(lib.remove_cue(other, intro).is_err());
        cue.anchor = 1;
        for invalid in [
            Cue {
                voice: 4,
                ..cue.clone()
            }, // the combined overlays exceed six seconds
            Cue {
                voice: 5,
                ..cue.clone()
            },
            Cue {
                voice: 1,
                ..cue.clone()
            },
            Cue {
                placement: "loop".into(),
                ..cue.clone()
            },
            Cue {
                gain: 7.,
                ..cue.clone()
            },
            Cue {
                duck: -1.,
                ..cue.clone()
            },
            Cue {
                id: 999,
                placement: "after".into(),
                voice: 4,
                ..cue.clone()
            },
        ] {
            assert!(lib.save_cue(list, &invalid).is_err());
        }
        assert_eq!(lib.playlists()?[0].members, [3, 1, 2]);
        cue.placement = "after".into();
        cue.id = intro;
        cue.voice = 4;
        assert_eq!(lib.save_cue(list, &cue)?, intro);
        lib.remove_cue(list, outro)?;
        lib.membership(list, &[1], false)?;
        let first = &lib.playlists()?[0];
        assert_eq!(first.cues.len(), 1);
        assert_eq!(first.cues[0].anchor, 2);
        assert_eq!(first.members, [3, 2, 4]);
        lib.edit(3, &json!({"trashed":true}))?;
        assert!(
            lib.save_cue(
                list,
                &Cue {
                    id: 0,
                    anchor: 2,
                    voice: 3,
                    ..cue
                }
            )
            .is_err()
        );
        lib.forget(&[3])?;
        assert!(lib.playlists()?.iter().all(|list| list.cues.is_empty()));
        assert!(lib.track(4).is_ok());
        Ok(())
    }
}
