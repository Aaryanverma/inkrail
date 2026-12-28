use crate::letter_files::ExportDestination;
use anyhow::{ensure, Context, Result};
use serde_json::Value;
use std::fs;
use std::io::Read;
use std::path::Path;
use tempfile::{Builder, TempDir, TempPath};

pub(crate) struct PrintJob {
    pub id: u64,
    pub width: f64,
    pub height: f64,
    destination: ExportDestination,
    temporary: TempPath,
    _directory: TempDir,
}

impl PrintJob {
    pub fn new(id: u64, args: &Value, destination: &Path) -> Result<Self> {
        // Keep the dimensions in CSS pixels. Each native printer converts to inches.
        let dimension = |key: &str| {
            args[key]
                .as_f64()
                .filter(|value| value.is_finite() && *value > 0.0)
                .context("The printed letter has an invalid paper size.")
        };
        let width = dimension("width")?;
        let height = dimension("height")?;
        let destination = ExportDestination::new(destination)?;

        // Both backends receive an unused .pdf name on the destination volume.
        // Dropping a job cleans up even if the renderer never calls back.
        let mut staging = Builder::new();
        staging.prefix(".inkrail-print-");
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            staging.permissions(fs::Permissions::from_mode(0o700));
        }
        let directory = staging.tempdir_in(destination.folder())?;
        let temporary = TempPath::try_from_path(directory.path().join("letter.pdf"))?;
        Ok(Self {
            id,
            width,
            height,
            destination,
            temporary,
            _directory: directory,
        })
    }

    pub fn temporary(&self) -> &Path {
        &self.temporary
    }

    pub fn finish(self, success: bool) -> Result<()> {
        ensure!(success, "The PDF printer could not finish the letter.");
        ensure!(
            fs::symlink_metadata(self.temporary())?.is_file(),
            "Expected a regular PDF file."
        );
        let mut header = [0; 5];
        fs::File::open(self.temporary())?.read_exact(&mut header)?;
        ensure!(&header == b"%PDF-", "The printer did not produce a PDF.");
        self.destination.publish(self.temporary)?;
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const PDF: &[u8] = b"%PDF-1.7\n%%EOF\n";

    fn job(path: &Path) -> PrintJob {
        PrintJob::new(42, &json!({"width":816, "height":1056.25}), path).unwrap()
    }

    #[test]
    fn printer_gets_an_unused_name_and_only_success_replaces_the_original() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("letter.pdf");
        fs::write(&path, b"old").unwrap();
        let print = job(&path);
        assert_eq!((print.id, print.width, print.height), (42, 816.0, 1056.25));
        assert_eq!(print.temporary().extension().unwrap(), "pdf");
        assert!(!print.temporary().exists());
        fs::write(print.temporary(), PDF).unwrap();
        assert_eq!(fs::read(&path).unwrap(), b"old");
        print.finish(true).unwrap();
        assert_eq!(fs::read(&path).unwrap(), PDF);
        assert_eq!(fs::read_dir(folder.path()).unwrap().count(), 1);
    }

    #[test]
    fn failed_invalid_and_abandoned_jobs_leave_no_output_or_temporary_files() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("letter.pdf");
        let args = json!({"width":0, "height":100});
        assert!(PrintJob::new(1, &args, &path).is_err());
        for (bytes, success) in [(PDF, false), (b"broken".as_slice(), true)] {
            let print = job(&path);
            fs::write(print.temporary(), bytes).unwrap();
            assert!(print.finish(success).is_err());
        }
        let print = job(&path);
        fs::write(print.temporary(), PDF).unwrap();
        drop(print);
        assert_eq!(fs::read_dir(folder.path()).unwrap().count(), 0);
    }

    #[test]
    fn files_created_or_changed_while_printing_survive() {
        let folder = tempfile::tempdir().unwrap();
        let path = folder.path().join("letter.pdf");
        for contents in ["created", "changed after selection"] {
            let print = job(&path);
            fs::write(print.temporary(), PDF).unwrap();
            fs::write(&path, contents).unwrap();
            assert!(print.finish(true).is_err());
            assert_eq!(fs::read_to_string(&path).unwrap(), contents);
        }
    }
}
