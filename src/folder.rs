//! Assemble a private directory near its destination. Publish in one rename
//! only when every file is ready and the user has not created the name.
use anyhow::{Context, Result, ensure};
use rustix::fs::{CWD, RenameFlags, renameat_with};
use std::{
    fs::Permissions,
    os::unix::fs::PermissionsExt,
    path::{Path, PathBuf},
};
use tempfile::TempDir;

pub fn prepare(dest: &Path) -> Result<TempDir> {
    ensure!(
        !dest.try_exists()?,
        "Choose a new folder. {} already exists.",
        dest.display()
    );
    let parent = dest
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    Ok(tempfile::Builder::new()
        .prefix(".gen-tracks-")
        .permissions(Permissions::from_mode(0o700))
        .tempdir_in(parent)
        .context("Choose an existing, writable parent folder.")?)
}

pub fn publish(stage: TempDir, dest: &Path) -> Result<PathBuf> {
    renameat_with(CWD, stage.path(), CWD, dest, RenameFlags::NOREPLACE).with_context(|| {
        format!(
            "Cannot publish {}. Check that the folder name is available.",
            dest.display()
        )
    })?;
    let _ = stage.keep();
    Ok(dest.canonicalize()?)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn a_late_name_collision_keeps_the_destination() -> Result<()> {
        let root = tempfile::tempdir()?;
        let dest = root.path().join("mix");
        let dir = prepare(&dest)?;
        std::fs::write(dir.path().join("copy"), "sample")?;
        std::fs::create_dir(&dest)?;
        assert!(publish(dir, &dest).is_err());
        assert_eq!(std::fs::read_dir(&dest)?.count(), 0);
        assert_eq!(std::fs::read_dir(root.path())?.count(), 1);
        Ok(())
    }
}
