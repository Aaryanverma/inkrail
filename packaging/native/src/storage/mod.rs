//! On-disk compatibility with Library.cs. The preview is deliberately confined
//! to its own profile until both native hosts pass the release checks.
mod files;
mod history;
#[cfg(test)]
mod tests;
mod trash;

use anyhow::{bail, ensure, Context, Result};
use chrono::{DateTime, SecondsFormat, Utc};
use files::*;
use serde_json::{json, Value};
use std::{
    collections::{BTreeSet, HashMap},
    fs,
    path::{Path, PathBuf},
    time::SystemTime,
};

#[derive(Default)]
struct Revision {
    primary: Option<Hash>,
    recovered: Option<Hash>,
}

pub(crate) struct Library {
    profile: PathBuf,
    root: PathBuf,
    settings: Value,
    settings_hash: Option<Hash>,
    revisions: HashMap<String, Revision>,
    available: bool,
}

fn letter_id(id: &str) -> Result<String> {
    // This string becomes a path component. Only accept Guid's D format.
    ensure!(
        id.len() == 36
            && id.bytes().enumerate().all(|(i, b)| {
                if matches!(i, 8 | 13 | 18 | 23) {
                    b == b'-'
                } else {
                    b.is_ascii_hexdigit()
                }
            }),
        "Invalid letter ID."
    );
    Ok(id.to_ascii_uppercase())
}

fn page_id(page: &Value) -> Result<String> {
    letter_id(page["id"].as_str().context("Missing letter ID.")?)
}

fn date(value: &Value, epoch: i64) -> Result<DateTime<Utc>> {
    if let Some(s) = value.as_str() {
        return Ok(DateTime::parse_from_rfc3339(s)?.to_utc());
    }
    let seconds = value.as_f64().context("Invalid letter date.")? + epoch as f64;
    ensure!(
        (-62135596800.0..253402300800.0).contains(&seconds),
        "Invalid letter date."
    );
    DateTime::from_timestamp_micros((seconds * 1e6).round() as i64).context("Invalid letter date.")
}

fn decode(bytes: &[u8], id: &str) -> Result<Value> {
    let mut page: Value = serde_json::from_slice(bytes)?;
    ensure!(
        page_id(&page)? == id && page["text"].is_string(),
        "Unrecognized letter or mismatched ID for {id}."
    );
    for field in ["createdAt", "modifiedAt"] {
        // Legacy Foundation dates count seconds since 2001. New dates use ISO 8601.
        let stamp = date(&page[field], 978307200)?;
        if !page[field].is_string() {
            page[field] = stamp.to_rfc3339_opts(SecondsFormat::AutoSi, true).into();
        }
    }
    Ok(page)
}

fn ids(folder: &Path) -> Result<BTreeSet<String>> {
    let mut result = BTreeSet::new();
    for entry in fs::read_dir(folder)? {
        let name = entry?.file_name();
        let Some((prefix, suffix)) = name.to_str().and_then(|s| s.split_once('.')) else {
            continue;
        };
        if matches!(suffix, "json" | "json.bak" | "transfer") {
            if let Ok(id) = letter_id(prefix) {
                result.insert(id);
            }
        }
    }
    Ok(result)
}

impl Library {
    pub(crate) fn new(profile: &Path) -> Result<Self> {
        ensure!(profile.is_absolute(), "Use an absolute preview profile.");
        directory(profile, true)?;
        Ok(Self {
            profile: profile.into(),
            root: profile.join("Library"),
            settings: json!({}),
            settings_hash: None,
            revisions: HashMap::new(),
            available: false,
        })
    }

    fn folder(&self, deleted: bool) -> PathBuf {
        self.root.join(if deleted {
            "Recently Deleted"
        } else {
            "Letters"
        })
    }

    fn path(&self, id: &str, deleted: bool) -> PathBuf {
        self.folder(deleted).join(format!("{id}.json"))
    }

    fn folders(&self, create: bool) -> Result<()> {
        directory(&self.profile, false)?;
        for dir in [&self.root, &self.folder(false), &self.folder(true)] {
            directory(dir, create)?;
        }
        Ok(())
    }

    fn preferences(&self) -> PathBuf {
        self.profile.join("preferences.json")
    }

    fn boot(&mut self) -> Result<Value> {
        let prefs = read(&self.preferences())?;
        if let Some(raw) = &prefs {
            let settings: Value = serde_json::from_slice(raw)?;
            ensure!(settings.is_object(), "Expected a settings object.");
            ensure!(
                settings["libraryLocation"].is_null() || settings["libraryLocation"] == "",
                "The preview cannot use a custom library. Open it in the released app."
            );
            self.settings = settings;
            self.settings_hash = Some(hash(raw));
        }
        self.folders(true)?;
        let (_, warnings) = self.cleanup()?;
        let list = self.list(false)?;
        self.available = true;
        Ok(
            json!({"available":true, "settings":self.settings, "path":self.root,
            "pages":list["pages"], "warnings":list["warnings"], "trashWarning":warnings.join("\n")}),
        )
    }

    fn settings(&mut self, args: &Value) -> Result<()> {
        let path = self.preferences();
        let mut next = self.settings.clone();
        let prefs = args["preferences"]
            .as_object()
            .context("Missing preferences.")?;
        if !next["preferences"].is_object() {
            next["preferences"] = json!({});
        }
        for (name, value) in prefs {
            next["preferences"][name] = value.clone();
        }
        next["selectedID"] = args["selectedID"].clone();
        let bytes = serde_json::to_vec(&next)?;
        let old = read(&path)?.as_deref().map(hash);
        ensure!(
            old == self.settings_hash,
            "Preferences changed on disk. Reopen Inkrail before saving."
        );
        let previous = old
            .map(|_| recovery(&self.root, "preferences", "previous"))
            .transpose()?;
        write(&path, &bytes, previous.as_deref())?;
        self.settings_hash = Some(hash(&bytes));
        self.settings = next;
        if let Some(file) = previous {
            if read(&file)?.as_deref().map(hash) == old {
                remove(&file)?;
            }
        }
        Ok(())
    }

    fn load(
        &mut self,
        id: &str,
        deleted: bool,
        warnings: &mut Vec<String>,
    ) -> Result<Option<Value>> {
        self.reconcile(id)?;
        let path = self.path(id, deleted);
        let main = read(&path)?;
        let mut revision = Revision {
            primary: main.as_deref().map(hash),
            recovered: None,
        };
        let page = match main.as_deref().and_then(|b| decode(b, id).ok()) {
            Some(p) => p,
            None => {
                let backup = read(&path.with_extension("json.bak"))?;
                if main.is_none() && backup.is_none() {
                    return Ok(None);
                }
                let page = backup
                    .as_deref()
                    .and_then(|b| decode(b, id).ok())
                    .with_context(|| format!("Could not read the letter {id} or its backup."))?;
                warnings.push(format!("Opened the previous saved copy of {id}."));
                revision.recovered = backup.as_deref().map(hash);
                page
            }
        };
        if !deleted {
            self.revisions.entry(id.to_owned()).or_insert(revision);
        }
        Ok(Some(page))
    }

    fn list(&mut self, deleted: bool) -> Result<Value> {
        let mut pages = vec![];
        let mut warnings = vec![];
        for id in ids(&self.folder(deleted))? {
            match self.load(&id, deleted, &mut warnings) {
                Ok(Some(page)) => pages.push(page),
                Ok(None) => (),
                Err(e) => warnings.push(e.to_string()),
            }
        }
        pages.sort_by_cached_key(|p| std::cmp::Reverse(date(&p["modifiedAt"], 0).ok()));
        Ok(json!({"pages":pages, "warnings":warnings}))
    }

    fn verify(&self, id: &str, previous: Option<&[u8]>) -> Result<()> {
        let known = self.revisions.get(id);
        let changed = "The saved copy changed. Export your edits and reopen Inkrail.";
        ensure!(previous.map(hash) == known.and_then(|r| r.primary), changed);
        if let Some(recovered) = known.and_then(|r| r.recovered) {
            let backup = self.path(id, false).with_extension("json.bak");
            ensure!(
                read(&backup)?.as_deref().map(hash) == Some(recovered),
                changed
            );
        }
        Ok(())
    }

    fn save(&mut self, page: &Value) -> Result<()> {
        let id = page_id(page)?;
        let bytes = serde_json::to_vec(page)?;
        decode(&bytes, &id)?;
        self.reconcile(&id)?;
        let path = self.path(&id, false);
        let backup = path.with_extension("json.bak");
        let previous = read(&path)?;
        self.verify(&id, previous.as_deref())?;
        let deleted = self.path(&id, true);
        ensure!(
            !exists(&deleted)?
                && !exists(&deleted.with_extension("json.bak"))?
                && (self.revisions.contains_key(&id) || !exists(&backup)?),
            "A letter with this ID already exists."
        );
        let displaced = match previous.as_deref() {
            None => None,
            Some(raw) => match decode(raw, &id) {
                Ok(current) => {
                    if let Some(prior) = read(&backup)? {
                        self.archive(&id, &prior, &current)?;
                    }
                    Some(backup)
                }
                Err(_) => Some(recovery(&self.root, &id, "damaged")?),
            },
        };
        write(&path, &bytes, displaced.as_deref())?;
        self.revisions.insert(
            id.clone(),
            Revision {
                primary: Some(hash(&bytes)),
                recovered: None,
            },
        );
        if let Some(file) = displaced {
            let actual = read(&file)?.context("The previous copy disappeared.")?;
            if Some(&actual) != previous.as_ref() {
                let conflict = recovery(&self.root, &id, "conflict")?;
                write(&conflict, &actual, None)?;
                bail!("Your edits were saved. Another version changed during the save and was preserved at {}.", conflict.display());
            }
        }
        Ok(())
    }

    pub(crate) fn dispatch(&mut self, op: &str, args: &Value) -> Result<Value> {
        if op == "boot" {
            ensure!(!self.available, "The library is already open.");
            return Ok(self.boot().unwrap_or_else(|e| {
                json!({"available":false,
                "settings":self.settings,"path":self.root,"error":e.to_string()})
            }));
        }
        ensure!(self.available, "The library is unavailable.");
        self.folders(false)?;
        match op {
            "settings" => self.settings(args)?,
            "save" => self.save(args)?,
            "list" => {
                return self.list(args["trash"].as_bool().context("Missing list selection.")?)
            }
            "versions" => return self.versions(&page_id(args)?),
            "cleanup" => {
                let (removed, warnings) = self.cleanup()?;
                return Ok(json!({"removedIDs":removed,"warnings":warnings}));
            }
            "trash" => {
                self.transfer(&page_id(args)?, true)?;
            }
            "restore" => {
                let id = page_id(args)?;
                ensure!(
                    !self.revisions.contains_key(&id) || args["replacingOpenLetter"] == true,
                    "The saved copy changed. Export your edits and reopen Inkrail."
                );
                return self.transfer(&id, false);
            }
            _ => bail!("Unknown library operation: {op}"),
        }
        Ok(Value::Null)
    }
}
