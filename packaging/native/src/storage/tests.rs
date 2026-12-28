use super::*;
use chrono::TimeDelta;

const ID: &str = "AC5A9801-9D66-4329-96D3-D54A693E208C";

fn page(text: &str) -> Value {
    json!({"id": ID, "text":text, "modifiedAt":"2023-01-01T00:00:00Z",
        "createdAt":"2023-01-01T00:00:00Z"})
}

fn open(dir: &Path) -> Library {
    let mut library = Library::new(dir).unwrap();
    let boot = library.dispatch("boot", &Value::Null).unwrap();
    assert_eq!(boot["available"], true, "{boot}");
    library
}

#[test]
fn strict_ids_dates_and_legacy_foundation_timestamps() {
    let dir = tempfile::tempdir().unwrap();
    let mut library = open(dir.path());
    let mut letter = page("January");
    for id in ["../A", "00000000-0000-0000-0000-00000000000/", "å"] {
        letter["id"] = id.into();
        assert!(library.save(&letter).is_err());
    }
    letter["id"] = ID.to_lowercase().into();
    letter["createdAt"] = (-1e25).into();
    assert!(library.save(&letter).is_err());
    letter["createdAt"] = 0.into();
    letter["modifiedAt"] = 0.5.into();
    library.save(&letter).unwrap();
    let pages = library.list(false).unwrap();
    assert_eq!(pages["pages"][0]["createdAt"], "2001-01-01T00:00:00Z");
    assert_eq!(pages["pages"][0]["modifiedAt"], "2001-01-01T00:00:00.500Z");
}

#[test]
fn unreadable_primary_preserves_damaged_bytes_and_valid_backup() {
    let dir = tempfile::tempdir().unwrap();
    let mut library = open(dir.path());
    library.save(&page("original")).unwrap();
    library.save(&page("second")).unwrap();
    let path = library.path(ID, false);
    fs::write(&path, b"damaged").unwrap();
    let mut recovered = open(dir.path());
    let loaded = recovered.list(false).unwrap();
    assert_eq!(loaded["pages"][0], page("original"));
    assert_eq!(loaded["warnings"].as_array().unwrap().len(), 1);
    recovered.save(&page("repaired")).unwrap();
    let mut files = fs::read_dir(library.root.join("Recovery")).unwrap();
    assert_eq!(
        fs::read(files.next().unwrap().unwrap().path()).unwrap(),
        b"damaged"
    );
    assert_eq!(
        recovered.versions(ID).unwrap()["pages"][0],
        page("original")
    );
}

#[test]
fn changed_backup_or_external_save_cannot_be_adopted_by_a_stale_writer() {
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    a.save(&page("one")).unwrap();
    let mut b = open(dir.path());
    a.save(&page("two")).unwrap();
    b.list(false).unwrap();
    b.versions(ID).unwrap();
    assert!(b.save(&page("overwrite")).is_err());
    assert!(b.transfer(ID, true).is_err());
    let active = a.path(ID, false);
    fs::write(&active, b"bad").unwrap();
    let mut c = open(dir.path());
    fs::write(active.with_extension("json.bak"), b"changed").unwrap();
    assert!(c.save(&page("repair")).is_err());
    assert_eq!(fs::read(&active).unwrap(), b"bad");
}

#[test]
fn restoring_over_an_open_buffer_requires_consent_and_adopts_the_latest_revision() {
    let dir = tempfile::tempdir().unwrap();
    let mut first = open(dir.path());
    first.save(&page("first")).unwrap();
    let mut other = open(dir.path());
    other.save(&page("external")).unwrap();
    other.transfer(ID, true).unwrap();
    assert!(first.dispatch("restore", &json!({"id":ID})).is_err());
    assert!(first.save(&page("stale")).is_err());
    let restored = first
        .dispatch("restore", &json!({"id":ID,"replacingOpenLetter":true}))
        .unwrap();
    assert_eq!(restored, page("external"));
    first.save(&page("new")).unwrap();
    first.save(&page("newer")).unwrap();
    assert_eq!(first.versions(ID).unwrap()["pages"][0], page("new"));
}

#[test]
fn interrupted_transfer_follows_the_primary_and_never_clobbers_a_conflict() {
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    a.save(&page("a")).unwrap();
    a.save(&page("b")).unwrap();
    a.write_receipt(ID, SystemTime::now().into()).unwrap();
    fs::write(a.marker(ID), b"trash-v1").unwrap();
    let active = a.path(ID, false).with_extension("json.bak");
    let deleted = a.path(ID, true).with_extension("json.bak");
    fs::rename(&active, &deleted).unwrap();
    let mut b = open(dir.path());
    assert!(
        active.is_file() && !deleted.exists() && !a.marker(ID).exists() && !a.receipt(ID).exists()
    );
    assert_eq!(b.versions(ID).unwrap()["pages"][0], page("a"));
    fs::write(&deleted, b"conflict").unwrap();
    assert!(b.transfer(ID, true).is_err());
    assert_eq!(fs::read(&deleted).unwrap(), b"conflict");
}

#[test]
fn deletion_before_creation_resets_retention_and_damaged_copies_do_not_expire() {
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    for text in ["first", "draft", "final"] {
        a.save(&page(text)).unwrap();
    }
    a.transfer(ID, true).unwrap();
    let now = DateTime::from_timestamp(1750000000, 0).unwrap();
    let mut warnings = vec![];
    a.write_receipt(ID, DateTime::<Utc>::UNIX_EPOCH).unwrap();
    assert!(!a.expire(ID, now, &mut warnings).unwrap());
    assert_eq!(warnings.len(), 1);
    assert!(!a
        .expire(ID, now + TimeDelta::days(29), &mut warnings)
        .unwrap());
    let backup = a.path(ID, true).with_extension("json.bak");
    let bytes = fs::read(&backup).unwrap();
    fs::write(&backup, b"broken").unwrap();
    assert!(a
        .expire(ID, now + TimeDelta::days(31), &mut warnings)
        .is_err());
    assert!(a.path(ID, true).exists());
    fs::write(&backup, bytes).unwrap();
    assert!(a
        .expire(ID, now + TimeDelta::days(31), &mut warnings)
        .unwrap());
    assert!(
        !a.path(ID, true).exists()
            && !a.receipt(ID).exists()
            && !a.root.join("History").join(ID).exists()
    );
}

#[test]
fn rapid_autosaves_retain_pre_deletion_checkpoint_and_bound_history() {
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    let mut original = page("Dear June,\u{c}🌷 Closing");
    original["seal"] = json!({"text":"June","shape":"round","color":"navy"});
    a.save(&original).unwrap();
    a.save(&page("")).unwrap();
    for n in 1..=32 {
        a.save(&page(&"x".repeat(n))).unwrap();
    }
    let entries = a.versions(ID).unwrap();
    let pages = entries["pages"].as_array().unwrap();
    assert_eq!(pages.last(), Some(&original));
    assert_eq!(pages[0], page(&"x".repeat(31)));
    assert_eq!(pages.len(), 12);
}

#[test]
fn preview_never_follows_a_preference_into_a_real_library() {
    let dir = tempfile::tempdir().unwrap();
    let external = tempfile::tempdir().unwrap();
    let prefs = json!({"libraryLocation":external.path()});
    fs::write(dir.path().join("preferences.json"), prefs.to_string()).unwrap();
    let mut a = Library::new(dir.path()).unwrap();
    assert_eq!(
        a.dispatch("boot", &Value::Null).unwrap()["available"],
        false
    );
    assert!(a.dispatch("save", &page("unexpected")).is_err());
    assert!(a.dispatch("settings", &json!({"preferences":{}})).is_err());
    assert_eq!(fs::read_dir(external.path()).unwrap().count(), 0);
}

#[cfg(unix)]
#[test]
fn reject_symlinks_in_storage() {
    use std::os::unix::fs::symlink;
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    let outside = dir.path().join("other");
    fs::write(&outside, "outside").unwrap();
    symlink(&outside, a.path(ID, false)).unwrap();
    assert!(a.save(&page("not outside")).is_err());
    assert_eq!(fs::read_to_string(outside).unwrap(), "outside");
}

#[test]
fn legacy_deletion_without_a_journal_does_not_resurrect_the_backup() {
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    a.save(&page("before")).unwrap();
    a.save(&page("after")).unwrap();
    a.transfer(ID, true).unwrap();
    let active = a.path(ID, false).with_extension("json.bak");
    let deleted = a.path(ID, true).with_extension("json.bak");
    fs::rename(&deleted, &active).unwrap();
    let mut b = open(dir.path());
    assert_eq!(b.list(false).unwrap()["pages"], json!([]));
    assert!(deleted.is_file() && !active.exists());
    b.transfer(ID, false).unwrap();
    fs::rename(&active, &deleted).unwrap();
    let c = open(dir.path());
    assert_eq!(c.versions(ID).unwrap()["pages"], json!([page("before")]));
    assert!(active.is_file() && !deleted.exists());
}

#[test]
fn malformed_settings_and_unseen_preference_edits_are_never_overwritten() {
    let dir = tempfile::tempdir().unwrap();
    let mut a = open(dir.path());
    let settings = json!({"preferences":{"nightMode":true},"selectedID":ID});
    a.settings(&settings).unwrap();
    fs::write(a.preferences(), b"{broken").unwrap();
    assert!(a.settings(&settings).is_err());
    let mut b = Library::new(dir.path()).unwrap();
    assert_eq!(
        b.dispatch("boot", &Value::Null).unwrap()["available"],
        false
    );
    assert!(b.dispatch("settings", &settings).is_err());
    assert_eq!(fs::read(b.preferences()).unwrap(), b"{broken");
}
