//! Filesystem primitives for the private preview profile.
use anyhow::{ensure, Context, Result};
use sha2::{Digest, Sha256};
use std::{
    fs,
    io::{self, Write},
    path::{Path, PathBuf},
};
use tempfile::NamedTempFile;

pub(super) type Hash = [u8; 32];

pub(super) fn hash(bytes: &[u8]) -> Hash {
    Sha256::digest(bytes).into()
}

fn regular(meta: &fs::Metadata) -> bool {
    #[cfg(windows)]
    {
        use std::os::windows::fs::MetadataExt;
        use windows_sys::Win32::Storage::FileSystem::FILE_ATTRIBUTE_REPARSE_POINT;
        if meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0 {
            return false;
        }
    }
    !meta.is_symlink()
}

pub(super) fn directory(path: &Path, create: bool) -> Result<()> {
    if create {
        let builder = &mut fs::DirBuilder::new();
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            builder.mode(0o700);
        }
        if let Err(error) = builder.create(path) {
            if error.kind() != io::ErrorKind::AlreadyExists {
                return Err(error.into());
            }
        }
    }
    let meta = fs::symlink_metadata(path)?;
    ensure!(
        regular(&meta) && meta.is_dir(),
        "Expected a library folder at {}.",
        path.display()
    );
    Ok(())
}

pub(super) fn exists(path: &Path) -> Result<bool> {
    match fs::symlink_metadata(path) {
        Ok(meta) => {
            ensure!(
                regular(&meta) && meta.is_file(),
                "Expected a regular file at {}.",
                path.display()
            );
            Ok(true)
        }
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(false),
        Err(e) => Err(e.into()),
    }
}

pub(super) fn read(path: &Path) -> Result<Option<Vec<u8>>> {
    if exists(path)? {
        Ok(Some(fs::read(path)?))
    } else {
        Ok(None)
    }
}

pub(super) fn remove(path: &Path) -> Result<()> {
    if exists(path)? {
        fs::remove_file(path)?;
    }
    Ok(())
}

pub(super) fn recovery(root: &Path, id: &str, ext: &str) -> Result<PathBuf> {
    let dir = root.join("Recovery");
    directory(&dir, true)?;
    let mut salt = [0; 16];
    getrandom::fill(&mut salt).map_err(|e| anyhow::anyhow!("{e}"))?;
    Ok(dir.join(format!("{id}-{:032x}.{ext}", u128::from_le_bytes(salt))))
}

// An exchange captures the actual file we replaced, even if an external
// editor changed it between the revision check and the system call.
#[cfg(unix)]
fn rename(from: &Path, to: &Path, exchange: bool) -> io::Result<()> {
    use std::{ffi::CString, os::unix::ffi::OsStrExt};
    let from = CString::new(from.as_os_str().as_bytes())?;
    let to = CString::new(to.as_os_str().as_bytes())?;
    // SAFETY: both C strings live for the entire syscall.
    #[cfg(target_os = "linux")]
    let result = unsafe {
        libc::renameat2(
            libc::AT_FDCWD,
            from.as_ptr(),
            libc::AT_FDCWD,
            to.as_ptr(),
            if exchange {
                libc::RENAME_EXCHANGE
            } else {
                libc::RENAME_NOREPLACE
            },
        )
    };
    #[cfg(target_os = "macos")]
    let result = unsafe {
        libc::renamex_np(
            from.as_ptr(),
            to.as_ptr(),
            if exchange {
                libc::RENAME_SWAP
            } else {
                libc::RENAME_EXCL
            },
        )
    };
    if result == 0 {
        Ok(())
    } else {
        Err(io::Error::last_os_error())
    }
}

#[cfg(windows)]
fn wide(path: &Path) -> Vec<u16> {
    use std::os::windows::ffi::OsStrExt;
    path.as_os_str().encode_wide().chain([0]).collect()
}

pub(super) fn move_new(from: &Path, to: &Path) -> Result<()> {
    #[cfg(unix)]
    rename(from, to, false)?;
    #[cfg(windows)]
    {
        use windows_sys::Win32::Storage::FileSystem::MoveFileW;
        // SAFETY: wide creates terminated buffers valid for this call.
        if unsafe { MoveFileW(wide(from).as_ptr(), wide(to).as_ptr()) } == 0 {
            return Err(io::Error::last_os_error().into());
        }
    }
    Ok(())
}

pub(super) fn write(path: &Path, bytes: &[u8], backup: Option<&Path>) -> Result<()> {
    let mut temp = NamedTempFile::new_in(path.parent().context("Missing parent folder.")?)?;
    temp.write_all(bytes)?;
    temp.as_file().sync_all()?;
    let temp = temp.into_temp_path();
    let Some(backup) = backup else {
        temp.persist_noclobber(path)?;
        return Ok(());
    };
    ensure!(exists(path)?, "The saved file disappeared.");
    exists(backup)?; // Refuse to displace a link or a directory.
    #[cfg(unix)]
    {
        rename(&temp, path, true)?;
        // After the swap the temp name is the only copy of the displaced
        // bytes. Never let TempPath delete it if the backup rename fails.
        let previous = temp.keep()?;
        fs::rename(&previous, backup).with_context(|| {
            format!(
                "Saved the new file. The previous copy remains at {}.",
                previous.display()
            )
        })?;
    }
    #[cfg(windows)]
    {
        use windows_sys::Win32::Storage::FileSystem::ReplaceFileW;
        // Clear FILE_ATTRIBUTE_TEMPORARY before installing this revision.
        let replacement = temp.keep()?;
        // SAFETY: valid NUL-terminated paths and null reserved parameters.
        let ok = unsafe {
            ReplaceFileW(
                wide(path).as_ptr(),
                wide(&replacement).as_ptr(),
                wide(backup).as_ptr(),
                0,
                std::ptr::null(),
                std::ptr::null(),
            )
        };
        if ok == 0 {
            let error = io::Error::last_os_error();
            return Err(error).with_context(|| {
                format!(
                    "Could not replace {}. Check the staged copy at {}.",
                    path.display(),
                    replacement.display()
                )
            });
        }
    }
    Ok(())
}
