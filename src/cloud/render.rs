use super::{
    Model, Provider, credentials, hermes,
    http::{Endpoint, Https, Transport, valid_id},
    model, requests, usage,
};
use crate::{
    audio,
    domain::{Job, Recipe},
    engine::Report,
    library::Library,
};
use anyhow::{Context, Result, bail, ensure};
use rusqlite::params;
use serde_json::{Value, json};
use std::{
    fs,
    os::unix::fs::MetadataExt,
    path::Path,
    process::Command,
    time::{Duration, Instant},
};

pub fn reference_stamp(r: &Recipe) -> Result<String> {
    let Some(reference) = &r.reference else {
        return Ok(String::new());
    };
    let m = fs::metadata(&reference.path).context("Choose the reference file again.")?;
    ensure!(m.is_file(), "Choose a regular audio file.");
    Ok(format!(
        "{}-{}-{}-{}-{}-{}-{}",
        m.dev(),
        m.ino(),
        m.len(),
        m.mtime(),
        m.mtime_nsec(),
        m.ctime(),
        m.ctime_nsec()
    ))
}

fn clip(r: &Recipe, stamp: &str, dir: &Path) -> Result<Option<Vec<u8>>> {
    let Some(reference) = &r.reference else {
        return Ok(None);
    };
    const CHANGED: &str =
        "The reference changed after confirmation. Select it again before uploading.";
    ensure!(reference_stamp(r)? == stamp, "{CHANGED}");
    let track = audio::check_reference(reference)?;
    ensure!(
        track.duration >= 3.0,
        "Lyria needs at least three seconds of instrumental audio."
    );
    // Only a style excerpt. Do not transmit the filename, tags, artwork,
    // full length or any other part of the original recording.
    let wav = dir.join("style.wav");
    let output = Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-v",
            "error",
            "-protocol_whitelist",
            "file,pipe",
            "-ss",
        ])
        .arg(reference.offset.unwrap_or(0).to_string())
        .arg("-i")
        .arg(&track.path)
        .args([
            "-t",
            "30",
            "-map",
            "0:a:0",
            "-map_metadata",
            "-1",
            "-map_chapters",
            "-1",
            "-vn",
            "-ac",
            "2",
            "-ar",
            "48000",
            "-c:a",
            "pcm_s16le",
        ])
        .arg(&wav)
        .output()?;
    ensure!(
        output.status.success(),
        "Could not prepare the instrumental reference."
    );
    ensure!(reference_stamp(r)? == stamp, "{CHANGED}");
    let bytes = fs::read(wav)?;
    ensure!(
        (576_000..=5_761_024).contains(&bytes.len()),
        "Choose a playable instrumental reference of at least three seconds."
    );
    Ok(Some(bytes))
}

fn encode(bytes: &[u8], output: &Path) -> Result<()> {
    ensure!(bytes.len() > 64, "The provider returned no playable audio.");
    let raw = output.with_extension("download");
    fs::write(&raw, bytes)?;
    let status = Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-v",
            "error",
            "-xerror",
            "-protocol_whitelist",
            "file",
            "-format_whitelist",
            "flac,wav,mp3",
            "-i",
        ])
        .arg(&raw)
        .args([
            "-map",
            "0:a:0",
            "-map_metadata",
            "-1",
            "-map_chapters",
            "-1",
            "-vn",
            "-t",
            "660",
            "-ac",
            "2",
            "-c:a",
            "flac",
        ])
        .arg(output)
        .output()?;
    ensure!(
        status.status.success(),
        "The provider did not return a valid WAV, FLAC or MP3 file."
    );
    Ok(())
}

fn response(bytes: Vec<u8>) -> Result<Value> {
    serde_json::from_slice(&bytes)
        .ok()
        .context("Invalid cloud response. Check the provider's history before trying again.")
}

struct Request<'a> {
    lib: &'a Library,
    job: &'a Job,
    nonce: String,
    ids: Vec<String>,
    stamp: String,
}

impl<'a> Request<'a> {
    fn load(lib: &'a Library, job: &'a Job) -> Result<Self> {
        let (nonce, remote, stamp): (String, String, String) = lib
            .db
            .query_row(
                "SELECT nonce,remote,reference_stamp FROM cloud_requests WHERE job=?",
                [job.id],
                |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)),
            )
            .context("Cloud request record missing. Confirm a new batch.")?;
        let ids: Vec<String> = serde_json::from_str(&remote)?;
        ensure!(
            valid_id(&nonce) && ids.len() <= 8 && ids.iter().all(|s| valid_id(s)),
            "Invalid cloud request record."
        );
        ensure!(
            ids.is_empty()
                || model(&job.recipe.model).is_some_and(|m| matches!(
                    m.provider,
                    Provider::Ace | Provider::Hermes | Provider::Lyria
                )),
            "This model cannot recover a saved cloud result."
        );
        // A provider download only needs the saved ID. The source clip may
        // have moved since the original, already authorized submission.
        if !ids.is_empty() && job.recipe.reference.is_some() {
            ensure!(
                job.recipe.model == "lyria-4",
                "Invalid cloud reference record."
            );
            let mut download = job.recipe.clone();
            download.reference = None;
            download.validate()?;
        } else {
            job.recipe.validate()?;
        }
        Ok(Self {
            lib,
            job,
            nonce,
            ids,
            stamp,
        })
    }
    fn save(&self, ids: &[String]) -> Result<()> {
        ensure!(
            ids.len() <= 8 && ids.iter().all(|s| valid_id(s)),
            "Invalid cloud result identifier."
        );
        // A fresh nonce is only needed if the provider confirmed a final
        // failure. All interrupted ACE retries retain the original nonce.
        let changed=self.lib.db.execute(
            "UPDATE cloud_requests SET remote=?1,nonce=CASE WHEN ?1='[]' THEN lower(hex(randomblob(16))) ELSE nonce END WHERE job=?2",
            params![serde_json::to_string(ids)?,self.job.id])?;
        ensure!(
            changed == 1,
            "Unable to save cloud progress. Check the provider's history before retrying."
        );
        Ok(())
    }
    fn ace(
        &self,
        http: &mut impl Transport,
        body: &Value,
        report: &mut Report<'_>,
    ) -> Result<Vec<u8>> {
        let id = if let Some(s) = self.ids.first() {
            s.clone()
        } else {
            let posted =
                response(http.request(Endpoint::AceStart(&self.nonce), Some(body), report)?)?;
            let id = posted["task_id"]
                .as_str()
                .filter(|s| valid_id(s))
                .context("ACE returned no task ID. Check your account before retrying.")?
                .to_owned();
            self.save(std::slice::from_ref(&id))?;
            id
        };
        let start = Instant::now();
        let mut errors = 0;
        loop {
            ensure!(
                start.elapsed() < Duration::from_secs(1200),
                "ACE Music is still rendering. Retry to check the same task."
            );
            report("cloudRender", 0.32)?;
            http.wait(5, report)?;
            let task = match http.request(Endpoint::AceTask(&id), None, report) {
                Ok(data) => {
                    errors = 0;
                    response(data)?
                }
                Err(e) => {
                    report("", 0.)?;
                    errors += 1;
                    if errors >= 3 {
                        return Err(e);
                    }
                    http.wait(5 * errors, report)?;
                    continue;
                }
            };
            ensure!(
                task["task_id"].as_str().is_none_or(|actual| actual == id),
                "The ACE task ID did not match the request."
            );
            match task["status"].as_str() {
                Some("queued" | "running" | "streaming") => continue,
                Some("failed") => {
                    self.save(&[])?;
                    bail!("ACE Cloud could not render this song. Check the request and credits.")
                }
                Some("succeeded") => {
                    usage::receipt(
                        self.lib,
                        self.job.id,
                        usage::price(&task["price_usd"])
                            .or_else(|| usage::price(&task["result"]["price_usd"])),
                        None,
                        None,
                    )?;
                    let song = &task["result"]["songs"][0];
                    report("download", 0.72)?;
                    let mut last = None;
                    for url in ["flac_url", "wav_url", "audio_url"]
                        .iter()
                        .filter_map(|k| song[k].as_str())
                        .filter(|s| !s.is_empty())
                    {
                        report("", 0.)?;
                        match http.request(Endpoint::Audio(url), None, report) {
                            Ok(data) if data.len() > 64 => return Ok(data),
                            Err(e) => last = Some(e),
                            _ => {}
                        }
                    }
                    if let Some(e) = last {
                        return Err(e);
                    }
                    bail!("ACE returned no audio. Retry to look up the same task.");
                }
                _ => bail!("Unrecognized ACE task state. Retry to check the same task."),
            }
        }
    }

    fn google(
        &self,
        http: &mut impl Transport,
        body: &Value,
        report: &mut Report<'_>,
    ) -> Result<Vec<u8>> {
        let mut id = self.ids.first().cloned();
        let mut data = response(http.request(
            Endpoint::Google(id.as_deref()),
            id.is_none().then_some(body),
            report,
        )?)?;
        // Most interactions are synchronous. Save the receipt before any
        // further network or decode step so delayed responses remain resumable.
        if let Some(s) = data["id"].as_str().filter(|s| valid_id(s)) {
            ensure!(
                id.as_deref().is_none_or(|expected| s == expected),
                "The provider returned a different interaction ID."
            );
            id = Some(s.to_owned());
            self.save(&[s.to_owned()])?;
        }
        let started = Instant::now();
        while matches!(
            data["status"].as_str(),
            Some("in_progress" | "queued" | "processing" | "pending")
        ) {
            let saved = id.as_deref().context(
                "Lyria is still generating. Check your provider history before retrying.",
            )?;
            ensure!(
                started.elapsed() < Duration::from_secs(900),
                "Lyria is still working. Retry to check the same interaction."
            );
            report("cloudRender", 0.32)?;
            http.wait(5, report)?;
            data = response(http.request(Endpoint::Google(Some(saved)), None, report)?)?;
            ensure!(
                data["id"].as_str().is_none_or(|actual| actual == saved),
                "The interaction ID did not match the request."
            );
        }
        if matches!(
            data["status"].as_str(),
            Some("failed" | "cancelled" | "canceled")
        ) {
            self.save(&[])?;
            bail!(
                "Lyria could not finish this request. Check your prompt and any instrumental reference."
            )
        }
        let audio = requests::lyria_audio(&data)?;
        let tokens = data["usage"]["total_tokens"].as_i64().filter(|n| *n >= 0);
        usage::receipt(self.lib, self.job.id, None, None, tokens)?;
        report("download", 0.8)?;
        Ok(audio)
    }

    fn render(
        &self,
        m: &Model,
        http: &mut impl Transport,
        output: &Path,
        report: &mut Report<'_>,
    ) -> Result<()> {
        let r = &self.job.recipe;
        let reference = if r.reference.is_some() && self.ids.is_empty() {
            ensure!(m.reference, "This model cannot use a reference.");
            report("reference", 0.06)?;
            clip(
                r,
                &self.stamp,
                output.parent().context("Missing render folder.")?,
            )?
        } else {
            None
        };
        let body = requests::body(m, r, reference.as_deref());
        drop(reference);
        report("cloudRender", 0.16)?;
        if m.provider != Provider::Hermes || !self.ids.is_empty() {
            usage::start(self.lib, self.job, m, !self.ids.is_empty())?;
        }
        let bytes = match m.provider {
            Provider::Openrouter => bail!("OpenRouter is a writing assistant."),
            Provider::Ace => self.ace(http, &body, report)?,
            Provider::Lyria => self.google(http, &body, report)?,
            Provider::Elevenlabs => http.request(Endpoint::Eleven, Some(&body), report)?,
            Provider::Hermes => {
                let url = hermes::run(
                    &json!({"ids":self.ids,"params":body}),
                    report,
                    &mut |ids| self.save(ids),
                    &mut || usage::start(self.lib, self.job, m, false),
                )?;
                usage::receipt(self.lib, self.job.id, None, None, None)?;
                report("download", 0.72)?;
                http.request(Endpoint::Audio(&url), None, report)?
            }
        };
        if m.provider == Provider::Elevenlabs {
            usage::receipt(self.lib, self.job.id, None, http.credits(), None)?;
        }
        report("encoding", 0.94)?;
        encode(&bytes, output)
    }
}

pub fn generate(lib: &Library, job: &Job, output: &Path, report: &mut Report<'_>) -> Result<Value> {
    let m = model(&job.recipe.model).context("Unknown cloud model.")?;
    let request = Request::load(lib, job)?;
    report("connecting", 0.02)?;
    let key = if m.provider == Provider::Hermes {
        None
    } else {
        Some(credentials::require(&lib.dir, m.provider)?)
    };
    let mut http = Https {
        provider: m.provider,
        key,
        credits: Default::default(),
    };
    request.render(m, &mut http, output, report)?;
    Ok(Value::Null)
}

#[cfg(test)]
#[path = "render_tests.rs"]
mod tests;
