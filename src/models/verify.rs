//! Full checks run on a cancellable job thread, never while listing the catalog.
use anyhow::{Result, bail};
use ring::digest;
use std::{
    fs::File,
    io::Read,
    os::unix::fs::MetadataExt,
    path::{Path, PathBuf},
    time::{Duration, Instant},
};

pub(crate) fn hex(hash: digest::Digest) -> String {
    hash.as_ref().iter().map(|b| format!("{b:02x}")).collect()
}

pub(crate) fn matches_file(
    path: &Path,
    expected: &str,
    mut progress: impl FnMut(f32) -> Result<()>,
) -> Result<bool> {
    let mut file = File::open(path)?;
    let before = file.metadata()?;
    let mut hash = digest::Context::new(&digest::SHA256);
    let mut buffer = vec![0; 4 << 20];
    let mut read = 0;
    let mut last = Instant::now();
    loop {
        let n = file.read(&mut buffer)?;
        if n == 0 {
            break;
        }
        hash.update(&buffer[..n]);
        read += n as u64;
        if last.elapsed() >= Duration::from_millis(150) {
            progress(read as f32 / before.len().max(1) as f32)?;
            last = Instant::now();
        }
    }
    let after = path.metadata()?;
    Ok(hex(hash.finish()) == expected
        && before.dev() == after.dev()
        && before.ino() == after.ino()
        && before.ctime() == after.ctime()
        && before.ctime_nsec() == after.ctime_nsec())
}

pub(crate) fn weights<'a>(
    stamp: &Path,
    files: impl Iterator<Item = (PathBuf, u64, &'a str)>,
    mut progress: impl FnMut(f32) -> Result<()>,
) -> Result<()> {
    let marker = stamp.symlink_metadata()?;
    let files: Vec<_> = files.collect();
    let total = files.iter().map(|(_, size, _)| size).sum::<u64>().max(1) as f32;
    let mut done = 0.;
    for (path, size, sha) in files {
        progress(done / total)?;
        if !super::complete(&path, size)
            || !matches_file(&path, sha, |fraction| {
                progress((done + fraction * size as f32) / total)
            })?
        {
            // Offer Repair even after a same-size substitution. Leave a newer
            // installation and the original files intact.
            if let Ok(now) = stamp.symlink_metadata()
                && marker.dev() == now.dev()
                && marker.ino() == now.ino()
                && let Some(root) = stamp.parent()
                && let Ok(empty) = tempfile::NamedTempFile::new_in(root)
            {
                let _ = empty.persist(stamp);
            }
            bail!("SHA-256 mismatch for {}. Repair the model.", path.display());
        }
        done += size as f32;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn repair_after_wrong_digest_but_not_after_cancel() -> Result<()> {
        let dir = tempfile::tempdir()?;
        let marker = dir.path().join("ready");
        let path = dir.path().join("model.gguf");
        std::fs::write(&marker, "ready")?;
        std::fs::write(&path, "data")?;
        let sha = hex(digest::digest(&digest::SHA256, b"data"));
        let files = || std::iter::once((path.clone(), 4, sha.as_str()));
        weights(&marker, files(), |_| Ok(()))?;
        assert!(weights(&marker, files(), |_| bail!("Canceled")).is_err());
        assert_eq!(std::fs::read_to_string(&marker)?, "ready");
        std::fs::write(&path, "bad!")?;
        assert!(
            weights(&marker, files(), |_| Ok(()))
                .unwrap_err()
                .to_string()
                .contains("SHA-256")
        );
        assert_eq!(std::fs::metadata(&marker)?.len(), 0);
        Ok(())
    }
}
