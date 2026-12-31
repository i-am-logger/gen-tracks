//! Explicit text-only OpenRouter requests. Title suggestions can include lyric
//! excerpts from selected songs. Audio and local files stay on the device.
use super::{
    Provider, credentials,
    http::{Endpoint, Https, Transport},
};
use crate::{domain::now, engine::Report, library::Library};
use anyhow::{Context, Result, ensure};
use rusqlite::params;
use serde::Deserialize;
use serde_json::{Value, json};
use std::collections::BTreeSet;

// A text attempt is independent of the audio queue. Keep its receipt until
// the final status and cost are recorded, even if another process clears logs.
pub fn text_receipts(lib: &Library, clearing: bool) -> Result<std::fs::File> {
    let file = std::fs::File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(lib.dir.join("text-usage.lock"))?;
    if clearing {
        file.try_lock()
            .context("Wait for the current OpenRouter request to finish before clearing usage.")?;
    } else {
        file.lock_shared()?;
    }
    Ok(file)
}

#[derive(Debug, Deserialize)]
pub struct Writing {
    pub model: String,
    pub prompt: String,
    pub draft: bool,
    pub language: String,
    pub allow_cloud: bool,
}

fn valid(id: &str) -> bool {
    id.len() <= 150
        && id
            .split_once('/')
            .is_some_and(|(p, m)| !p.is_empty() && !m.is_empty() && !m.contains('/'))
        && !id.contains("..")
        && !id.contains("sk-or-")
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"/-._:+".contains(&b))
}

fn number(v: &Value) -> Option<f64> {
    v.as_f64()
        .or_else(|| v.as_str()?.parse().ok())
        .filter(|x| (0.0..=1e6).contains(x))
}

fn catalog(data: &Value) -> Result<Value> {
    let mut rows = vec![];
    let mut seen = BTreeSet::new();
    for m in data["data"]
        .as_array()
        .context("OpenRouter returned no model list.")?
    {
        let Some(id) = m["id"].as_str().filter(|id| valid(id)) else {
            continue;
        };
        let modalities = &m["architecture"];
        if !["input_modalities", "output_modalities"].iter().all(|k| {
            modalities[k]
                .as_array()
                .is_some_and(|a| a.iter().any(|v| v == "text"))
        }) || !seen.insert(id)
        {
            continue;
        }
        let costs = &m["pricing"];
        let input = number(&costs["prompt"]).map(|v| v * 1e6);
        let output = number(&costs["completion"]).map(|v| v * 1e6);
        let free = input == Some(0.)
            && output == Some(0.)
            && costs
                .get("request")
                .is_none_or(|value| number(value) == Some(0.));
        rows.push(json!({"id":id,"name":m["name"].as_str().unwrap_or(id).chars().take(120).collect::<String>(),
            "input":input,"output":output,"free":free}));
    }
    ensure!(!rows.is_empty(), "No text models were found.");
    Ok(Value::Array(rows))
}

pub fn models() -> Result<Value> {
    let mut client = Https {
        provider: Provider::Openrouter,
        key: None,
        credits: Default::default(),
    };
    let data = client.request(Endpoint::RouterModels, None, &mut |_, _| Ok(()))?;
    catalog(
        &serde_json::from_slice(&data)
            .ok()
            .context("Could not read the OpenRouter model list.")?,
    )
}

impl Writing {
    fn validate(&self) -> Result<()> {
        ensure!(
            self.allow_cloud,
            "Sending to OpenRouter needs explicit confirmation."
        );
        ensure!(
            valid(&self.model),
            "Choose an OpenRouter model ID such as openrouter/free."
        );
        ensure!(
            !self.prompt.trim().is_empty()
                && self.prompt.chars().count() <= 2000
                && !self.prompt.contains('\0'),
            "Describe your idea in 1 to 2,000 characters."
        );
        ensure!(
            self.language.len() <= 16
                && self
                    .language
                    .chars()
                    .all(|c| c.is_ascii_alphabetic() || c == '-'),
            "Invalid vocal language."
        );
        Ok(())
    }
    fn body(&self) -> Value {
        let instruction = if self.draft {
            format!(
                "Write an original song lyric in the language with code {} based on the user's idea. Use concise [Verse], [Chorus] and [Bridge] sections with line breaks. Return only new lyrics, under 3600 characters, with no commentary, no Markdown fencing and no quotations of existing songs.",
                self.language
            )
        } else {
            "Rewrite the user's idea as one vivid music-generation prompt of at most 430 characters. Preserve the intent, tempo, key, mood and vocal preference if supplied. Add specific instruments, texture, arrangement and production detail. Describe musical qualities in original language without named performers, existing song titles, quotations or lyrics. Reply only with the prompt in the user's language.".to_string()
        };
        json!({"model":self.model,"messages":[{"role":"system","content":instruction},{"role":"user","content":self.prompt.trim()}],
            "modalities":["text"],"stream":false,"max_tokens":if self.draft{1800}else{640}})
    }
}

fn execute(
    lib: &Library,
    r: &Writing,
    body: &Value,
    client: &mut impl Transport,
    report: &mut Report<'_>,
) -> Result<Value> {
    execute_tracked(lib, r, body, client, report, true)
}

fn execute_tracked(
    lib: &Library,
    r: &Writing,
    body: &Value,
    client: &mut impl Transport,
    report: &mut Report<'_>,
    remember_writer: bool,
) -> Result<Value> {
    r.validate()?;
    report("connecting", 0.05)?;
    let _guard = text_receipts(lib, false)?;
    if remember_writer {
        lib.set("openrouter.model", &r.model)?;
    }
    // A text operation runs outside the audio queue. A hard interruption
    // leaves a failed attempt, never a permanently running generation.
    lib.db.execute(
        "INSERT INTO cloud_usage(job,provider,model,started,requested,reference,state)
        VALUES(0,'openrouter',?,?,0,0,'failed')",
        params![r.model, now()],
    )?;
    let id = lib.db.last_insert_rowid();
    let raw = match client.request(Endpoint::Chat, Some(body), report) {
        Ok(data) => data,
        Err(e) => {
            if report("", 0.).is_err() {
                lib.db
                    .execute("UPDATE cloud_usage SET state='canceled' WHERE id=?", [id])?;
            }
            return Err(e);
        }
    };
    let reply: Value = serde_json::from_slice(&raw)
        .ok()
        .context("OpenRouter sent an unreadable response.")?;
    let model = reply["model"]
        .as_str()
        .filter(|s| valid(s))
        .unwrap_or(&r.model);
    let cost = number(&reply["usage"]["cost"]);
    let token_count = |key: &str| {
        reply["usage"][key]
            .as_i64()
            .filter(|n| (0..=1_000_000_000).contains(n))
    };
    let input = token_count("prompt_tokens");
    let output = token_count("completion_tokens");
    let tokens = token_count("total_tokens").or_else(|| Some(input? + output?));
    let text = reply["choices"][0]["message"]["content"]
        .as_str()
        .unwrap_or("")
        .trim();
    let limit = if body["max_tokens"].as_u64().unwrap_or_default() > 2000 {
        60_000
    } else {
        12_000
    };
    let ok = !text.is_empty() && !text.contains('\0') && text.chars().count() <= limit;
    lib.db.execute(
        "UPDATE cloud_usage SET model=?,state=?,price=?,tokens=?,prompt_tokens=?,completion_tokens=?,received=? WHERE id=?",
        params![
            model,
            if ok { "complete" } else { "failed" },
            cost.map(|n| n * 100.),
            tokens,
            input,output,
            ok,
            id
        ],
    )?;
    ensure!(
        ok,
        "OpenRouter returned no usable text. Try a different text model or shorter prompt."
    );
    Ok(
        json!({"caption":if r.draft{""}else{text},"lyrics":if r.draft{text}else{""},"model":model,
        "tokens":tokens,"inputTokens":input,"outputTokens":output,"cost":cost,"bpm":0,"key":""}),
    )
}

pub fn write(lib: &Library, r: &Writing, report: &mut Report<'_>) -> Result<Value> {
    send(lib, r, &r.body(), report, true)
}

// Studio remembers the prompt writer separately from titles and lyrics.
// Only the curated messages reach the provider, never the Studio recipe.
pub(crate) fn enhance(
    lib: &Library,
    r: &Writing,
    messages: &Value,
    report: &mut Report<'_>,
) -> Result<Value> {
    let body = json!({"model":r.model,"messages":messages,"modalities":["text"],"stream":false,"max_tokens":768});
    send(lib, r, &body, report, false)
}

pub(crate) fn batch(
    lib: &Library,
    r: &Writing,
    messages: &Value,
    tokens: usize,
    report: &mut Report<'_>,
) -> Result<String> {
    let body = json!({"model":r.model,"messages":messages,"modalities":["text"],"stream":false,"max_tokens":tokens});
    let reply = send(lib, r, &body, report, false)?;
    Ok(reply["caption"].as_str().unwrap_or_default().to_owned())
}

fn send(
    lib: &Library,
    r: &Writing,
    body: &Value,
    report: &mut Report<'_>,
    remember: bool,
) -> Result<Value> {
    r.validate()?;
    let key = credentials::require(&lib.dir, Provider::Openrouter)?;
    let mut client = Https {
        provider: Provider::Openrouter,
        key: Some(key),
        credits: Default::default(),
    };
    execute_tracked(lib, r, body, &mut client, report, remember)
}

fn set_request(plan: &crate::dj::Plan, model: &str, allow_cloud: bool) -> Result<(Writing, Value)> {
    let b = &plan.brief;
    let count = plan.parts.len();
    let sections = |name: &str| plan.parts.iter().filter(|p| p.section == name).count();
    // Whitelist the creative text explicitly. Never serialize the whole
    // brief, library titles, saved tuning or local seeds into a request.
    let prompt = json!({"direction":b.prompt,"intro":b.intro,"middle":b.middle,"ending":b.ending,
    "genre":b.genre,"bpm":b.bpm,"length_minutes":b.minutes,"counts":{
        "intro":sections("intro"),"middle":sections("middle"),"ending":sections("ending")
    }})
    .to_string();
    let request = Writing {
        model: model.to_owned(),
        prompt,
        draft: false,
        language: "en".into(),
        allow_cloud,
    };
    request.validate()?;
    let mut body = request.body();
    body["messages"][0]["content"] = json!(format!(
        "Design exactly {count} original instrumental tracks for a continuous DJ set. Honor each section's track count and direction in order. Give every track a distinctive short title and one vivid arrangement idea in at most 100 characters. Connect successive textures and build a coherent arc. Leave timing, keys and tempo to the mixer. No artists, existing titles, quotations or lyrics. Reply only with a JSON array in the user's language. Each object must have exactly two string fields, title and arrangement."
    ));
    body["max_tokens"] = json!(count * 65 + 128);
    Ok((request, body))
}

fn apply_ideas(mut plan: crate::dj::Plan, text: &str) -> Result<crate::dj::Plan> {
    let raw = text
        .trim()
        .trim_start_matches("```json")
        .trim_matches('`')
        .trim();
    let edits: Vec<crate::dj::Idea> = serde_json::from_str(raw).ok().context(
        "The writer did not return a usable track list. Your original plan is unchanged.",
    )?;
    ensure!(
        edits.len() == plan.parts.len(),
        "The writer returned {} tracks. This plan needs {}.",
        edits.len(),
        plan.parts.len()
    );
    let mut titles = BTreeSet::new();
    ensure!(
        edits
            .iter()
            .all(|e| titles.insert(e.title.trim().to_lowercase())),
        "The writer returned duplicate titles."
    );
    plan.brief.ideas = edits.into_iter().map(Some).collect();
    plan.brief.plan()
}

fn title_request(
    model: &str,
    sources: &[crate::titles::Source],
    consent: bool,
) -> Result<(Writing, Value)> {
    let request = Writing {
        model: model.into(),
        prompt: "Track titles".into(),
        language: String::new(),
        draft: false,
        allow_cloud: consent,
    };
    request.validate()?;
    // Use just the creative text. Never send audio, paths, seeds, account
    // data, the existing names, or local runtime configuration.
    let job = crate::titles::writer_job(model, sources);
    let body = json!({"model":model,"messages":job["messages"],"max_tokens":job["max_tokens"],
        "stream":false,"modalities":["text"]});
    Ok((request, body))
}

pub fn titles(
    lib: &Library,
    model: &str,
    sources: &[crate::titles::Source],
    consent: bool,
    report: &mut Report<'_>,
) -> Result<Vec<String>> {
    let (request, body) = title_request(model, sources, consent)?;
    let mut client = Https {
        provider: Provider::Openrouter,
        key: Some(credentials::require(&lib.dir, Provider::Openrouter)?),
        credits: Default::default(),
    };
    let value = execute_tracked(lib, &request, &body, &mut client, report, false)?;
    crate::titles::parse_titles(value["caption"].as_str().unwrap_or_default())
}

pub fn podcast(
    lib: &Library,
    model: &str,
    messages: &Value,
    tokens: u32,
    consent: bool,
    report: &mut Report<'_>,
) -> Result<Value> {
    let request = Writing {
        model: model.into(),
        prompt: "Podcast script".into(),
        draft: false,
        language: "".into(),
        allow_cloud: consent,
    };
    request.validate()?;
    let mut client = Https {
        provider: Provider::Openrouter,
        key: Some(credentials::require(&lib.dir, Provider::Openrouter)?),
        credits: Default::default(),
    };
    let body = json!({"model":model,"messages":messages,"modalities":["text"],"stream":false,"max_tokens":tokens});
    execute(lib, &request, &body, &mut client, report)
}

pub fn arrange(
    lib: &Library,
    plan: crate::dj::Plan,
    model: &str,
    allow_cloud: bool,
    report: &mut Report<'_>,
) -> Result<Value> {
    let (request, body) = set_request(&plan, model, allow_cloud)?;
    let mut client = Https {
        provider: Provider::Openrouter,
        key: Some(credentials::require(&lib.dir, Provider::Openrouter)?),
        credits: Default::default(),
    };
    let mut reply = execute(lib, &request, &body, &mut client, report)?;
    let proposed = apply_ideas(plan, reply["caption"].as_str().unwrap_or_default())?;
    reply["caption"] = Value::Null;
    reply["plan"] = json!(proposed);
    Ok(reply)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn titles_are_opt_in_text_only_and_leave_the_prompt_model_unchanged() -> Result<()> {
        struct TitleMock;
        impl Transport for TitleMock {
            fn request(
                &mut self,
                endpoint: Endpoint<'_>,
                body: Option<&Value>,
                _: &mut Report<'_>,
            ) -> Result<Vec<u8>> {
                assert!(matches!(endpoint, Endpoint::Chat));
                let body = body.unwrap();
                assert_eq!(body["modalities"], json!(["text"]));
                assert_eq!(body["model"], "provider/text");
                assert_eq!(body["stream"], false);
                assert_eq!(body.as_object().unwrap().len(), 5);
                let user = body["messages"][1]["content"].as_str().unwrap();
                assert!(user.contains("ferry") && user.contains("Jazz"));
                assert!(!user.contains("private title") && !user.contains("2050064"));
                Ok(serde_json::to_vec(
                    &json!({"model":"provider/text","choices":[{
                    "message":{"content":json!({"titles":["Port of Call","Across the River"]}).to_string()}
                }],"usage":{"cost":0.000042,"prompt_tokens":100,"completion_tokens":15}}),
                )?)
            }
        }
        let root = tempfile::tempdir()?;
        let lib = Library::open(root.path())?;
        lib.set("openrouter.model", &"prior/model")?;
        let song = crate::domain::Recipe {
            prompt: "Sunset ferry".into(),
            genre: "Jazz".into(),
            title: "private title".into(),
            seed: Some(2050064),
            ..Default::default()
        };
        let sources = vec![crate::titles::Source::song(&song); 2];
        assert!(title_request("provider/text", &sources, false).is_err());
        assert!(title_request("https://example.org", &sources, true).is_err());
        let (request, body) = title_request("provider/text", &sources, true)?;
        let reply = execute_tracked(
            &lib,
            &request,
            &body,
            &mut TitleMock,
            &mut |_, _| Ok(()),
            false,
        )?;
        assert_eq!(
            crate::titles::parse_titles(reply["caption"].as_str().unwrap())?,
            ["Port of Call", "Across the River"]
        );
        assert_eq!(
            lib.get::<String>("openrouter.model")?.as_deref(),
            Some("prior/model")
        );
        let summary = super::super::usage::summary(&lib, 0)?;
        let row = &summary["models"][0];
        assert_eq!(row["tokens"], 115);
        assert_eq!(row["requests"], 1);
        assert_eq!(row["model"], "provider/text");
        assert!((row["reportedCents"].as_f64().unwrap() - 0.0042).abs() < 1e-10);
        assert!(!summary.to_string().contains("ferry"));
        Ok(())
    }

    struct Mock;
    impl Transport for Mock {
        fn request(
            &mut self,
            endpoint: Endpoint<'_>,
            body: Option<&Value>,
            _: &mut Report<'_>,
        ) -> Result<Vec<u8>> {
            assert!(matches!(endpoint, Endpoint::Chat));
            let b = body.unwrap();
            assert_eq!(b["modalities"], json!(["text"]));
            assert_eq!(b["messages"][1]["content"], "A secret idea");
            Ok(serde_json::to_vec(
                &json!({"model":"provider/text","choices":[{"message":{"content":"A new idea"}}],
                "usage":{"cost":0.000013,"total_tokens":119,"prompt_tokens":80,"completion_tokens":39}}),
            )?)
        }
    }
    #[test]
    fn text_only_and_subcent_receipts() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let lib = Library::open(dir.path())?;
        let mut r = Writing {
            model: "openrouter/free".into(),
            prompt: "A secret idea".into(),
            draft: false,
            language: "en".into(),
            allow_cloud: false,
        };
        assert!(r.validate().is_err());
        r.allow_cloud = true;
        let reply = execute(&lib, &r, &r.body(), &mut Mock, &mut |_, _| Ok(()))?;
        assert_eq!(reply["caption"], "A new idea");
        let summary = super::super::usage::summary(&lib, 0)?;
        let row = &summary["models"][0];
        assert_eq!(row["tokens"], 119);
        assert_eq!(row["inputTokens"], 80);
        assert_eq!(row["outputTokens"], 39);
        assert_eq!(row["requests"], 1);
        assert_eq!(row["model"], "provider/text");
        assert!((row["reportedCents"].as_f64().unwrap() - 0.0013).abs() < 1e-10);
        assert!(!summary.to_string().contains("secret"));
        Ok(())
    }

    #[test]
    fn set_writer_is_limited_to_text_and_cannot_replan_audio() -> Result<()> {
        let brief = crate::dj::Brief {
            prompt: "2 minutes of deep house".into(),
            title: "private title".into(),
            seed: Some(2050064),
            intro: "soft waves".into(),
            ..Default::default()
        };
        let plan = brief.plan()?;
        assert!(set_request(&plan, "openrouter/free", false).is_err());
        let (_, body) = set_request(&plan, "openrouter/free", true)?;
        let raw = body.to_string();
        assert!(
            raw.contains("soft waves")
                && !raw.contains("private title")
                && !raw.contains("2050064")
        );
        let before = plan
            .parts
            .iter()
            .map(|p| (p.start, p.recipe.seed, p.recipe.seconds))
            .collect::<Vec<_>>();
        let mut ideas = json!([
            {"title":"Haze","arrangement":"muted bass"},
            {"title":"Shore","arrangement":"bell ostinato"},
            {"title":"Haven","arrangement":"soft stabs"}
        ]);
        assert!(apply_ideas(plan.clone(), "[]").is_err());
        ideas[1]["model"] = json!("other");
        assert!(apply_ideas(plan.clone(), &ideas.to_string()).is_err());
        ideas[1].as_object_mut().unwrap().remove("model");
        let after = apply_ideas(plan, &ideas.to_string())?;
        assert_eq!(
            before,
            after
                .parts
                .iter()
                .map(|p| (p.start, p.recipe.seed, p.recipe.seconds))
                .collect::<Vec<_>>()
        );
        assert_eq!(after.parts[1].recipe.title, "Shore");
        assert!(after.parts[1].recipe.prompt.contains("bell ostinato"));
        assert_eq!(after.brief.genre, "Deep House");
        Ok(())
    }

    #[test]
    fn public_list_only_contains_text_models() -> Result<()> {
        let v = json!({"data":[{"id":"test/text","architecture":{"input_modalities":["text"],"output_modalities":["text"]},
            "pricing":{"prompt":"0.0000003","completion":"0.0000025"}},
            {"id":"test/image","architecture":{"input_modalities":["text"],"output_modalities":["image"]}}]});
        let rows = catalog(&v)?;
        assert_eq!(rows.as_array().unwrap().len(), 1);
        assert_eq!(rows[0]["output"], 2.5);
        let mut rates = v.clone();
        rates["data"][0]["pricing"] = json!({"prompt":"0","completion":"0","request":"-1"});
        assert_eq!(catalog(&rates)?[0]["free"], false);
        rates["data"][0]["pricing"]["request"] = json!("0");
        assert_eq!(catalog(&rates)?[0]["free"], true);
        assert!(!valid("user/../abc"));
        assert!(!valid("sk-or-v1-fake"));
        Ok(())
    }
}
