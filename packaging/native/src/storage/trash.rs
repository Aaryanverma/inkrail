use super::*;
use chrono::TimeDelta;

fn deletion_date(bytes: Option<&[u8]>, id: &str) -> Result<Option<DateTime<Utc>>> {
    let record: Value = bytes
        .and_then(|r| serde_json::from_slice(r).ok())
        .unwrap_or_default();
    if let Some(version) = record["version"].as_i64() {
        ensure!(version == 1, "Unrecognized deletion record version.");
    }
    if record["version"] != 1 || page_id(&record).as_deref().ok() != Some(id) {
        return Ok(None);
    }
    Ok(date(&record["deletedAt"], 0).ok())
}

impl Library {
    pub(super) fn receipt(&self, id: &str) -> PathBuf {
        self.folder(true).join(format!("{id}.trashinfo"))
    }
    pub(super) fn marker(&self, id: &str) -> PathBuf {
        self.folder(true).join(format!("{id}.transfer"))
    }

    pub(super) fn write_receipt(&self, id: &str, now: DateTime<Utc>) -> Result<()> {
        let data = json!({"version":1,"id":id,"deletedAt":now.timestamp_micros() as f64 / 1e6});
        let path = self.receipt(id);
        let old = if exists(&path)? {
            Some(recovery(&self.root, id, "trashinfo")?)
        } else {
            None
        };
        write(&path, &serde_json::to_vec(&data)?, old.as_deref())?;
        if let Some(old) = old {
            remove(&old)?;
        }
        Ok(())
    }

    pub(super) fn transfer(&mut self, id: &str, deleting: bool) -> Result<Value> {
        self.reconcile(id)?;
        let from = self.path(id, !deleting);
        let to = self.path(id, deleting);
        ensure!(
            !exists(&to)? && !exists(&to.with_extension("json.bak"))?,
            "The destination already contains this letter."
        );
        let primary = read(&from)?;
        let backup = read(&from.with_extension("json.bak"))?;
        if deleting {
            self.verify(id, primary.as_deref())?;
        }
        let (page, bytes) = match primary.as_deref().and_then(|b| decode(b, id).ok()) {
            Some(page) => (page, primary.as_deref().context("Missing letter.")?),
            None => {
                let bytes = backup
                    .as_deref()
                    .context("Neither saved copy of this letter is readable.")?;
                let page = decode(bytes, id)?;
                let damaged = if primary.is_some() {
                    Some(recovery(&self.root, id, "damaged")?)
                } else {
                    None
                };
                write(&from, bytes, damaged.as_deref())?;
                if deleting {
                    self.revisions.insert(
                        id.into(),
                        Revision {
                            primary: Some(hash(bytes)),
                            recovered: None,
                        },
                    );
                }
                (page, bytes)
            }
        };
        if deleting {
            self.write_receipt(id, SystemTime::now().into())?;
        }
        let kind = if deleting { "trash-v1" } else { "restore-v1" };
        write(&self.marker(id), kind.as_bytes(), None)?;
        let moved = (|| {
            if backup.is_some() {
                move_new(
                    &from.with_extension("json.bak"),
                    &to.with_extension("json.bak"),
                )?;
            }
            move_new(&from, &to)
        })();
        self.finish_transfer(id)?;
        moved?;
        if deleting {
            self.revisions.remove(id);
        } else {
            self.revisions.insert(
                id.into(),
                Revision {
                    primary: Some(hash(bytes)),
                    recovered: None,
                },
            );
        }
        Ok(page)
    }

    // Mirrors the managed host journal. Moving the primary commits a transfer.
    // A backup moved just before an interruption must follow the primary back.
    fn finish_transfer(&self, id: &str) -> Result<()> {
        let marker = self.marker(id);
        let Some(raw) = read(&marker)? else {
            return Ok(());
        };
        let deleting = match raw.as_slice() {
            b"trash-v1" => true,
            b"restore-v1" => false,
            _ => bail!("Unrecognized transfer at {}.", marker.display()),
        };
        let from = self.path(id, !deleting);
        let to = self.path(id, deleting);
        let pending = exists(&from)?;
        ensure!(
            pending != exists(&to)?,
            "The interrupted transfer needs attention at {}.",
            marker.display()
        );
        let moved = to.with_extension("json.bak");
        if pending && exists(&moved)? {
            move_new(&moved, &from.with_extension("json.bak"))?;
        }
        if pending == deleting {
            remove(&self.receipt(id))?;
        }
        remove(&marker)
    }

    // Before transfer journals, a crash could strand the backup on the
    // opposite side of the trash. Reunite only identifiable pairs.
    pub(super) fn reconcile(&self, id: &str) -> Result<()> {
        self.finish_transfer(id)?;
        let active = self.path(id, false);
        let deleted = self.path(id, true);
        let (is_active, is_deleted) = (exists(&active)?, exists(&deleted)?);
        if is_active == is_deleted {
            return Ok(());
        }
        let (primary, stray) = if is_active {
            (active, deleted)
        } else {
            (deleted, active)
        };
        let stray = stray.with_extension("json.bak");
        let Some(bytes) = read(&stray)? else {
            return Ok(());
        };
        let prior = decode(&bytes, id)?;
        let modified = date(&prior["modifiedAt"], 0)?;
        let current = decode(&fs::read(&primary)?, id);
        if let Ok(page) = &current {
            ensure!(
                date(&page["createdAt"], 0)? == date(&prior["createdAt"], 0)?
                    && date(&page["modifiedAt"], 0)? >= modified,
                "A split letter needs attention at {}.",
                stray.display()
            );
        }
        let backup = primary.with_extension("json.bak");
        if is_deleted {
            current?;
            let deleted_at = deletion_date(read(&self.receipt(id))?.as_deref(), id)?;
            ensure!(
                deleted_at.is_some_and(|time| time >= modified),
                "A split letter needs attention at {}.",
                stray.display()
            );
            return move_new(&stray, &backup);
        }
        match read(&backup)? {
            None => move_new(&stray, &backup),
            Some(existing) if existing == bytes => remove(&stray),
            Some(existing) if decode(&existing, id).is_err() => {
                write(&backup, &bytes, Some(&recovery(&self.root, id, "damaged")?))?;
                remove(&stray)
            }
            Some(_) => bail!("Two different backups were kept for {id}."),
        }
    }

    pub(super) fn expire(
        &self,
        id: &str,
        now: DateTime<Utc>,
        warnings: &mut Vec<String>,
    ) -> Result<bool> {
        self.reconcile(id)?;
        let path = self.path(id, true);
        let backup = path.with_extension("json.bak");
        let copies = [read(&path)?, read(&backup)?];
        if copies.iter().all(Option::is_none) {
            return Ok(false);
        }
        let active = self.path(id, false);
        ensure!(
            !exists(&active)? && !exists(&active.with_extension("json.bak"))?,
            "Both Letters and Recently Deleted contain this ID."
        );
        let mut created = DateTime::<Utc>::MIN_UTC;
        for bytes in copies.iter().flatten() {
            let page = decode(bytes, id)?;
            created = created.max(date(&page["createdAt"], 0)?);
        }
        let receipt = read(&self.receipt(id))?;
        let deleted = deletion_date(receipt.as_deref(), id)?
            .filter(|time| time.timestamp() >= created.timestamp());
        let Some(deleted) = deleted else {
            self.write_receipt(id, now.max(created))?;
            if receipt.is_some() {
                warnings.push(format!("The deletion date for {id} could not be verified. The letter has a fresh 30-day restore period."));
            }
            return Ok(false);
        };
        if now - deleted < TimeDelta::days(30) {
            return Ok(false);
        }
        self.remove_history(id)?;
        remove(&backup)?;
        remove(&path)?;
        remove(&self.receipt(id))?;
        Ok(true)
    }

    pub(super) fn cleanup(&self) -> Result<(Vec<String>, Vec<String>)> {
        let now = SystemTime::now().into();
        let mut removed = vec![];
        let mut warnings = vec![];
        for id in ids(&self.folder(true))? {
            match self.expire(&id, now, &mut warnings) {
                Ok(true) => removed.push(id),
                Ok(false) => (),
                Err(e) => warnings.push(format!("Recently Deleted kept {id}: {e}")),
            }
        }
        Ok((removed, warnings))
    }
}
