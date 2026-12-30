//! The statically linked CPU/Vulkan engine runs in a separate process,
//! keeping driver initialization and inference failures out of the UI.
use crate::{config::Config, process::memory};
use anyhow::{Context, Result, bail, ensure};
use serde::{Deserialize, Serialize};
use std::{
    ffi::{CString, c_char, c_int},
    os::unix::ffi::OsStrExt,
    process::Command,
    sync::Mutex,
};

#[derive(Clone, Copy, Debug, Default, Deserialize, Serialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum Backend {
    #[default]
    Auto,
    Vulkan,
    Cpu,
}

#[derive(Clone, Debug, Serialize)]
pub struct Device {
    pub backend: &'static str,
    pub id: String,
    pub name: String,
    #[serde(skip)]
    pub pci: String,
    pub free: u64,
    pub total: u64,
}

unsafe extern "C" {
    fn gt_gguf_main(argc: c_int, argv: *mut *mut c_char) -> c_int;
}

pub fn worker() -> i32 {
    let mut args: Vec<_> = std::env::args_os()
        .skip(1)
        .map(|s| CString::new(s.as_bytes()).unwrap().into_bytes_with_nul())
        .collect();
    let mut argv: Vec<_> = args.iter_mut().map(|s| s.as_mut_ptr().cast()).collect();
    argv.push(std::ptr::null_mut());
    // SAFETY: the CLI reads argv synchronously. All strings and the trailing
    // null pointer stay live for the duration of this call.
    unsafe { gt_gguf_main(args.len() as c_int, argv.as_mut_ptr()) }
}

fn probe(backend: &'static str, initialize: bool) -> Option<Device> {
    if backend == "Vulkan" && !cfg!(ggml_vulkan) {
        return None;
    }
    let mut command = Command::new("timeout");
    command
        .args(["-k", "1", if initialize { "10" } else { "3" }])
        .arg(std::env::current_exe().ok()?)
        .arg("--gguf-worker");
    if initialize {
        command.args(["--probe", backend]);
    } else {
        command.arg("--memory");
    }
    if backend == "CPU" {
        command.env("GGML_DISABLE_VULKAN", "1");
    }
    let result = command.output().ok()?;
    if !result.status.success() {
        return None;
    }
    let line = std::str::from_utf8(&result.stdout).ok()?;
    let mut fields = line.trim().splitn(5, '\t');
    let id = fields.next()?.to_owned();
    let free = fields.next()?.parse().ok()?;
    let total = fields.next()?.parse().ok()?;
    Some(Device {
        backend,
        id,
        free,
        total,
        pci: fields.next()?.to_owned(),
        name: fields.next()?.to_owned(),
    })
}

// Estimate for the quantized language model, KV cache and working buffers.
// This is a preflight, not a guarantee for every prompt and duration.
const MIN_VRAM: u64 = 7500 * 1024 * 1024;
const MIN_RAM: u64 = 12 * 1024 * 1024 * 1024;

fn select(
    backend: Backend,
    min_vram: u64,
    min_ram: u64,
    gpu: Option<Device>,
    cpu: impl FnOnce() -> Option<Device>,
) -> Result<Device> {
    if backend != Backend::Cpu {
        if let Some(gpu) = gpu {
            if gpu.free >= min_vram {
                return Ok(gpu);
            }
            ensure!(
                backend != Backend::Vulkan,
                "Not enough free Vulkan memory. Free {} MiB or select CPU.",
                min_vram >> 20
            );
        } else if backend == Backend::Vulkan {
            bail!("Vulkan could not initialize a graphics device. Select CPU or check the driver.");
        }
    }
    let cpu = cpu().context("The embedded CPU backend could not start.")?;
    ensure!(
        cpu.free >= min_ram,
        "Free at least {} GiB of system memory for CPU generation.",
        min_ram >> 30
    );
    Ok(cpu)
}

// A catalog refresh should not repeatedly initialize a driver. Explicit rescans,
// setup and worker launches refresh the probe, including previous failures.
#[derive(Default)]
struct Probes {
    gpu: Option<Option<Device>>,
    cpu: Option<Option<Device>>,
    cuda: Option<Option<Device>>,
}
static PROBES: Mutex<Probes> = Mutex::new(Probes {
    gpu: None,
    cpu: None,
    cuda: None,
});

pub fn rescan() {
    *PROBES.lock().unwrap() = Probes::default();
}

fn preference(default: Backend) -> Result<Backend> {
    Ok(match std::env::var("GEN_TRACKS_BACKEND").as_deref() {
        Ok("cpu") => Backend::Cpu,
        Ok("vulkan") => Backend::Vulkan,
        Ok("auto") => Backend::Auto,
        Err(_) => default,
        _ => bail!("Use auto, vulkan or cpu for GEN_TRACKS_BACKEND."),
    })
}

pub(crate) fn vulkan_memory(cfg: &Config) -> Option<Device> {
    if preference(cfg.gguf_backend).ok()? == Backend::Cpu {
        return None;
    }
    probe("Vulkan", false)
}

fn parse_nvidia(data: &str) -> Option<Device> {
    let mut fields = data.lines().next()?.rsplitn(3, ',');
    let total = fields.next()?.trim().parse::<u64>().ok()?;
    let free = fields.next()?.trim().parse::<u64>().ok()?;
    let name = fields.next()?.trim();
    if name.is_empty() || total == 0 || free > total {
        return None;
    }
    Some(Device {
        backend: "CUDA",
        id: "CUDA0".into(),
        name: name.to_owned(),
        pci: String::new(),
        free: free.checked_mul(1 << 20)?,
        total: total.checked_mul(1 << 20)?,
    })
}

pub(crate) fn nvidia() -> Option<Device> {
    PROBES
        .lock()
        .unwrap()
        .cuda
        .get_or_insert_with(|| {
            crate::session::nvidia("--query-gpu=name,memory.free,memory.total")
                .as_deref()
                .and_then(parse_nvidia)
        })
        .clone()
}

pub fn device(cfg: &Config, id: &str, refresh: bool) -> Result<Device> {
    if refresh {
        rescan();
    }
    let backend = preference(cfg.gguf_backend)?;
    // The XL diffusion model and the 4B planner run in separate processes.
    if id == "gguf-xl-sft" {
        return choose(backend, 9 << 30, 12 << 30);
    }
    if super::is_ace_gguf(id) {
        return choose(backend, 5 << 30, 8 << 30);
    }
    if super::is_stable_audio(id) {
        // The sampler releases its encoder and denoiser before decoding.
        let (vram, ram) = if id == "sa3-medium" { (8, 12) } else { (4, 6) };
        return choose(backend, vram << 30, ram << 30);
    }
    if super::is_artwork(id) {
        // sd.cpp can offload layers to the host. CPU rendering needs enough
        // space for all three files plus intermediate tensors.
        let ram = if id == "flux" { 10 } else { 24 };
        return choose(backend, 3 << 30, ram << 30);
    }
    ensure!(id == "minimax-gguf", "Unknown built-in model.");
    // Preserve already installed, GPU-specific CUDA runners on NVIDIA hosts.
    let root = cfg.managed("minimax-gguf");
    if backend == Backend::Auto
        && super::complete(&root.join(".cache-types-v1"), 1)
        && super::complete(&root.join(super::RUNTIME), 40)
        && super::owned_directory(&root)
        && !root.join("build-mm").is_symlink()
        && !root.join("build-mm/mm-synth").is_symlink()
        && crate::config::is_executable(&root.join("build-mm/mm-synth"))
        && let Some(gpu) = nvidia()
        && gpu.free >= MIN_VRAM
    {
        return Ok(gpu);
    }
    choose(backend, MIN_VRAM, MIN_RAM)
}

fn choose(backend: Backend, min_vram: u64, min_ram: u64) -> Result<Device> {
    let mut cache = PROBES.lock().unwrap();
    let gpu = if backend == Backend::Cpu {
        None
    } else {
        cache
            .gpu
            .get_or_insert_with(|| probe("Vulkan", true))
            .clone()
    };
    select(backend, min_vram, min_ram, gpu, || {
        let mut cpu = cache
            .cpu
            .get_or_insert_with(|| probe("CPU", true))
            .clone()?;
        cpu.free = memory::available().unwrap_or(cpu.free);
        Some(cpu)
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn device(backend: &'static str, free: u64) -> Option<Device> {
        Some(Device {
            backend,
            id: backend.into(),
            name: backend.into(),
            pci: String::new(),
            free,
            total: free,
        })
    }

    #[test]
    fn cuda_probe_accepts_names_with_commas_and_checks_memory() {
        let d = parse_nvidia("NVIDIA, GPU, 3200, 8192\n").unwrap();
        assert_eq!(d.name, "NVIDIA, GPU");
        assert_eq!(d.free, 3200 << 20);
        assert_eq!(d.total, 8192 << 20);
        assert!(parse_nvidia("NVIDIA, N/A, 4096").is_none());
        assert!(parse_nvidia("NVIDIA, 4097, 4096").is_none());
    }

    #[test]
    fn automatic_prefers_capable_gpu_then_cpu() {
        let select = |backend, gpu, cpu: fn() -> Option<Device>| {
            super::select(backend, MIN_VRAM, MIN_RAM, gpu, cpu)
        };
        let cpu = || device("CPU", MIN_RAM);
        let gpu = device("Vulkan", MIN_VRAM);
        assert_eq!(
            select(Backend::Auto, gpu.clone(), || panic!())
                .unwrap()
                .backend,
            "Vulkan"
        );
        assert_eq!(select(Backend::Cpu, gpu, cpu).unwrap().backend, "CPU");
        for unavailable in [None, device("Vulkan", MIN_VRAM - 1)] {
            assert_eq!(
                select(Backend::Auto, unavailable.clone(), cpu)
                    .unwrap()
                    .backend,
                "CPU"
            );
            assert!(select(Backend::Vulkan, unavailable, cpu).is_err());
        }
        assert!(select(Backend::Auto, None, || device("CPU", MIN_RAM - 1)).is_err());
        assert!(select(Backend::Cpu, None, || None).is_err());
    }

    #[test]
    fn existing_config_defaults_to_auto() {
        let cfg: Config = serde_json::from_str(r#"{"music":"/music","models":"/models"}"#).unwrap();
        assert_eq!(cfg.gguf_backend, Backend::Auto);
    }
}
