using System.Security.Cryptography;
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
            CheckPhotoStorage(Path.Combine(sandbox, "photo-storage"));
            CheckPhotoArrival(Path.Combine(sandbox, "photo-first"));
            CheckPartialLoad(Path.Combine(sandbox, "letter-first"), savesBeforeArrival: 2);
            CheckPartialLoad(Path.Combine(sandbox, "late-load"), savesBeforeArrival: 0);
            CheckPartialPhotoOrder(Path.Combine(sandbox, "photo-order"));
            CheckPartialBackup(Path.Combine(sandbox, "photo-backup"));
            CheckPartialCopy(Path.Combine(sandbox, "photo-copy"));
            CheckExternalRestore(Path.Combine(sandbox, "synced"));
            CheckLocate(Path.Combine(sandbox, "offline"));
        }
        finally { Directory.Delete(sandbox, true); }
        Console.WriteLine("Passed library compatibility, recovery, relocation, conflict and retention checks.");
    }

    private static string Tracking(Library store) => Path.Combine(store.Location, ".inkrail-unused-photos-v1.json");

    private static void AgeUnusedPhoto(Library store, string hash, int days)
    {
        string path = Tracking(store);
        var dates = JsonSerializer.Deserialize<Dictionary<string, long>>(File.ReadAllBytes(path))!;
        Check(dates.ContainsKey(hash), "Cleanup did not start a grace period for the unused photo.");
        dates[hash] = DateTimeOffset.UtcNow.AddDays(-days).ToUnixTimeSeconds();
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(dates));
    }

    private static void CheckPhotoVersions(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        var id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow.AddDays(-100);
        // The storage host treats the rendered JPEG as opaque data.
        byte[] jpeg = new byte[256 * 1024];
        jpeg[0] = 0xff;
        string hash = Convert.ToHexStringLower(SHA256.HashData(jpeg));
        JsonElement Photo(string caption) => Json(new { id, text = "", createdAt = stamp, modifiedAt = stamp,
            polaroids = new[] { new { sheet = 0, jpeg, caption } } });
        var first = Photo("Before");
        var edit = Photo("After");
        var key = Json(new { id });
        string file = Path.Combine(store.Location, "Photos", hash + ".jpg");
        Check(Json(store.Dispatch("save", first))[0].GetString() == hash &&
              File.ReadAllBytes(file).SequenceEqual(jpeg), "A rendered photo was not stored by its hash.");
        File.SetLastWriteTimeUtc(file, stamp.UtcDateTime);
        var saved = File.GetLastWriteTimeUtc(file);
        store.Dispatch("save", Json(new { id, text = "", createdAt = stamp, modifiedAt = stamp,
            polaroids = new[] { new { sheet = 0, sha256 = hash, caption = "After" } } }));
        store.Dispatch("save", Json(new { id, text = "", createdAt = stamp, modifiedAt = stamp }));
        store.Dispatch("save", Json(new { id, text = "Typed", createdAt = stamp, modifiedAt = stamp }));
        Check(File.GetLastWriteTimeUtc(file) == saved, "A caption change rewrote a photo.");
        foreach (var path in Directory.GetFiles(store.Location, "*.json*", SearchOption.AllDirectories))
            Check(new FileInfo(path).Length < 1024 && !File.ReadAllText(path).Contains("\"jpeg\""),
                "A primary, backup or history snapshot embedded JPEG data.");
        string moved = Directory.CreateDirectory(Path.Combine(profile, "moved")).FullName;
        store.Relocate(moved);
        var reopened = new Library(profile);
        reopened.Boot();
        var versions = Json(reopened.Dispatch("versions", key)).GetProperty("pages");
        Check(versions.GetArrayLength() == 2 && JsonElement.DeepEquals(versions[0], edit) &&
              JsonElement.DeepEquals(versions[1], first), "An edit or deletion lost a photo-only draft.");
        reopened.Dispatch("trash", key);
        reopened.Dispatch("cleanup", default);
        string photo = Path.Combine(moved, "Photos", hash + ".jpg");
        Check(File.Exists(photo), "A trashed letter's history lost a photo.");
        File.WriteAllBytes(Path.Combine(moved, "Recently Deleted", id + ".trashinfo"),
            JsonSerializer.SerializeToUtf8Bytes(new { version = 1, id, deletedAt = stamp.ToUnixTimeSeconds() }));
        reopened.Dispatch("cleanup", default);
        Check(File.Exists(photo), "An expired history's photo was deleted on the first scan.");
        AgeUnusedPhoto(reopened, hash, 31);
        reopened.Dispatch("cleanup", default);
        Check(!File.Exists(photo) && File.Exists(file), "An expired history's photo was kept or the old library changed.");
    }

    private static void CheckPhotoStorage(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow;
        var key = Json(new { id });
        string path = Path.Combine(store.Location, "Letters", id + ".json");
        string photos = Path.Combine(store.Location, "Photos");
        byte[] jpeg = [1, 2, 3];
        var hash = Convert.ToHexStringLower(SHA256.HashData(jpeg));
        string file = Path.Combine(photos, hash + ".jpg");
        var inline = new { sheet = 0, jpeg, caption = "Print" };
        var reference = new { sheet = 0, sha256 = hash, caption = "Print" };
        JsonElement Letter(params object[] polaroids) =>
            Json(new { id, text = "My letter", createdAt = stamp, modifiedAt = stamp, polaroids,
                formatting = new[] { new { location = 0, length = 2, emphasis = 1 } },
                seal = new { text = "June", shape = "round", color = "navy" } });
        var legacy = Letter(inline);
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(legacy));
        store = new Library(profile);
        Check(JsonElement.DeepEquals(Json(store.Boot()).GetProperty("pages")[0], legacy), "An inline letter failed to open.");
        store.Dispatch("save", legacy);
        var compact = Letter(reference);
        var saved = File.ReadAllBytes(path);
        Check(JsonElement.DeepEquals(JsonSerializer.Deserialize<JsonElement>(saved), compact) &&
              JsonElement.DeepEquals(JsonSerializer.Deserialize<JsonElement>(File.ReadAllBytes(path + ".bak")), legacy),
              "Saving a legacy letter lost its backup or failed to externalize its photo.");

        File.Delete(file);
        Check(Json(store.Dispatch("save", compact)).GetProperty("needPhotoData").GetBoolean() &&
              saved.SequenceEqual(File.ReadAllBytes(path)), "A missing photo displaced the saved revision.");
        store.Dispatch("save", legacy);
        var mixed = Letter(reference, new { sheet = 0, jpeg, caption = "Another" });
        var hashes = Json(store.Dispatch("save", mixed));
        Check(hashes.GetArrayLength() == 2 && hashes[0].GetString() == hash && hashes[1].GetString() == hash &&
              Directory.GetFiles(photos).Length == 1, "A mixed save changed the order or duplicated a photo.");
        store.Dispatch("trash", key);
        store.Dispatch("cleanup", default);
        Check(JsonElement.DeepEquals(Json(store.Dispatch("restore", key)),
              Letter(inline, new { sheet = 0, jpeg, caption = "Another" })), "Restore did not expand photo references.");

        File.WriteAllBytes(file, [9, 9, 9]);
        var damaged = Json(new Library(profile).Boot());
        Check(damaged.GetProperty("pages")[0].GetProperty("text").GetString() == "My letter" &&
              !damaged.GetProperty("pages")[0].TryGetProperty("polaroids", out _) &&
              damaged.GetProperty("warnings").GetArrayLength() > 0, "A changed photo hid text or went undetected.");
        MustFail(() => store.Dispatch("save", legacy));
        Check(File.ReadAllBytes(file)[0] == 9, "A damaged photo was overwritten.");
        File.WriteAllBytes(file, jpeg);

        string unusedHash = Convert.ToHexStringLower(SHA256.HashData(new byte[] { 4, 5, 6 }));
        string unused = Path.Combine(photos, unusedHash + ".jpg");
        File.WriteAllBytes(unused, [4, 5, 6]);
        string recovery = Directory.CreateDirectory(Path.Combine(store.Location, "Recovery")).FullName;
        string conflict = Path.Combine(recovery, id + ".conflict");
        File.WriteAllBytes(conflict, JsonSerializer.SerializeToUtf8Bytes(Letter(new { sheet = 0, sha256 = unusedHash })));
        store.Dispatch("cleanup", default);
        Check(File.Exists(unused), "A photo used only in Recovery was removed.");
        File.WriteAllText(conflict, "{");
        store.Dispatch("cleanup", default);
        Check(File.Exists(unused), "An unreadable recovery file allowed destructive cleanup.");
        File.Move(conflict, conflict + ".icloud");
        store.Dispatch("cleanup", default);
        Check(File.Exists(unused), "A cloud placeholder allowed destructive cleanup.");
        File.Delete(conflict + ".icloud");
        store.Dispatch("cleanup", default);
        Check(File.Exists(unused), "A new cleanup candidate was immediately deleted.");
        AgeUnusedPhoto(store, unusedHash, 31);
        File.WriteAllText(conflict, "{");
        store.Dispatch("cleanup", default);
        Check(File.Exists(unused), "An incomplete scan collected a photo after its grace period.");
        File.Delete(conflict);
        store.Dispatch("cleanup", default);
        Check(!File.Exists(unused) && File.Exists(file), "Photo cleanup failed to distinguish used and unused photos.");

        var unsafePath = new { sheet = 0, sha256 = "../" + hash };
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(Letter(unsafePath, reference)));
        var badReference = Json(new Library(profile).Boot());
        Check(JsonElement.DeepEquals(badReference.GetProperty("pages")[0], legacy) &&
              badReference.GetProperty("warnings").GetArrayLength() > 0,
              "An invalid photo path hid writing or a valid photo.");
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(Letter(Enumerable.Repeat<object>(reference, 9).ToArray())));
        Check(Json(new Library(profile).Boot()).GetProperty("pages")[0].GetProperty("polaroids").GetArrayLength() == 8,
              "An oversized reference list expanded past the Polaroid limit.");
    }

    private static void CheckPhotoArrival(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow.AddDays(-100);
        byte[] jpeg = [1, 5, 7];
        string hash = Convert.ToHexStringLower(SHA256.HashData(jpeg));
        string photos = Directory.CreateDirectory(Path.Combine(store.Location, "Photos")).FullName;
        string file = Path.Combine(photos, hash + ".jpg");
        string path = Path.Combine(store.Location, "Letters", id + ".json");
        File.WriteAllBytes(file, jpeg);
        File.SetLastWriteTimeUtc(file, stamp.UtcDateTime);
        store = new Library(profile);
        store.Boot();
        Check(File.Exists(file), "Startup deleted a synced JPEG before its letter arrived.");
        AgeUnusedPhoto(store, hash, 29);
        store.Dispatch("cleanup", default);
        Check(File.Exists(file), "An orphan expired early.");
        AgeUnusedPhoto(store, hash, 31);
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(new { id, text = "Late", createdAt = stamp, unavailablePhotoSheets = "stale",
            modifiedAt = stamp, polaroids = new[] { new { sheet = 0, sha256 = hash, caption = "Late print" } } }));
        var opened = Json(new Library(profile).Boot()).GetProperty("pages")[0];
        Check(!opened.TryGetProperty("unavailablePhotoSheets", out _) && opened.GetProperty("polaroids")[0].GetProperty("jpeg").GetBytesFromBase64()
              .SequenceEqual(jpeg) && !File.Exists(Tracking(store)), "A new reference did not cancel photo cleanup.");

        File.Delete(path);
        store.Dispatch("cleanup", default);
        AgeUnusedPhoto(store, hash, 31);
        Directory.Move(photos, photos + ".offline");
        store.Dispatch("cleanup", default);
        Check(!File.Exists(Tracking(store)), "A missing Photos folder kept a stale grace period.");
        Directory.Move(photos + ".offline", photos);
        store.Dispatch("cleanup", default);
        foreach (var date in new[] { -1L, 0L, DateTimeOffset.UtcNow.AddDays(1).ToUnixTimeSeconds() })
        {
            File.WriteAllBytes(Tracking(store), JsonSerializer.SerializeToUtf8Bytes(new Dictionary<string, long> { [hash] = date }));
            store.Dispatch("cleanup", default);
            var dates = JsonSerializer.Deserialize<Dictionary<string, long>>(File.ReadAllBytes(Tracking(store)))!;
            Check(File.Exists(file) && Math.Abs(dates[hash] - DateTimeOffset.UtcNow.ToUnixTimeSeconds()) < 5,
                "An invalid first-observed time did not restart the grace period.");
        }
        AgeUnusedPhoto(store, hash, 31);
        new Library(profile).Boot();
        Check(!File.Exists(file) && !File.Exists(Tracking(store)), "An expired orphan survived a complete scan on restart.");
    }

    private static void CheckPartialLoad(string profile, int savesBeforeArrival)
    {
        var store = new Library(profile);
        store.Boot();
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow;
        byte[] visible = [4, 7, 2], delayed = [1, 3, 9];
        string hash = Convert.ToHexStringLower(SHA256.HashData(delayed));
        string other = Convert.ToHexStringLower(SHA256.HashData(visible));
        string path = Path.Combine(store.Location, "Letters", id + ".json");
        string photos = Directory.CreateDirectory(Path.Combine(store.Location, "Photos")).FullName;
        File.WriteAllBytes(Path.Combine(photos, other + ".jpg"), visible);
        var references = new[] { new { sheet = 0, sha256 = hash, caption = "First" },
            new { sheet = 0, sha256 = other, caption = "Visible" }, new { sheet = 1, sha256 = hash, caption = "Last" } };
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(new { id, text = "One\fTwo", createdAt = stamp,
            modifiedAt = stamp, polaroids = references }));
        store = new Library(profile);
        var opened = Json(store.Boot());
        var partial = opened.GetProperty("pages")[0];
        Check(opened.GetProperty("warnings").GetArrayLength() > 0 &&
              JsonElement.DeepEquals(partial.GetProperty("unavailablePhotoSheets"), Json(new[] { 0, 1 })) &&
              partial.GetProperty("polaroids").GetArrayLength() == 1, "A partial load failed to reserve missing photo slots.");
        var key = Json(new { id });
        if (savesBeforeArrival > 0)
        {
            store.Dispatch("trash", key);
            partial = Json(store.Dispatch("restore", key));
            Check(JsonElement.DeepEquals(partial.GetProperty("unavailablePhotoSheets"), Json(new[] { 0, 1 })),
                  "Restore lost unresolved photos.");
        }
        var print = partial.GetProperty("polaroids")[0];
        JsonElement Edit(int i, int count = 1) => Json(new { id, text = $"Edit {i}\fTwo", createdAt = stamp, modifiedAt = stamp,
            unavailablePhotoSheets = new[] { 0, 1 }, polaroids = Enumerable.Repeat(print, count).ToArray() });
        MustFail(() => store.Dispatch("save", Edit(0, 7)));
        for (int i = 0; i <= savesBeforeArrival; i++)
        {
            if (i == savesBeforeArrival)
            {
                File.WriteAllBytes(Path.Combine(photos, hash + ".jpg"), delayed);
                store.Dispatch("versions", key);
                store.Dispatch("list", Json(new { trash = false }));
            }
            var ack = Json(store.Dispatch("save", Edit(i)));
            var saved = JsonSerializer.Deserialize<JsonElement>(File.ReadAllBytes(path));
            Check(ack.GetArrayLength() == 1 && ack[0].GetString() == other &&
                  !saved.TryGetProperty("unavailablePhotoSheets", out _) &&
                  JsonElement.DeepEquals(saved.GetProperty("polaroids"), Json(references)),
                  "A partial save changed print order, captions, sheet, file references or desk acknowledgement.");
        }
        // A page insertion moves the second unavailable print. Invalid hints
        // and subsequent saves by a client without hints must keep that move.
        store.Dispatch("save", Json(new { id, text = "One\fInserted\fTwo", createdAt = stamp, modifiedAt = stamp,
            unavailablePhotoSheets = new[] { 0, 2 }, polaroids = new[] { print } }));
        store.Dispatch("save", Json(new { id, text = "One\fInserted\fTwo", createdAt = stamp, modifiedAt = stamp,
            unavailablePhotoSheets = new[] { 1, 99 }, polaroids = new[] { print } }));
        store.Dispatch("save", Json(new { id, text = "One\fInserted\fTwo", createdAt = stamp, modifiedAt = stamp,
            unavailablePhotoSheets = new[] { 2, 0 }, polaroids = new[] { print } }));
        store.Dispatch("save", Json(new { id, text = "One\fInserted\fTwo", createdAt = stamp, modifiedAt = stamp,
            polaroids = new[] { print } }));
        var shifted = JsonSerializer.Deserialize<JsonElement>(File.ReadAllBytes(path)).GetProperty("polaroids");
        Check(shifted[0].GetProperty("sheet").GetInt32() == 0 && shifted[0].GetProperty("caption").GetString() == "First" &&
              shifted[2].GetProperty("sheet").GetInt32() == 2 && shifted[2].GetProperty("caption").GetString() == "Last",
              "A hidden photo failed to follow a sheet edit or accepted invalid sheet hints.");
        store.Dispatch("save", Edit(savesBeforeArrival));
        var next = savesBeforeArrival > 0 ? new Library(profile) : store;
        var current = Json(next.Boot()).GetProperty("pages")[0];
        Check(current.GetProperty("text").GetString() == $"Edit {savesBeforeArrival}\fTwo" &&
              current.GetProperty("polaroids").GetArrayLength() == 3 && !current.TryGetProperty("unavailablePhotoSheets", out _),
              "The late photo did not return to the edited letter.");
        next.Dispatch("save", Json(new { id, text = "No photos", createdAt = stamp, modifiedAt = stamp }));
        Check(!Json(new Library(profile).Boot()).GetProperty("pages")[0].TryGetProperty("polaroids", out _),
              "A deliberate photo removal after a complete reload was ignored.");
    }

    private static void CheckPartialPhotoOrder(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow;
        string path = Path.Combine(store.Location, "Letters", id + ".json");
        string photos = Directory.CreateDirectory(Path.Combine(store.Location, "Photos")).FullName;
        byte[] Bytes(char name) => [(byte)name, 2, 3];
        string Hash(char name) => Convert.ToHexStringLower(SHA256.HashData(Bytes(name)));
        string FileName(char name) => Path.Combine(photos, Hash(name) + ".jpg");
        JsonElement Print(char name, int sheet) => Json(new { sheet, jpeg = Bytes(name), caption = name.ToString() });
        JsonElement Reference(char name, int sheet) => Json(new { sheet, sha256 = Hash(name), caption = name.ToString() });
        JsonElement Open() => Json(store.Boot()).GetProperty("pages")[0];
        var expected = Json(new[] { Print('A', 0), Print('C', 0), Print('B', 1), Print('D', 1) });

        // D is still syncing on the second sheet. Adding C on the first
        // sheet must not insert D ahead of B on the second sheet.
        store.Dispatch("save", Json(new { id, text = "One\fTwo", createdAt = stamp, modifiedAt = stamp,
            polaroids = new[] { Print('A', 0), Print('B', 1), Print('D', 1) } }));
        File.Delete(FileName('D'));
        var partial = Open();
        var visible = partial.GetProperty("polaroids");
        store.Dispatch("save", Json(new { id, text = "One\fTwo", createdAt = stamp, modifiedAt = stamp,
            unavailablePhotoSheets = partial.GetProperty("unavailablePhotoSheets"),
            polaroids = new[] { visible[0], Print('C', 0), visible[1] } }));
        File.WriteAllBytes(FileName('D'), Bytes('D'));
        Check(JsonElement.DeepEquals(Open().GetProperty("polaroids"), expected),
              "Adding a photo to an earlier sheet reordered another sheet's prints.");

        // A different device can receive an older, interleaved array before
        // B and C arrive. The editor always sends the hints in sheet order.
        File.WriteAllBytes(path, JsonSerializer.SerializeToUtf8Bytes(new { id, text = "One\fTwo", createdAt = stamp,
            modifiedAt = stamp, polaroids = new[] { Reference('A', 0), Reference('B', 1), Reference('C', 0), Reference('D', 1) } }));
        File.Delete(FileName('B'));
        File.Delete(FileName('C'));
        partial = Open();
        Check(JsonElement.DeepEquals(partial.GetProperty("unavailablePhotoSheets"), Json(new[] { 0, 1 })),
              "The host supplied missing photos in a different order from the editor.");
        store.Dispatch("save", Json(new { id, text = "Edited\fTwo", createdAt = stamp, modifiedAt = stamp,
            unavailablePhotoSheets = new[] { 0, 1 }, polaroids = partial.GetProperty("polaroids") }));
        File.WriteAllBytes(FileName('B'), Bytes('B'));
        File.WriteAllBytes(FileName('C'), Bytes('C'));
        Check(JsonElement.DeepEquals(Open().GetProperty("polaroids"), expected),
              "A text-only edit during sync moved a photo or its caption to a different sheet.");
    }

    private static void CheckPartialBackup(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        string id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow;
        byte[] jpeg = [2, 9, 4];
        string hash = Convert.ToHexStringLower(SHA256.HashData(jpeg));
        string backup = Path.Combine(store.Location, "Letters", id + ".json.bak");
        File.WriteAllBytes(backup, JsonSerializer.SerializeToUtf8Bytes(new { id, text = "", createdAt = stamp,
            modifiedAt = stamp, polaroids = new[] { new { sheet = 0, sha256 = hash, caption = "Only print" } } }));
        store = new Library(profile);
        var recovered = Json(store.Boot()).GetProperty("pages")[0];
        Check(recovered.GetProperty("unavailablePhotoSheets")[0].GetInt32() == 0 &&
              !recovered.TryGetProperty("polaroids", out _), "A missing photo-only backup did not open.");
        string moved = Directory.CreateDirectory(Path.Combine(profile, "moved")).FullName;
        store.Relocate(moved);
        store.Dispatch("save", Json(new { id, text = "Added text", createdAt = stamp, modifiedAt = stamp }));
        string photos = Directory.CreateDirectory(Path.Combine(moved, "Photos")).FullName;
        File.WriteAllBytes(Path.Combine(photos, hash + ".jpg"), jpeg);
        var loaded = Json(new Library(profile).Boot()).GetProperty("pages")[0];
        Check(loaded.GetProperty("text").GetString() == "Added text" &&
              loaded.GetProperty("polaroids")[0].GetProperty("caption").GetString() == "Only print",
              "An edit after recovery and relocation dropped the only photo reference.");
    }

    private static void CheckPartialCopy(string profile)
    {
        var store = new Library(profile);
        store.Boot();
        var id = Guid.NewGuid().ToString("D").ToUpperInvariant();
        var stamp = DateTimeOffset.UtcNow;
        byte[] jpeg = [1, 3, 4];
        string hash = Convert.ToHexStringLower(SHA256.HashData(jpeg));
        JsonElement Photo(string caption) => Json(new { id, text = "", privateTitle = "Private", createdAt = stamp,
            modifiedAt = stamp, polaroids = new[] { new { sheet = 0, jpeg, caption } } });
        store.Dispatch("save", Photo("First"));
        store.Dispatch("save", Photo("Second"));
        store.Dispatch("save", Json(new { id, text = "Current", createdAt = stamp, modifiedAt = stamp }));
        string file = Path.Combine(store.Location, "Photos", hash + ".jpg");
        File.Delete(file);
        var versions = Json(store.Dispatch("versions", Json(new { id }))).GetProperty("pages");
        Check(versions.GetArrayLength() == 2, "Missing photos hid distinct photo-only versions.");
        var versionKey = versions[0].GetProperty("versionKey").GetString();
        MustFail(() => store.Dispatch("copyVersion", Json(new { id, versionKey = "stale" })));
        store.Dispatch("save", Json(new { id, text = "Updated", createdAt = stamp, modifiedAt = stamp }));
        var copy = Json(store.Dispatch("copyVersion", Json(new { id, versionKey })));
        var newID = copy.GetProperty("id").GetString();
        Check(newID != id && copy.GetProperty("unavailablePhotoSheets")[0].GetInt32() == 0 &&
              copy.GetProperty("privateTitle").GetString() == "Private" && !copy.TryGetProperty("versionKey", out _),
              "Opening an earlier version after backup rotation failed to create a separate copy.");
        store.Dispatch("save", Json(new { id = newID, text = "New draft", createdAt = stamp, modifiedAt = stamp }));
        File.WriteAllBytes(file, jpeg);
        var reopened = Json(new Library(profile).Boot()).GetProperty("pages").EnumerateArray();
        Check(reopened.Single(p => p.GetProperty("id").GetString() == newID).GetProperty("polaroids")[0]
                .GetProperty("caption").GetString() == "Second" &&
              reopened.Single(p => p.GetProperty("id").GetString() == id).GetProperty("text").GetString() == "Updated",
              "The earlier version lost its photo or changed the original letter.");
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
