//! Small, deduplicated cover files live beside the library. The track
//! document carries only a cache key so browsing never moves image bytes.
use anyhow::{Context, Result, ensure};
use std::{
    fs,
    hash::{DefaultHasher, Hasher},
    os::fd::AsRawFd,
    path::{Path, PathBuf},
    process::Command,
};
use tempfile::NamedTempFile;

unsafe extern "C" {
    fn gen_tracks_write_cover(index: u8, fd: std::ffi::c_int) -> bool;
}

pub fn builtin(index: u8) -> Result<NamedTempFile> {
    let temp = NamedTempFile::new()?;
    // The Qt encoder borrows the open file descriptor only during this call.
    let ok = unsafe { gen_tracks_write_cover(index, temp.as_file().as_raw_fd()) };
    ensure!(ok, "Could not prepare the selected artwork.");
    Ok(temp)
}

pub fn file(dir: &Path, id: &str) -> Result<PathBuf> {
    ensure!(
        id.len() == 16 && id.bytes().all(|c| c.is_ascii_hexdigit()),
        "Invalid cover art identifier."
    );
    Ok(dir.join("artwork").join(format!("{id}.jpg")))
}

// Accept only a selected local still image or a stream marked as an
// attached picture by ffprobe. Do not retain EXIF location or other tags.
pub fn cache(dir: &Path, source: &Path, embedded: Option<u64>) -> Result<String> {
    let source = source
        .canonicalize()
        .context("Cover file is unavailable.")?;
    ensure!(source.is_file(), "Choose a local picture.");
    if embedded.is_none() {
        let ext = source
            .extension()
            .unwrap_or_default()
            .to_string_lossy()
            .to_lowercase();
        ensure!(
            matches!(ext.as_str(), "png" | "jpeg" | "jpg" | "webp")
                && source.metadata()?.len() <= 32 * 1024 * 1024,
            "Choose a PNG, JPEG or WebP image up to 32 MB."
        );
    }
    let folder = dir.join("artwork");
    fs::create_dir_all(&folder)?;
    let image = NamedTempFile::new_in(&folder)?;
    let stream = embedded.map_or_else(|| "0:v:0".into(), |i| format!("0:{i}"));
    let result = Command::new("ffmpeg")
        .args([
            "-nostdin",
            "-v",
            "error",
            "-y",
            "-protocol_whitelist",
            "file,pipe",
            "-max_pixels",
            "64000000",
            "-i",
        ])
        .arg(&source)
        .args([
            "-map",
            &stream,
            "-frames:v",
            "1",
            "-an",
            "-map_metadata",
            "-1",
            "-vf",
            "scale=600:600:force_original_aspect_ratio=increase,crop=600:600,setsar=1",
            "-q:v",
            "2",
            "-c:v",
            "mjpeg",
            "-f",
            "image2",
            "-update",
            "1",
        ])
        .arg(image.path())
        .output()?;
    ensure!(
        result.status.success() && image.as_file().metadata()?.len() > 10,
        "Could not read this cover image. {}",
        String::from_utf8_lossy(&result.stderr).trim()
    );
    let content = fs::read(image.path())?;
    let mut hash = DefaultHasher::new();
    hash.write(&content);
    let id = format!("{:016x}", hash.finish());
    let dest = file(dir, &id)?;
    if let Err(error) = image.persist_noclobber(&dest) {
        if error.error.kind() != std::io::ErrorKind::AlreadyExists {
            return Err(error.into());
        }
        ensure!(
            fs::read(&dest)? == content,
            "Could not store this cover safely."
        );
    }
    Ok(id)
}
