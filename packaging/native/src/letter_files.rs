//! File choosers belong to the native windows. Only those choosers can provide
//! a path. The desk supplies the document content and suggested title.
use serde_json::{json, Value};
use std::fs;
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::SystemTime;
use tempfile::{NamedTempFile, TempPath};
use unicode_segmentation::UnicodeSegmentation;

fn export_name(body: &str, text_only_pdf: bool) -> String {
    let first = body
        .split([
            '\r', '\n', '\u{b}', '\u{c}', '\u{85}', '\u{2028}', '\u{2029}',
        ])
        .map(str::trim)
        .find(|s| !s.is_empty())
        .unwrap_or_default();
    // Leave space for the suffix even on filesystems with a 255-byte limit.
    let suffix = if text_only_pdf { " (Text Only)" } else { "" };
    let mut title = String::new();
    for (start, grapheme) in first.grapheme_indices(true).take(64) {
        if start + grapheme.len() + suffix.len() > 240 {
            break;
        }
        for c in grapheme.chars() {
            title.push(if c < ' ' || "<>:\"/\\|?*%".contains(c) {
                '-'
            } else {
                c
            });
        }
    }
    let safe = title.trim().trim_matches('.').trim();
    let safe = if safe.is_empty() {
        "Untitled letter"
    } else {
        safe
    };
    // Reserve Windows device names on both platforms, including e.g. COM¹.md.
    let stem = safe
        .split('.')
        .next()
        .unwrap_or_default()
        .trim_end()
        .to_ascii_uppercase();
    let device = stem
        .strip_prefix("COM")
        .or_else(|| stem.strip_prefix("LPT"));
    if matches!(stem.as_str(), "CON" | "PRN" | "AUX" | "NUL")
        || device.is_some_and(|s| s.chars().count() == 1 && "123456789¹²³".contains(s))
    {
        return format!("_{safe}{suffix}");
    }
    format!("{safe}{suffix}")
}

fn content<'a>(op: &str, args: &'a Value) -> Result<&'a str, String> {
    let field = if op == "exportInteractive" {
        "html"
    } else {
        "text"
    };
    args[field]
        .as_str()
        .ok_or_else(|| "The letter is missing.".into())
}

// Chooser kinds match inkrail-gtk.c and inkrail_core.h.
pub(crate) fn dialog(op: &str, args: &Value) -> Result<(i32, Option<String>), String> {
    match op {
        "import" => Ok((0, None)),
        "exportInteractive" => {
            content(op, args)?;
            Ok((3, Some("A letter for you.html".into())))
        }
        "export" | "exportPDF" => {
            let body = args["body"].as_str().ok_or("The letter is missing.")?;
            if op == "exportPDF" {
                let text_only = args["textOnly"] == true;
                let name = export_name(body, text_only);
                return Ok((if text_only { 7 } else { 4 }, Some(format!("{name}.pdf"))));
            }
            content(op, args)?;
            let (kind, extension) = if args["rtf"] == true {
                (6, "rtf")
            } else if args["markdown"].as_bool().ok_or("Missing export format.")? {
                (2, "md")
            } else {
                (1, "txt")
            };
            Ok((
                kind,
                Some(format!("{}.{extension}", export_name(body, false))),
            ))
        }
        _ => Ok((-1, None)),
    }
}

fn decode(bytes: &[u8]) -> Result<String, String> {
    const ENCODING: &str =
        "Save a copy in UTF-8 or in UTF-16 with a byte order mark and try again.";
    let read_unit = match bytes {
        [0xff, 0xfe, ..] => u16::from_le_bytes,
        [0xfe, 0xff, ..] => u16::from_be_bytes,
        _ => {
            let utf8 = bytes.strip_prefix(b"\xef\xbb\xbf").unwrap_or(bytes);
            return std::str::from_utf8(utf8)
                .map(str::to_owned)
                .map_err(|_| ENCODING.into());
        }
    };
    let pairs = bytes[2..].chunks_exact(2);
    if !pairs.remainder().is_empty() {
        return Err(ENCODING.into());
    }
    char::decode_utf16(pairs.map(|pair| read_unit([pair[0], pair[1]])))
        .collect::<Result<String, _>>()
        .map_err(|_| ENCODING.into())
}

fn import(path: &Path) -> Result<Value, String> {
    let extension = path
        .extension()
        .unwrap_or_default()
        .to_string_lossy()
        .to_ascii_lowercase();
    let markdown = match extension.as_str() {
        "rtf" | "rtfd" | "html" | "htm" | "xhtml" => {
            return Err(
                "Convert formatted documents to plain text or Markdown before importing.".into(),
            );
        }
        "md" | "markdown" | "mdown" | "mkd" => true,
        _ => false,
    };
    if !fs::metadata(path).map_err(|e| e.to_string())?.is_file() {
        return Err("Choose a regular file to import.".into());
    }
    let text = decode(&fs::read(path).map_err(|e| e.to_string())?)?;
    Ok(json!({ "text": text, "markdown": markdown }))
}

// A chooser's overwrite confirmation applies to the file that was selected.
// PDF rendering in particular can take several seconds before publication.
pub(crate) struct ExportDestination {
    path: PathBuf,
    original: Option<(u64, SystemTime)>,
}

impl ExportDestination {
    pub fn new(path: &Path) -> io::Result<Self> {
        if !path.is_absolute() || path.file_name().is_none() {
            return Err(io::Error::other("Choose an export file."));
        }
        Ok(Self {
            path: path.to_owned(),
            original: Self::stamp(path)?,
        })
    }

    fn stamp(path: &Path) -> io::Result<Option<(u64, SystemTime)>> {
        match fs::symlink_metadata(path) {
            Ok(meta) if meta.is_file() => Ok(Some((meta.len(), meta.modified()?))),
            Ok(_) => Err(io::Error::other("Choose a regular file to replace.")),
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
            Err(e) => Err(e),
        }
    }

    pub fn folder(&self) -> &Path {
        self.path
            .parent()
            .expect("an absolute file path has a parent")
    }

    pub fn publish(self, staged: TempPath) -> io::Result<()> {
        if self.original.is_none() {
            staged.persist_noclobber(&self.path)?;
        } else {
            if self.original != Self::stamp(&self.path)? {
                return Err(io::Error::other(
                    "The destination changed during export. Choose the file again.",
                ));
            }
            staged.persist(&self.path)?;
        }
        Ok(())
    }
}

fn write_export(path: &Path, text: &str) -> io::Result<()> {
    let destination = ExportDestination::new(path)?;
    // Never truncate the writer's old copy if staging or syncing fails.
    let mut staged = NamedTempFile::new_in(destination.folder())?;
    staged.write_all(text.as_bytes())?;
    staged.as_file().sync_all()?;
    destination.publish(staged.into_temp_path())
}

pub(crate) fn dispatch(op: &str, args: &Value, selection: Option<&Path>) -> Result<Value, String> {
    if selection.is_some_and(|p| !p.is_absolute()) {
        return Err("Choose an absolute file path.".into());
    }
    match (op, selection) {
        ("import", None) => Ok(Value::Null),
        ("import", Some(path)) => import(path),
        ("export" | "exportInteractive", None) => Ok(Value::Bool(false)),
        ("export" | "exportInteractive", Some(path)) => {
            write_export(path, content(op, args)?).map_err(|e| e.to_string())?;
            Ok(Value::Bool(true))
        }
        _ => Err("Unknown file operation.".into()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn portable_titles_preserve_graphemes_and_leave_room_for_extensions() {
        assert_eq!(
            export_name("\r\n \u{2028} .COM¹.note.\nbody", false),
            "_COM¹.note"
        );
        assert_eq!(export_name("...", false), "Untitled letter");
        assert_eq!(export_name("a/b:%?", false), "a-b---");
        assert_eq!(
            export_name(&"e\u{301}".repeat(90), false),
            "e\u{301}".repeat(64)
        );
        assert_eq!(export_name(&"🌱".repeat(80), false), "🌱".repeat(60));
    }

    #[test]
    fn pdf_chooser_distinguishes_text_only_and_budgets_for_its_suffix() {
        for args in [
            json!({"body":"Note"}),
            json!({"body":"Note", "textOnly":false}),
        ] {
            assert_eq!(
                dialog("exportPDF", &args).unwrap(),
                (4, Some("Note.pdf".into()))
            );
        }
        let args = json!({"body":"🌱".repeat(80), "textOnly":true});
        assert_eq!(
            dialog("exportPDF", &args).unwrap(),
            (7, Some(format!("{} (Text Only).pdf", "🌱".repeat(57))))
        );
        let blank = json!({"body":"", "textOnly":true});
        assert_eq!(
            dialog("exportPDF", &blank).unwrap(),
            (7, Some("Untitled letter (Text Only).pdf".into()))
        );
    }

    #[test]
    fn import_decodes_boms_and_rejects_invalid_data() {
        assert_eq!(decode(b"\xef\xbb\xbfHi").unwrap(), "Hi");
        assert_eq!(decode(b"\xff\xfeH\0i\0").unwrap(), "Hi");
        assert_eq!(decode(b"\xfe\xff\0H\0i").unwrap(), "Hi");
        for bytes in [b"\xff\xfeH".as_slice(), b"\xfe\xff\xd8\x00", b"\xff"] {
            assert!(decode(bytes).is_err());
        }
    }

    #[test]
    fn round_trip_and_cancellation_use_only_the_selected_path() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("Note.MD");
        let args = json!({"body":"Note", "markdown":true, "text":"# Hello 🌱", "path":path});
        assert_eq!(
            dialog("export", &args).unwrap(),
            (2, Some("Note.md".into()))
        );
        assert_eq!(dispatch("export", &args, None).unwrap(), false);
        assert!(!path.exists());
        assert!(dispatch("export", &args, Some(Path::new("relative.md"))).is_err());
        assert_eq!(dispatch("export", &args, Some(&path)).unwrap(), true);
        assert_eq!(
            dispatch("import", &Value::Null, Some(&path)).unwrap(),
            json!({"text":"# Hello 🌱", "markdown":true})
        );
        assert_eq!(dispatch("import", &args, None).unwrap(), Value::Null);
        let rtf = json!({"body":"Note", "rtf":true, "text":"{\\rtf1 Hello}"});
        assert_eq!(
            dialog("export", &rtf).unwrap(),
            (6, Some("Note.rtf".into()))
        );
        let html = json!({"html":"<!doctype html>"});
        assert_eq!(
            dialog("exportInteractive", &html).unwrap(),
            (3, Some("A letter for you.html".into()))
        );
        let dest = dir.path().join("copy.HTML");
        fs::write(&dest, "older copy").unwrap();
        dispatch("exportInteractive", &html, Some(&dest)).unwrap();
        assert_eq!(fs::read_to_string(&dest).unwrap(), "<!doctype html>");
        assert!(import(&dest).is_err());
    }

    #[cfg(unix)]
    #[test]
    fn export_refuses_links() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("letter");
        let link = dir.path().join("link");
        fs::write(&path, "original").unwrap();
        std::os::unix::fs::symlink(&path, &link).unwrap();
        assert!(write_export(&link, "replacement").is_err());
        assert_eq!(fs::read_to_string(link).unwrap(), "original");
    }
}
