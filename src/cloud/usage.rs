//! A local meter, never a substitute for the provider invoice. One row per
//! creation attempt. Status calls, result downloads and key tests are free of
//! entries. Keep the rate at submission so later price changes are prospective.
use super::{Model, Provider};
use crate::{
    domain::{Job, now},
    library::Library,
};
use anyhow::Result;
use rusqlite::params;
use serde_json::{Value, json};

// Published per-song rates in USD cents, checked on 2026-12-26.
// https://acemusic.ai/api-docs/pricing/
// https://ai.google.dev/gemini-api/docs/pricing#lyria-4
pub fn list_price(id: &str) -> Option<i64> {
    match id {
        "ace-cloud" => Some(12),
        "ace-cloud-1.1" => Some(15),
        "lyria-4" => Some(10),
        "lyria-3.5" => Some(8),
        "lyria-clip" => Some(4),
        _ => None,
    }
}

pub fn catalog() -> Vec<Value> {
    super::MODELS
        .iter()
        .map(|m| {
            let mut v = json!(m);
            v["priceCents"] = json!(list_price(m.id));
            v
        })
        .collect()
}

pub(super) fn start(lib: &Library, job: &Job, m: &Model, resuming: bool) -> Result<()> {
    if resuming {
        lib.db.execute("UPDATE cloud_usage SET state='running' WHERE id=(SELECT max(id) FROM cloud_usage WHERE job=?)",[job.id])?;
    } else {
        lib.db.execute(
            "INSERT INTO cloud_usage(job,provider,model,started,requested,reference,rate)
            VALUES(?,?,?,?,?,?,?)",
            params![
                job.id,
                m.provider.id(),
                m.id,
                now(),
                job.recipe.seconds,
                job.recipe.reference.is_some(),
                list_price(m.id)
            ],
        )?;
    }
    Ok(())
}

pub(super) fn receipt(
    lib: &Library,
    job: i64,
    price: Option<i64>,
    credits: Option<f64>,
    tokens: Option<i64>,
) -> Result<()> {
    lib.db.execute("UPDATE cloud_usage SET received=1,price=coalesce(?1,price),credits=coalesce(?2,credits),tokens=coalesce(?3,tokens)
        WHERE id=(SELECT max(id) FROM cloud_usage WHERE job=?4)",params![price,credits,tokens,job])?;
    Ok(())
}

pub(super) fn price(v: &Value) -> Option<i64> {
    v.as_f64()
        .or_else(|| v.as_str()?.parse().ok())
        .filter(|x| (0.0..=10000.).contains(x))
        .map(|n| (n * 100.).round() as i64)
}

// Only these numeric fields leave the account check. Never pass the user's
// email, identity, key preview or any other account details to the frontend.
pub(super) fn quota(p: Provider, data: &Value) -> Value {
    if p == Provider::Openrouter {
        let d = &data["data"];
        return json!({"used":d["usage"].as_f64(),"monthly":d["usage_monthly"].as_f64(),"daily":d["usage_daily"].as_f64(),"limit":d["limit"].as_f64(),"remaining":d["limit_remaining"].as_f64()});
    }
    if p == Provider::Elevenlabs
        && let (Some(used), Some(limit)) = (
            data["character_count"].as_u64(),
            data["character_limit"].as_u64(),
        )
    {
        return json!({"used":used,"limit":limit,"reset":data["next_character_count_reset_unix"].as_u64()});
    }
    Value::Null
}

pub fn summary(lib: &Library, since: i64) -> Result<Value> {
    let mut stmt=lib.db.prepare(
        "SELECT provider,model,count(*),sum(state='complete'),sum(state='failed'),sum(state='canceled'),
            sum(state='running'),sum(requested),sum(duration),sum(reference),
            sum(price),count(price),sum(CASE WHEN received AND price IS NULL THEN rate END),
            count(CASE WHEN received AND price IS NULL THEN rate END),
            sum(credits),count(credits),sum(tokens),count(tokens),sum(received),sum(prompt_tokens),sum(completion_tokens)
         FROM cloud_usage WHERE started>=? GROUP BY provider,model ORDER BY count(*) DESC,model")?;
    let rows = stmt
        .query_map([since.max(0)], |r| {
            let int = |i: usize| r.get::<_, i64>(i);
            Ok(json!({
                "provider":r.get::<_,String>(0)?,"model":r.get::<_,String>(1)?,
                "requests":int(2)?,"completed":int(3)?,"failed":int(4)?,"canceled":int(5)?,
                "active":int(6)?,"requested":int(7)?,"seconds":r.get::<_,f64>(8)?,
                "references":int(9)?,
                "reportedCents":r.get::<_,Option<f64>>(10)?,"priced":int(11)?,
                "estimatedCents":r.get::<_,Option<i64>>(12)?,"estimated":int(13)?,
                "credits":r.get::<_,Option<f64>>(14)?,"creditCount":int(15)?,
                "tokens":r.get::<_,Option<i64>>(16)?,"tokenCount":int(17)?,"received":int(18)?,
                "inputTokens":r.get::<_,Option<i64>>(19)?,"outputTokens":r.get::<_,Option<i64>>(20)?
            }))
        })?
        .collect::<rusqlite::Result<Vec<_>>>()?;
    Ok(json!({"since":since,"models":rows}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn provider_figures_are_limited_and_separate() {
        assert_eq!(price(&json!("0.12")), Some(12));
        assert_eq!(price(&json!(0.15)), Some(15));
        assert_eq!(price(&json!(0)), Some(0));
        assert!(price(&json!("NaN")).is_none());
        let account = json!({"character_count":2300,"character_limit":5000,"email":"private","api_key":"private"});
        assert!(quota(Provider::Lyria, &account).is_null());
        let out = quota(Provider::Elevenlabs, &account);
        assert_eq!(out["used"], 2300);
        assert!(!out.to_string().contains("private"));
    }
}
