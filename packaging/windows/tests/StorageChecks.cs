using System.Text.Json;
using Inkrail.Windows;

// Exercise the same storage service used by the WebView2 host, on a disposable profile.
internal static class StorageChecks
{
    private static JsonElement Json(object? value) => JsonSerializer.SerializeToElement(value);
    private static void Check(bool value, string reason)
    {
        if (!value) throw new InvalidOperationException(reason);
    }

    private static void MustFail(Action operation)
    {
        try { operation(); }
        catch (IOException) { return; }
        throw new InvalidOperationException("This operation should have preserved the existing files and failed.");
    }

    public static async Task Main()
    {
        await ReleaseChecks.Run();
        string sandbox = Directory.CreateTempSubdirectory("Inkrail-storage-").FullName;
        try
        {
            CheckStorage(sandbox);
            CheckVersions(Path.Combine(sandbox, "versions"));
            CheckPhotoVersions(Path.Combine(sandbox, "photos"));
            CheckExternalRestore(Path.Combine(sandbox, "synced"));
            CheckLocate(Path.Combine(sandbox, "offline"));
        }
        finally { Directory.Delete(sandbox, true); }
        Console.WriteLine("Passed library compatibility, recovery, relocation, conflict and retention checks.");
    }

    private static void CheckPhotoVersions(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        var id = Guid.NewGuid();
        var stamp = DateTimeOffset.UtcNow;
        // The storage host treats the rendered JPEG as opaque data.
        JsonElement Photo(string caption) => Json(new { id, text = "", createdAt = stamp, modifiedAt = stamp,
            polaroids = new[] { new { sheet = 0, jpeg = "opaque", caption } } });
        var first = Photo("Before");
        var edit = Photo("After");
        store.Dispatch("save", first);
        store.Dispatch("save", edit);
        store.Dispatch("save", Json(new { id, text = "", createdAt = stamp, modifiedAt = stamp }));
        var reopened = new Library(profile);
        reopened.Boot();
        var versions = Json(reopened.Dispatch("versions", Json(new { id }))).GetProperty("pages");
        Check(versions.GetArrayLength() == 2 && JsonElement.DeepEquals(versions[0], edit) &&
              JsonElement.DeepEquals(versions[1], first), "An edit or deletion lost a photo-only draft.");
    }

    private static void CheckVersions(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        var id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var key = Json(new { id });
        var stamp = DateTimeOffset.UtcNow.AddDays(-100);
        JsonElement Letter(string text) => Json(new { id, text, createdAt = stamp, modifiedAt = stamp });
        void Save(string text) => store.Dispatch("save", Letter(text));
        JsonElement Versions() => Json(store.Dispatch("versions", key));
        const string text = "Dear June,\f🌷 Closing";
        var original = Json(new { id, text, createdAt = stamp, modifiedAt = stamp, privateTitle = "Personal",
            formatting = new[] { new { location = 0, length = 4, emphasis = 1 } },
            seal = new { text = "June", shape = "round", color = "navy" } });
        store.Dispatch("save", original);
        Save("");
        Save("x");
        store = new Library(profile);
        var current = Json(store.Boot()).GetProperty("pages");
        Check(current.GetArrayLength() == 1 && current[0].GetProperty("text").GetString() == "x",
              "Older versions changed the active letter on restart.");
        var versions = Versions().GetProperty("pages");
        Check(versions.GetArrayLength() == 1 && versions[0].GetRawText() == JsonSerializer.Serialize(original),
              "Delete and type lost the original writing, formatting or seal.");
        for (int i = 2; i <= 35; i++) Save(new string('x', i));
        versions = Versions().GetProperty("pages");
        Check(versions[0].GetProperty("text").GetString() == new string('x', 34) &&
              versions[versions.GetArrayLength()-1].GetProperty("text").GetString() == text,
              "Typing displaced the pre-deletion version or broke ordering.");
        for (int i = 0; i < 12; i++)
        {
            Save($"Another draft {i}");
            Save("");
        }
        Save("Final");
        string moved = Directory.CreateDirectory(Path.Combine(profile, "moved")).FullName;
        store.Relocate(moved);
        string folder = Path.Combine(moved, "History", id);
        Check(Directory.GetFiles(folder).Length == 20 && Directory.GetFiles(folder, "*.keep.json").Length == 10,
              "History bounds failed or the library move missed a version.");
        string damaged = Path.Combine(folder, "100.json");
        File.WriteAllText(damaged, "damaged");
        var report = Versions();
        Check(report.GetProperty("warnings").GetArrayLength() == 1 &&
              report.GetProperty("pages")[0].GetProperty("text").GetString() == "Another draft 11",
              "A damaged version hid other drafts.");
        File.Delete(damaged);
        store.Dispatch("trash", key);
        MustFail(() => Versions());
        store.Dispatch("restore", key);
        Check(Versions().GetProperty("pages").GetArrayLength() == 20, "Restore lost previous versions.");
        store.Dispatch("trash", key);
        File.WriteAllBytes(Path.Combine(moved, "Recently Deleted", id + ".trashinfo"),
            JsonSerializer.SerializeToUtf8Bytes(new { version = 1, id, deletedAt = stamp.ToUnixTimeSeconds() }));
        store.Dispatch("cleanup", default);
        Check(!Directory.Exists(folder), "Expired writing survived in History.");
    }

    private static void CheckLocate(string profile)
    {
        var desk = new Library(profile);
        desk.Boot();
        var stamp = DateTimeOffset.UtcNow;
        var id = Guid.NewGuid();
        var letter = new { id, text = "Original", createdAt = stamp, modifiedAt = stamp };
        desk.Dispatch("save", Json(letter));
        var source = Directory.CreateDirectory(Path.Combine(profile, "custom")).FullName;
        desk.Relocate(source);
        string target = Path.Combine(profile, "moved");
        Directory.Move(source, target);
        var offline = new Library(profile);
        Check(!Json(offline.Boot()).GetProperty("available").GetBoolean(), "Missing library opened as empty.");
        var pending = Guid.NewGuid();
        var drafts = Json(new[] { pending });
        MustFail(() => offline.Locate(profile, drafts));
        MustFail(() => offline.Locate(target, Json(new[] { id })));
        Check(offline.Location == desk.Location && !Directory.Exists(source), "A failed choice changed the missing library.");
        var loaded = Json(offline.Locate(target, drafts));
        Check(loaded.GetProperty("pages")[0].GetProperty("text").GetString() == "Original", "Missing original after Locate.");
        offline.Dispatch("save", Json(new { id = pending, text = "Offline draft", createdAt = stamp, modifiedAt = stamp }));
        MustFail(() => offline.Locate(target, drafts));
        Check(Json(new Library(profile).Boot()).GetProperty("pages").GetArrayLength() == 2, "Offline draft was lost.");
    }

    private static void CheckExternalRestore(string profile)
    {
        var desk = new Library(profile);
        desk.Boot();
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var key = Json(new { id });
        var createdAt = DateTimeOffset.UtcNow.AddDays(-1);
        JsonElement Letter(string text) => Json(new { id, text, createdAt, modifiedAt = createdAt });
        desk.Dispatch("save", Letter("Old draft"));
        var external = new Library(profile);
        external.Boot();
        external.Dispatch("save", Letter("Newer passage"));
        external.Dispatch("trash", key);
        MustFail(() => desk.Dispatch("restore", key));
        MustFail(() => desk.Dispatch("save", Letter("Unsaved edit")));
        var restored = Json(desk.Dispatch("restore", Json(new { id, replacingOpenLetter = true })));
        var text = restored.GetProperty("text").GetString();
        Check(text == "Newer passage", "Restore did not return the revision it installed.");
        desk.Dispatch("save", Letter(text + "X"));
        desk.Dispatch("save", Letter(text + "XY"));
        var reopened = Json(new Library(profile).Boot());
        string backup = Path.Combine(desk.Location, "Letters", id + ".json.bak");
        Check(reopened.GetProperty("pages")[0].GetProperty("text").GetString() == "Newer passageXY" &&
              JsonDocument.Parse(File.ReadAllBytes(backup)).RootElement.GetProperty("text").GetString() == "Newer passageX",
              "The restored version did not survive two saves and a restart.");
    }

    private static void CheckStorage(string sandbox)
    {
        string profile = Path.Combine(sandbox, "profile");
        var store = new Library(profile);
        Check(Json(store.Boot()).GetProperty("available").GetBoolean(), "First launch failed.");
        string original = store.Location;
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        string date = DateTimeOffset.UtcNow.AddDays(-100).ToOffset(TimeSpan.FromHours(5.5)).ToString("O");
        JsonElement Letter(string text) => Json(new { id, text, privateTitle = "My letter", createdAt = date, modifiedAt = date,
            formatting = new[] { new { location = 0, length = 1, emphasis = 1 } } });
        var key = Json(new { id });
        string page = Path.Combine(original, "Letters", id + ".json");
        store.Dispatch("save", Letter("One"));
        store.Dispatch("save", Letter("Two"));
        Check(JsonDocument.Parse(File.ReadAllBytes(page + ".bak")).RootElement.GetProperty("text").GetString() == "One", "Missing previous revision.");

        File.WriteAllText(page, "broken JSON");
        store = new Library(profile);
        var recovered = Json(store.Boot());
        Check(recovered.GetProperty("pages")[0].GetProperty("text").GetString() == "One", "Backup recovery failed.");
        Check(recovered.GetProperty("warnings").GetArrayLength() > 0, "Backup recovery was silent.");
        store.Dispatch("save", Letter("Three"));
        Check(Directory.GetFiles(Path.Combine(original, "Recovery")).Any(file => File.ReadAllText(file) == "broken JSON"),
              "The damaged primary was discarded.");

        File.WriteAllBytes(page, JsonSerializer.SerializeToUtf8Bytes(Letter("External edit")));
        store.Dispatch("versions", key);
        // Restoring another letter refreshes the list while the loaded editor retains its old text.
        store.Dispatch("list", Json(new { trash = false }));
        MustFail(() => store.Dispatch("save", Letter("Unseen change")));
        MustFail(() => store.Dispatch("trash", key));
        store = new Library(profile);
        store.Boot();
        store.Dispatch("settings", Json(new { preferences = new { typewriterSound = "office" }, selectedID = id }));
        var anotherWindow = new Library(profile);
        anotherWindow.Boot();
        string dest = Directory.CreateDirectory(OperatingSystem.IsLinux()
            ? Path.Combine(profile, "library") : Path.Combine(sandbox, "custom library")).FullName;
        string chosen = dest;
        if (!OperatingSystem.IsWindows())
        {
            chosen = Path.Combine(sandbox, "linked destination");
            Directory.CreateSymbolicLink(chosen, dest);
        }
        store.Relocate(chosen);
        if (chosen != dest) File.Delete(chosen);
        MustFail(() => anotherWindow.Dispatch("save", Letter("Edit in a stale window")));
        string moved = Path.Combine(dest, "Letters", id + ".json");
        Check(File.ReadAllBytes(page).SequenceEqual(File.ReadAllBytes(moved)), "Relocation changed the letter.");
        Check(File.Exists(moved + ".bak"), "Relocation missed the backup.");
        store = new Library(profile);
        var reopened = Json(store.Boot());
        Check(reopened.GetProperty("available").GetBoolean() &&
              reopened.GetProperty("settings").GetProperty("selectedID").GetString() == id,
              "The custom library or selection was lost.");
        store.Dispatch("save", Letter("Saved after reopening"));
        Check(JsonDocument.Parse(File.ReadAllBytes(moved)).RootElement.GetProperty("text").GetString() == "Saved after reopening",
              "The reopened library did not write to the verified destination.");

        store.Dispatch("trash", key);
        string trash = Path.Combine(dest, "Recently Deleted");
        string trashed = Path.Combine(trash, id + ".json");
        string receipt = Path.Combine(trash, id + ".trashinfo");
        Check(File.Exists(trashed) && File.Exists(trashed + ".bak") && File.Exists(receipt), "Incomplete trash transfer.");
        // Simulate interruption while restoring, just after moving the backup.
        File.WriteAllText(Path.Combine(trash, id + ".transfer"), "restore-v1");
        File.Move(trashed + ".bak", moved + ".bak");
        store = new Library(profile);
        store.Boot();
        var deleted = Json(store.Dispatch("list", Json(new { trash = true }))).GetProperty("pages");
        Check(deleted.GetArrayLength() == 1 && File.Exists(trashed + ".bak"), "Interrupted restore split the pair.");
        store.Dispatch("restore", key);
        Check(File.Exists(moved) && !File.Exists(receipt), "Restore did not clear the receipt.");
        store.Dispatch("trash", key);
        // A pre-journal release could leave the backup behind in Letters.
        File.Move(trashed + ".bak", moved + ".bak");
        store = new Library(profile);
        Check(Json(store.Boot()).GetProperty("pages").GetArrayLength() == 0 && File.Exists(trashed + ".bak"),
              "An interrupted legacy delete appeared as an active letter.");
        File.Delete(receipt);
        store.Dispatch("cleanup", default);
        Check(File.Exists(trashed) && File.Exists(receipt), "A legacy deleted letter did not receive a grace period.");
        File.WriteAllBytes(receipt, JsonSerializer.SerializeToUtf8Bytes(new { id, deletedAt = 1 }));
        store.Dispatch("cleanup", default);
        Check(File.Exists(trashed), "A malformed deletion record expired a letter.");
        foreach (var deletedAt in new[] { 0.0, -1e25, 1e25, DateTimeOffset.UtcNow.AddDays(-101).ToUnixTimeSeconds() })
        {
            File.WriteAllBytes(receipt, JsonSerializer.SerializeToUtf8Bytes(new { version = 1, id, deletedAt }));
            var repaired = Json(store.Dispatch("cleanup", default));
            Check(repaired.GetProperty("warnings").GetArrayLength() > 0 && File.Exists(trashed) && File.Exists(trashed + ".bak"),
                  "An impossible deletion date failed to protect both saved copies and warn the writer.");
            double replacement = JsonDocument.Parse(File.ReadAllBytes(receipt)).RootElement.GetProperty("deletedAt").GetDouble();
            Check(Math.Abs(replacement - DateTimeOffset.UtcNow.ToUnixTimeSeconds()) < 5,
                  "An impossible deletion date did not receive a new restore window.");
        }
        // Old hosts stored whole seconds. Fractional creation in the same
        // second, including an explicit timezone offset, is valid.
        var sameSecond = DateTimeOffset.Parse(date).ToUnixTimeSeconds();
        File.WriteAllBytes(receipt, JsonSerializer.SerializeToUtf8Bytes(new { version = 1, id, deletedAt = sameSecond }));
        var expired = Json(store.Dispatch("cleanup", default));
        Check(expired.GetProperty("removedIDs")[0].GetString() == id && !File.Exists(trashed + ".bak") && !File.Exists(receipt),
              "Retention left part of an expired letter.");
        Check(File.Exists(page), "Cleaning trash touched the former library.");

        Directory.Move(dest, dest + ".offline");
        store = new Library(profile);
        Check(!Json(store.Boot()).GetProperty("available").GetBoolean() && !Directory.Exists(dest),
              "A disconnected library was silently recreated.");
        string settings = Path.Combine(profile, "preferences.json");
        File.WriteAllText(settings, "{invalid settings");
        store = new Library(profile);
        Check(!Json(store.Boot()).GetProperty("available").GetBoolean(), "Unusable settings opened the wrong library.");
        MustFail(() => store.Dispatch("settings", Json(new { preferences = new { }, selectedID = id })));
        Check(File.ReadAllText(settings) == "{invalid settings", "Unusable settings were overwritten.");
    }
}
