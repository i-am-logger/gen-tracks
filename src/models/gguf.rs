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
    pub pci: String,
    pub shared: bool,
    pub free: u64,
    pub total: u64,
}

unsafe extern "C" {
    fn gt_gguf_main(argc: c_int, argv: *mut *mut c_char) -> c_int;
}

fn cpu_check() -> Result<()> {
    // Even a Vulkan job runs some operators in ggml's CPU library. Check
    // before crossing the C++ boundary, including explicit worker invocations.
    #[cfg(any(target_arch = "x86", target_arch = "x86_64"))]
    for feature in env!("GT_CPU_FEATURES").split_whitespace() {
        let supported = match feature {
            "SSE42" => std::is_x86_feature_detected!("sse4.2"),
            "AVX" => std::is_x86_feature_detected!("avx"),
            "AVX2" => std::is_x86_feature_detected!("avx2"),
            "BMI2" => std::is_x86_feature_detected!("bmi2"),
            "FMA" => std::is_x86_feature_detected!("fma"),
            "F16C" => std::is_x86_feature_detected!("f16c"),
            _ => false,
        };
        ensure!(
            supported,
            "This build needs {feature} for built-in models. Use a portable build (bin/build -DGT_PORTABLE_CPU=ON) or choose a different engine."
        );
    }
    Ok(())
}

pub fn worker() -> i32 {
    if let Err(error) = cpu_check() {
        eprintln!("{error}");
        return 1;
    }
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

fn parse_device(line: &str, free_ram: Option<u64>) -> Option<Device> {
    let mut fields = line.splitn(6, '\t');
    let id = fields.next()?;
    let backend = if id == "CPU" {
        "CPU"
    } else {
        id.strip_prefix("Vulkan")?.parse::<usize>().ok()?;
        "Vulkan"
    };
    let mut free = fields.next()?.parse::<u64>().ok()?;
    let total = fields.next()?.parse::<u64>().ok()?;
    let pci = fields.next()?.to_owned();
    let shared = fields.next()? == "1";
    if shared && let Some(available) = free_ram {
        free = free.min(available);
    }
    let name = fields.next()?.trim().to_owned();
    Some(Device {
        backend,
        id: id.into(),
        free: free.min(total),
        total,
        pci,
        shared,
        name,
    })
}

fn run_probe(id: Option<&str>) -> Option<String> {
    if (id != Some("CPU") && !cfg!(ggml_vulkan)) || cpu_check().is_err() {
        return None;
    }
    let mut command = Command::new("timeout");
    command
        .args(["-k", "1", if id.is_some() { "10" } else { "3" }])
        .arg(std::env::current_exe().ok()?)
        .arg("--gguf-worker");
    if let Some(id) = id {
        command.args(["--probe", id]);
        if id == "CPU" {
            command.env("GGML_DISABLE_VULKAN", "1");
        }
    } else {
        command.arg("--devices");
    }
    let result = command.output().ok()?;
    result
        .status
        .success()
        .then(|| String::from_utf8(result.stdout).ok())?
}

fn probe(id: &str) -> Option<Device> {
    let device = parse_device(run_probe(Some(id))?.lines().next()?, memory::available())?;
    (id == device.id).then_some(device)
}

fn enumerate() -> Vec<Device> {
    ranked_gpus(&run_probe(None).unwrap_or_default(), memory::available())
}

fn ranked_gpus(output: &str, free_ram: Option<u64>) -> Vec<Device> {
    let mut devices: Vec<_> = output
        .lines()
        .filter_map(|line| parse_device(line, free_ram))
        .filter(|d| d.backend == "Vulkan")
        .collect();
    // A large unified heap is shared with the system. Never let its size
    // outrank a discrete device that can handle the current model.
    devices.sort_by_key(|d| (d.shared, std::cmp::Reverse(d.free)));
    devices
}

pub(crate) fn devices() -> Vec<Device> {
    PROBES
        .lock()
        .unwrap()
        .gpu
        .get_or_insert_with(enumerate)
        .clone()
}

fn matches(device: &Device, key: &str) -> bool {
    key.is_empty() || key == device.pci || key == device.id
}

fn fits(device: &Device, min_vram: u64, min_ram: u64, free_ram: Option<u64>) -> bool {
    device.free >= min_vram
        && (!device.shared || free_ram.is_some_and(|free| free >= min_ram.max(min_vram)))
}

// Estimate for the quantized language model, KV cache and working buffers.
// This is a preflight, not a guarantee for every prompt and duration.
const MIN_VRAM: u64 = 7500 * 1024 * 1024;
const MIN_RAM: u64 = 12 * 1024 * 1024 * 1024;

fn select(
    backend: Backend,
    key: &str,
    (min_vram, min_ram): (u64, u64),
    free_ram: Option<u64>,
    gpus: &[Device],
    mut verify: impl FnMut(&Device) -> Option<Device>,
    cpu: impl FnOnce() -> Option<Device>,
) -> Result<Device> {
    if backend != Backend::Cpu {
        let mut found = false;
        let mut attempted = false;
        for gpu in gpus.iter().filter(|d| matches(d, key)) {
            found = true;
            if fits(gpu, min_vram, min_ram, free_ram) {
                attempted = true;
                if let Some(ready) = verify(gpu)
                    && matches(&ready, key)
                    && fits(&ready, min_vram, min_ram, free_ram)
                {
                    return Ok(ready);
                }
            }
        }
        if backend == Backend::Vulkan {
            ensure!(
                key.is_empty() || found,
                "The selected GPU is unavailable. Choose another device in Local models."
            );
            ensure!(
                found && !attempted,
                "Vulkan could not initialize a graphics device. Select CPU or check the driver."
            );
            ensure!(
                gpus.iter().any(|d| matches(d, key) && d.total >= min_vram),
                "The selected Vulkan hardware needs at least {} MiB of memory for this model. Choose CPU or another GPU.",
                min_vram >> 20
            );
            bail!(
                "Not enough free Vulkan memory. This model needs {} MiB free on the GPU, and {} GiB of available RAM on shared graphics. Close other workloads or select CPU.",
                min_vram >> 20,
                min_ram >> 30
            );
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
    gpu: Option<Vec<Device>>,
    initialized: std::collections::BTreeMap<String, Option<Device>>,
    cpu: Option<Option<Device>>,
    cuda: Option<Option<Device>>,
}
static PROBES: Mutex<Probes> = Mutex::new(Probes {
    gpu: None,
    initialized: std::collections::BTreeMap::new(),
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

fn selection(cfg: &Config) -> Result<(Backend, String)> {
    let backend = preference(cfg.gguf_backend)?;
    let key = std::env::var("GEN_TRACKS_GPU").unwrap_or_else(|_| {
        if backend == Backend::Vulkan {
            cfg.gguf_gpu.clone()
        } else {
            String::new()
        }
    });
    Ok((
        if backend != Backend::Cpu && !key.is_empty() {
            Backend::Vulkan
        } else {
            backend
        },
        key,
    ))
}

// When a render is running, keep sampling its actual device even after its
// allocations change the order of the available GPUs.
pub(crate) fn vulkan_memory(cfg: &Config, active: Option<&str>) -> Option<Device> {
    let (backend, key) = selection(cfg).ok()?;
    if active.is_none() && backend == Backend::Cpu {
        return None;
    }
    enumerate()
        .into_iter()
        .find(|gpu| matches(gpu, active.unwrap_or(&key)))
}

pub(crate) fn automatic(cfg: &Config) -> bool {
    selection(cfg).is_ok_and(|(backend, _)| backend == Backend::Auto)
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
        shared: false,
        free: free.checked_mul(1 << 20)?,
        total: total.checked_mul(1 << 20)?,
    })
}

#[cfg(test)]
thread_local! {
    // A synthetic worker must not read live VRAM or contaminate another
    // test's cached probes. Real render tests leave this unset.
    pub(crate) static TEST_CUDA_READING: std::cell::Cell<Option<&'static str>> = const { std::cell::Cell::new(None) };
}

pub(crate) fn nvidia() -> Option<Device> {
    #[cfg(test)]
    if let Some(reading) = TEST_CUDA_READING.get() {
        return parse_nvidia(reading);
    }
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

pub(crate) fn has_cuda_runner(cfg: &Config) -> bool {
    let root = cfg.managed("minimax-gguf");
    super::complete(&root.join(".cache-types-v1"), 1)
        && super::complete(&root.join(super::RUNTIME), 40)
        && super::owned_directory(&root)
        && !root.join("build-mm").is_symlink()
        && !root.join("build-mm/mm-synth").is_symlink()
        && crate::config::is_executable(&root.join("build-mm/mm-synth"))
}

pub fn device(cfg: &Config, id: &str, refresh: bool) -> Result<Device> {
    if refresh {
        rescan();
    }
    let (backend, key) = selection(cfg)?;
    if id == "minimax-gguf"
        && backend == Backend::Auto
        && has_cuda_runner(cfg)
        && let Some(gpu) = nvidia()
        && gpu.free >= MIN_VRAM
    {
        return Ok(gpu);
    }
    cpu_check()?;
    let choose = |min_vram, min_ram| choose(backend, &key, min_vram, min_ram);
    // The XL diffusion model and the 4B planner run in separate processes.
    if id == "gguf-xl-sft" {
        return choose(9 << 30, 12 << 30);
    }
    if super::is_ace_gguf(id) {
        return choose(5 << 30, 8 << 30);
    }
    if super::is_stable_audio(id) {
        // The sampler releases its encoder and denoiser before decoding.
        let (vram, ram) = if id == "sa3-medium" { (8, 12) } else { (4, 6) };
        return choose(vram << 30, ram << 30);
    }
    if super::is_artwork(id) {
        // sd.cpp can offload layers to the host. CPU rendering needs enough
        // space for all three files plus intermediate tensors.
        let ram = if id == "flux" { 10 } else { 24 };
        return choose(3 << 30, ram << 30);
    }
    ensure!(id == "minimax-gguf", "Unknown built-in model.");
    choose(MIN_VRAM, MIN_RAM)
}

fn choose(backend: Backend, key: &str, min_vram: u64, min_ram: u64) -> Result<Device> {
    let mut cache = PROBES.lock().unwrap();
    let Probes {
        gpu,
        initialized,
        cpu,
        ..
    } = &mut *cache;
    let gpus = if backend == Backend::Cpu {
        &[][..]
    } else {
        gpu.get_or_insert_with(enumerate).as_slice()
    };
    select(
        backend,
        key,
        (min_vram, min_ram),
        memory::available(),
        gpus,
        |gpu| {
            initialized
                .entry(gpu.id.clone())
                .or_insert_with(|| probe(&gpu.id))
                .clone()
        },
        || {
            let mut cpu = cpu.get_or_insert_with(|| probe("CPU")).clone()?;
            cpu.free = memory::available().unwrap_or(cpu.free);
            Some(cpu)
        },
    )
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
            shared: false,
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
        let select = |backend, gpu: Option<Device>, cpu: fn() -> Option<Device>| {
            super::select(
                backend,
                "",
                (MIN_VRAM, MIN_RAM),
                None,
                gpu.as_slice(),
                |d| Some(d.clone()),
                cpu,
            )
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
    fn hybrid_devices_respect_specific_gpu_and_shared_memory() {
        let gpus = ranked_gpus(
            "Vulkan0\t53000000000\t54000000000\t0000:04:00.0\t1\tAPU\n\
             Vulkan1\t8400000000\t8589934592\t0000:01:00.0\t0\tRTX",
            Some(MIN_RAM),
        );
        assert_eq!(gpus[1].free, MIN_RAM);
        let pick = |key: &str| {
            super::select(
                Backend::Vulkan,
                key,
                (MIN_VRAM, MIN_RAM),
                Some(MIN_RAM),
                &gpus,
                |d| Some(d.clone()),
                || panic!(),
            )
        };
        assert_eq!(pick("").unwrap().name, "RTX");
        assert_eq!(pick("0000:04:00.0").unwrap().name, "APU");
        assert_eq!(pick("Vulkan1").unwrap().name, "RTX");
        assert!(pick("0000:03:00.0").is_err());
        assert!(!fits(&gpus[1], MIN_VRAM, MIN_RAM, Some(MIN_RAM - 1)));
        assert!(fits(&gpus[0], MIN_VRAM, MIN_RAM, Some(0)));
        let fallback = super::select(
            Backend::Auto,
            "",
            (MIN_VRAM, MIN_RAM),
            Some(MIN_RAM),
            &gpus,
            |d| d.shared.then(|| d.clone()),
            || panic!(),
        );
        assert_eq!(fallback.unwrap().name, "APU");
    }

    #[test]
    fn existing_config_defaults_to_auto() {
        let cfg: Config = serde_json::from_str(r#"{"music":"/music","models":"/models"}"#).unwrap();
        assert_eq!(cfg.gguf_backend, Backend::Auto);
    }
}
