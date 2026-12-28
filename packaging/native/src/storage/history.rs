use super::*;

struct Snapshot {
    path: PathBuf,
    stamp: u64,
    keep: bool,
}

fn same(a: &Value, b: &Value) -> bool {
    ["text", "formatting", "privateTitle", "seal"]
        .iter()
        .all(|k| a.get(k) == b.get(k))
}

fn lost_writing(before: &str, after: &str) -> bool {
    let written = |s: &str| s.split('\x0c').filter(|p| !p.trim().is_empty()).count();
    after.encode_utf16().count() * 4 <= before.encode_utf16().count() * 3
        || written(after) < written(before)
}

impl Library {
    fn history(&self, id: &str, create: bool) -> Result<Vec<Snapshot>> {
        let history = self.root.join("History");
        let folder = history.join(id);
        for dir in [&history, &folder] {
            if !create && !dir.try_exists()? {
                return Ok(vec![]);
            }
            directory(dir, create)?;
        }
        let mut files = vec![];
        for entry in fs::read_dir(folder)? {
            let path = entry?.path();
            let Some((value, suffix)) = path
                .file_name()
                .and_then(|n| n.to_str())
                .and_then(|s| s.split_once('.'))
            else {
                continue;
            };
            let Ok(stamp @ 1..=999_999_999_999_999) = value.parse::<u64>() else {
                continue;
            };
            if value == stamp.to_string() && matches!(suffix, "keep.json" | "json") {
                files.push(Snapshot {
                    keep: suffix == "keep.json",
                    path,
                    stamp,
                });
            }
        }
        files.sort_by_key(|s| std::cmp::Reverse(s.stamp));
        Ok(files)
    }

    // The outgoing backup is one revision behind the current primary. Keep
    // two independent groups so rapid autosaves never evict all checkpoints.
    pub(super) fn archive(&self, id: &str, bytes: &[u8], current: &Value) -> Result<()> {
        let Ok(prior) = decode(bytes, id) else {
            return write(&recovery(&self.root, id, "damaged")?, bytes, None);
        };
        let text = prior["text"].as_str().unwrap_or_default();
        if text.trim().is_empty() || same(&prior, current) {
            return Ok(());
        }
        let files = self.history(id, true)?;
        if let Some(latest) = files.first() {
            if read(&latest.path)?.as_deref() == Some(bytes) {
                return Ok(());
            }
        }
        let now = DateTime::<Utc>::from(SystemTime::now()).timestamp_millis() as u64;
        let stamp = now.max(files.first().map_or(1, |s| s.stamp + 1));
        let last = files.iter().find(|s| s.keep).map_or(0, |s| s.stamp);
        let keep = stamp - last >= 300_000
            || lost_writing(text, current["text"].as_str().unwrap_or_default());
        let ext = if keep { "keep.json" } else { "json" };
        write(
            &self
                .root
                .join("History")
                .join(id)
                .join(format!("{stamp}.{ext}")),
            bytes,
            None,
        )?;
        for old in files.iter().filter(|s| s.keep == keep).skip(9) {
            if let Ok(Some(data)) = read(&old.path) {
                if decode(&data, id).is_ok() {
                    remove(&old.path)?;
                }
            }
        }
        Ok(())
    }

    pub(super) fn versions(&self, id: &str) -> Result<Value> {
        let path = self.path(id, false);
        let backup = path.with_extension("json.bak");
        let mut current = match read(&path)?.and_then(|b| decode(&b, id).ok()) {
            Some(page) => page,
            None => decode(&read(&backup)?.context("The letter is unavailable.")?, id)?,
        };
        let mut pages = vec![];
        let mut warnings = vec![];
        let mut sources = vec![backup];
        match self.history(id, false) {
            Ok(files) => sources.extend(files.into_iter().map(|s| s.path)),
            Err(e) => warnings.push(e.to_string()),
        }
        for file in sources {
            match read(&file).and_then(|b| b.map(|v| decode(&v, id)).transpose()) {
                Ok(Some(page))
                    if !page["text"].as_str().unwrap_or_default().trim().is_empty()
                        && !same(&page, &current) =>
                {
                    current = page.clone();
                    pages.push(page);
                }
                Err(_) => warnings.push(format!(
                    "Could not read the saved version at {}. Its file was kept.",
                    file.display()
                )),
                _ => (),
            }
        }
        Ok(json!({"pages":pages,"warnings":warnings}))
    }

    pub(super) fn remove_history(&self, id: &str) -> Result<()> {
        let files = self.history(id, false)?;
        for file in &files {
            if let Some(data) = read(&file.path)? {
                decode(&data, id)?;
            }
        }
        for file in files {
            remove(&file.path)?;
        }
        let dir = self.root.join("History").join(id);
        if dir.try_exists()? && fs::read_dir(&dir)?.next().is_none() {
            fs::remove_dir(dir)?;
        }
        Ok(())
    }
}
