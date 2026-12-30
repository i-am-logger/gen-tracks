//! On-demand queue diagnostics and privacy-preserving completion messages.
use crate::{
    config::{self, Config},
    domain::{Job, MODELS},
    library::Library,
    process::memory,
};
use anyhow::Result;
use serde_json::{Value, json};
use std::{
    path::Path,
    process::{Command, Stdio},
};

fn number(field: Option<&&str>) -> Option<u64> {
    let n = field?.trim().parse::<f64>().ok()?;
    (n.is_finite() && n >= 0.).then(|| n.round() as u64)
}
fn parse_gpu(s: &str) -> Option<Value> {
    // A device name can contain a comma. Parse the numeric columns from the end.
    let fields: Vec<_> = s.lines().next()?.rsplitn(6, ',').collect();
    if fields.len() != 6 {
        return None;
    }
    let total = number(fields.get(3)).filter(|&value| value > 0)?;
    let used = number(fields.get(4)).filter(|&value| value <= total)?;
    // The driver can reserve VRAM outside the reported usage. Never infer
    // allocatable memory by subtracting usage from physical capacity.
    let free = number(fields.get(2)).filter(|&value| value <= total);
    Some(json!({
        "name":fields[5].trim(), "temperature":number(fields.first()),
        "utilization":number(fields.get(1)), "total":total, "used":used, "free":free
    }))
}
pub(crate) fn nvidia(query: &str) -> Option<String> {
    nvidia_at(Some("0"), query)
}
fn nvidia_at(id: Option<&str>, query: &str) -> Option<String> {
    if !config::installed("nvidia-smi") {
        return None;
    }
    let out = Command::new("timeout")
        .args(["3", "nvidia-smi"])
        .args(id.map(|id| format!("--id={id}")))
        .args([query, "--format=csv,noheader,nounits"])
        .stdin(Stdio::null())
        .output()
        .ok()?;
    if !out.status.success() {
        return None;
    }
    String::from_utf8(out.stdout).ok()
}
pub(crate) fn free(path: &Path) -> Option<u64> {
    let vfs = path.ancestors().find_map(|p| rustix::fs::statvfs(p).ok())?;
    Some(vfs.f_bavail.saturating_mul(vfs.f_frsize))
}
const NVIDIA_QUERY: &str =
    "--query-gpu=name,memory.used,memory.total,memory.free,utilization.gpu,temperature.gpu";

fn vulkan_gpu(cfg: &Config, active: Option<&str>) -> Option<Value> {
    let device = crate::models::gguf::vulkan_memory(cfg, active)?;
    if device.name.to_ascii_lowercase().contains("nvidia")
        && !device.pci.is_empty()
        && let Some(reading) = nvidia_at(Some(&device.pci), NVIDIA_QUERY)
            .as_deref()
            .and_then(parse_gpu)
    {
        return Some(reading);
    }
    // Only use sysfs when the driver gave us an exact PCI device id.
    let pci = Path::new("/sys/bus/pci/devices").join(&device.pci);
    let read = |field: &str| -> Option<u64> {
        if device.pci.len() != 12 || device.pci.contains('/') {
            return None;
        }
        std::fs::read_to_string(pci.join(field))
            .ok()?
            .trim()
            .parse()
            .ok()
    };
    let used = read("mem_info_vram_used").filter(|&used| !device.shared && used <= device.total);
    Some(json!({
        "name": device.name, "total": device.total >> 20, "free": device.free >> 20,
        "used": used.map(|bytes| bytes >> 20), "utilization": read("gpu_busy_percent"),
        "temperature": null, "shared":device.shared
    }))
}

pub fn resources(dir: &Path, cfg: &Config, model: Option<&str>) -> Value {
    let model = model.filter(|id| MODELS.iter().any(|(name, _)| name == id));
    // A Vulkan worker can run on any card. Attribute all allocations by PID.
    let workers = memory::workers(dir, || {
        nvidia_at(None, "--query-compute-apps=pid,used_gpu_memory")
    });
    let active = workers
        .iter()
        .flatten()
        .filter(|worker| model.is_none_or(|id| worker["model"] == id))
        .map(|worker| &worker["device"])
        .filter(|d| d["backend"].is_string())
        .max_by_key(|d| d["backend"] != "CPU")
        .cloned()
        .or_else(|| {
            let id = model?;
            if crate::models::bundled(id) {
                crate::models::gguf::device(cfg, id, false)
                    .ok()
                    .map(|d| json!(d))
            } else {
                Some(json!({"backend":"CUDA"}))
            }
        });
    let cuda = || nvidia(NVIDIA_QUERY).as_deref().and_then(parse_gpu);
    let gpu = match active.as_ref() {
        Some(d) if d["backend"] == "CPU" => None,
        Some(d) if d["backend"] == "Vulkan" => {
            let key = d["pci"]
                .as_str()
                .filter(|s| !s.is_empty())
                .or_else(|| d["id"].as_str());
            vulkan_gpu(cfg, key)
        }
        Some(d) if d["backend"] == "CUDA" => cuda(),
        _ if crate::models::gguf::automatic(cfg) => cuda().or_else(|| vulkan_gpu(cfg, None)),
        _ => vulkan_gpu(cfg, None),
    };
    json!({"gpu":gpu,"model":model,"device":active,"free":free(&cfg.music),"available":memory::available(),"workers":workers})
}

/// Seconds of requested audio per second of real render time. jobs() orders
/// completed work most recent first. Do not manufacture speeds for new models.
pub fn rates(jobs: &[Job]) -> Value {
    let mut speeds = json!({});
    for id in MODELS
        .iter()
        .map(|m| m.0)
        .chain(crate::cloud::MODELS.iter().map(|m| m.id))
        .chain([crate::dj::MIX])
    {
        let mut audio = 0_u64;
        let mut wall = 0_i64;
        let mut samples = 0;
        for j in jobs
            .iter()
            .filter(|j| {
                j.state == "complete"
                    && j.recipe.model == id
                    && j.started > 0
                    && j.finished > j.started
            })
            .take(10)
        {
            audio += j.recipe.seconds as u64;
            wall += j.finished - j.started;
            samples += 1;
        }
        if wall > 0 && audio > 0 {
            speeds[id] = json!({"speed":audio as f64*1000./wall as f64,"samples":samples});
        }
    }
    speeds
}

fn counts(lib: &Library, batch: i64) -> Result<Option<(u32, u32, u32)>> {
    let (ok,bad,canceled,waiting):(u32,u32,u32,u32)=lib.db.query_row(
        "SELECT count(*) FILTER (WHERE state='complete'),count(*) FILTER (WHERE state='failed'),
                count(*) FILTER (WHERE state='canceled'),count(*) FILTER (WHERE state IN ('running','queued','canceling'))
          FROM jobs WHERE batch=?", [batch], |row|Ok((row.get(0)?,row.get(1)?,row.get(2)?,row.get(3)?)))?;
    Ok((waiting == 0 && ok + bad > 0).then_some((ok, bad, canceled)))
}

/// Called only by the process holding the queue lock. Show counts only,
/// never a title, a path, the prompt or the words of a song.
pub fn notify_if_finished(lib: &Library, batch: i64) {
    if !lib.config().is_ok_and(|c| c.notifications) {
        return;
    }
    let Ok(Some((ok, bad, canceled))) = counts(lib, batch) else {
        return;
    };
    let locale = config::home()
        .ok()
        .and_then(|p| std::fs::read_to_string(p.join(".config/omarchy/language")).ok())
        .unwrap_or_default();
    let message = match locale.lines().next().unwrap_or("").trim() {
        "da" => format!("Serie færdig · {ok} klar, {bad} mislykkedes, {canceled} annulleret"),
        "ar" => format!("اكتملت الدفعة · جاهزة {ok}، فشلت {bad}، أُلغيت {canceled}"),
        _ => format!("Batch finished · {ok} ready, {bad} failed, {canceled} canceled"),
    };
    let _ = Command::new("timeout")
        .args([
            "3",
            "notify-send",
            "--app-name=Gen Tracks",
            "--icon=gen-tracks",
            "Gen Tracks",
            &message,
        ])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::domain::{Recipe, Track};
    #[test]
    fn reads_sensors_and_handles_missing_hardware() {
        assert!(parse_gpu("").is_none());
        let g = parse_gpu("Test, GPU, 156, 8192, 7707, 60, N/A").unwrap();
        assert_eq!(g["name"], "Test, GPU");
        assert_eq!(g["total"], 8192);
        assert_eq!(g["used"], 156);
        assert_eq!(g["free"], 7707);
        assert_eq!(g["utilization"], 60);
        assert!(g["temperature"].is_null());
        assert_eq!(
            parse_gpu("GPU, 56, 8000, 7700, 15, 46.66").unwrap()["temperature"],
            47
        );
        assert!(free(Path::new("/tmp/test/no/such/folder")).is_some());
    }
    #[test]
    fn distinguishes_exhausted_memory_from_unavailable_readings() {
        let full = parse_gpu("GPU, 7863, 8192, 0, 90, 71").unwrap();
        assert_eq!(full["free"], 0);
        for invalid in ["N/A", "NaN", "-1", "9000"] {
            let g = parse_gpu(&format!("GPU, 4321, 8192, {invalid}, 70, 60")).unwrap();
            assert!(g["free"].is_null());
            assert_eq!(g["used"], 4321);
        }
        assert!(parse_gpu("GPU, 56, 0, 0, 0, 46").is_none());
        assert!(parse_gpu("GPU, 56, 8192, 0, 46").is_none());
    }
    #[test]
    fn counts_only_completed_batches_and_real_renders() -> Result<()> {
        let root = tempfile::tempdir()?;
        let mut lib = Library::open(root.path())?;
        let r = Recipe {
            prompt: "studio test".into(),
            seconds: 30,
            ..Default::default()
        };
        let ids = lib.enqueue(r, 2, None, &[])?;
        assert_eq!(rates(&lib.jobs()?), json!({}));
        let j = lib.claim()?.unwrap();
        lib.finish_track(
            j.id,
            &Track {
                path: "demo.flac".into(),
                ..Default::default()
            },
        )?;
        assert_eq!(counts(&lib, ids[0])?, None);
        let j = lib.claim()?.unwrap();
        lib.failed(j.id, "failure")?;
        assert_eq!(counts(&lib, ids[0])?, Some((1, 1, 0)));
        lib.db
            .execute("UPDATE jobs SET started=1,finished=60001", [])?;
        assert_eq!(
            rates(&lib.jobs()?),
            json!({"flash":{"speed":0.5,"samples":1}})
        );
        Ok(())
    }
}
