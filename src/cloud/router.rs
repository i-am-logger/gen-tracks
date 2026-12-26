//! Explicit text-only OpenRouter requests. No reference audio, existing lyrics,
//! files, titles, library history or local model operation is sent.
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
    client: &mut impl Transport,
    report: &mut Report<'_>,
) -> Result<Value> {
    r.validate()?;
    report("connecting", 0.05)?;
    lib.set("openrouter.model", &r.model)?;
    // A text operation runs outside the audio queue. A hard interruption
    // leaves a failed attempt, never a permanently running generation.
    lib.db.execute(
        "INSERT INTO cloud_usage(job,provider,model,started,requested,reference,state)
        VALUES(0,'openrouter',?,?,0,0,'failed')",
        params![r.model, now()],
    )?;
    let id = lib.db.last_insert_rowid();
    let raw = match client.request(Endpoint::Chat, Some(&r.body()), report) {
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
    let ok = !text.is_empty() && !text.contains('\0') && text.chars().count() <= 12000;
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
    r.validate()?;
    let key = credentials::require(&lib.dir, Provider::Openrouter)?;
    let mut client = Https {
        provider: Provider::Openrouter,
        key: Some(key),
        credits: Default::default(),
    };
    execute(lib, r, &mut client, report)
}

#[cfg(test)]
mod tests {
    use super::*;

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
        let reply = execute(&lib, &r, &mut Mock, &mut |_, _| Ok(()))?;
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
