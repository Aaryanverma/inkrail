using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace Inkrail.Windows;

// The portable and Store builds share the v0.1.1 profile and letter formats.
internal sealed class Library
{
    private readonly string profile;
    private string SettingsFile => Path.Combine(profile, "preferences.json");
    private string Letters => Path.Combine(Location, "Letters");
    private string Trash => Path.Combine(Location, "Recently Deleted");
    private string Photos => Path.Combine(Location, "Photos");
    public string Location { get; private set; }

    private JsonObject settings = new();
    private string? settingsHash;
    private bool settingsReady;
    private bool available;

    private sealed record MissingPhoto(int SlotOnSheet, int Sheet, JsonElement Reference);
    private sealed record Revision(string? Primary, string? RecoveredBackup = null, List<MissingPhoto>? Missing = null);
    private readonly Dictionary<Guid, Revision> revisions = new();

    public Library(string profileDirectory)
    {
        profile = Path.GetFullPath(profileDirectory);
        Location = Path.Combine(profile, "Library");
    }

    private static string? Hash(byte[]? bytes) =>
        bytes == null ? null : Convert.ToHexString(SHA256.HashData(bytes));

    private static bool IsFile(string path)
    {
        try
        {
            var attributes = File.GetAttributes(path);
            if ((attributes & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != 0)
                throw new IOException($"Expected a regular file at {path}.");
            return true;
        }
        catch (FileNotFoundException) { return false; }
    }

    private static byte[]? ReadOptional(string path) =>
        IsFile(path) ? File.ReadAllBytes(path) : null;

    private static void RequireDirectory(string path)
    {
        var attributes = File.GetAttributes(path);
        if ((attributes & (FileAttributes.Directory | FileAttributes.ReparsePoint)) != FileAttributes.Directory)
            throw new IOException($"Expected a library folder at {path}.");
    }

    private static void CreateFolder(string path)
    {
        Directory.CreateDirectory(path);
        RequireDirectory(path);
    }

    private void CheckFolders()
    {
        RequireDirectory(Location);
        RequireDirectory(Letters);
        RequireDirectory(Trash);
    }

    // Stage on the same volume. The target is always either the old file or the complete new one.
    private static void WriteFile(string path, byte[] bytes, bool replace, string? backup = null)
    {
        string temp = Path.Combine(Path.GetDirectoryName(path)!, $".inkrail-{Guid.NewGuid():N}.tmp");
        try
        {
            using (var output = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                output.Write(bytes);
                output.Flush(true);
            }
            if (replace) File.Replace(temp, path, backup);
            else File.Move(temp, path);
        }
        finally { File.Delete(temp); }
    }

    private static JsonObject ReadObject(byte[] bytes) =>
        JsonNode.Parse(bytes) as JsonObject ?? throw new InvalidDataException("Expected a JSON object.");

    public object Boot()
    {
        var warnings = new List<string>();
        try
        {
            using var profileLock = LockPath(profile);
            Directory.CreateDirectory(profile);
            byte[]? original = ReadOptional(SettingsFile);
            settings = original == null ? new JsonObject() : ReadObject(original);
            if (settings["libraryLocation"] is JsonNode location && location.GetValue<string>() is { Length: > 0 } custom)
            {
                if (!Path.IsPathFullyQualified(custom)) throw new InvalidDataException("The saved library path must be absolute.");
                Location = Path.GetFullPath(custom);
            }
            else
            {
                CreateFolder(Location);
                CreateFolder(Letters);
                CreateFolder(Trash);
            }
            settingsHash = Hash(original);
            settingsReady = true;
            CheckFolders();
            using var guard = LockPath(Location);
            var removed = new List<string>();
            var trashWarnings = new List<string>();
            Cleanup(removed, trashWarnings);
            // A fresh desk adopts the current letters, including any late
            // photos. A list or history refresh must keep the existing editor's view.
            revisions.Clear();
            var pages = ListPages(false, warnings);
            available = true;
            return new { settings, available, path = Location, pages, warnings, trashWarning = string.Join("\n", trashWarnings) };
        }
        catch (Exception error)
        {
            available = false;
            return new { settings, available, path = Location, error = error.Message };
        }
    }

    private static readonly StringComparison PathComparison = OperatingSystem.IsWindows()
        ? StringComparison.OrdinalIgnoreCase : StringComparison.Ordinal;

    // Keep the Windows mutex name compatible with previously released hosts.
    private static IDisposable LockPath(string location)
    {
        string name = Path.TrimEndingDirectorySeparator(location);
        string key = Hash(Encoding.UTF8.GetBytes(OperatingSystem.IsWindows() ? name.ToUpperInvariant() : name))!;
        var mutex = new Mutex(false, "Inkrail-Library-" + key);
        try
        {
            try
            {
                if (!mutex.WaitOne(TimeSpan.FromSeconds(3))) throw new IOException("The library is busy.");
            }
            catch (AbandonedMutexException) { /* This thread now owns the recovered mutex. */ }
            return new LibraryLock(mutex);
        }
        catch { mutex.Dispose(); throw; }
    }

    private sealed class LibraryLock(Mutex mutex) : IDisposable
    {
        public void Dispose() { mutex.ReleaseMutex(); mutex.Dispose(); }
    }

    private static string Name(Guid id) => id.ToString("D").ToUpperInvariant();
    private string PagePath(Guid id, bool trash) => Path.Combine(trash ? Trash : Letters, Name(id) + ".json");
    private string Receipt(Guid id) => Path.Combine(Trash, Name(id) + ".trashinfo");
    private string Marker(Guid id) => Path.Combine(Trash, Name(id) + ".transfer");
    private static Guid PageID(JsonElement page) => page.GetProperty("id").GetGuid();

    private static JsonElement Decode(byte[] bytes, Guid id)
    {
        var page = JsonSerializer.Deserialize<JsonElement>(bytes);
        if (page.ValueKind != JsonValueKind.Object || !page.TryGetProperty("id", out var value) ||
            value.ValueKind != JsonValueKind.String || !value.TryGetGuid(out var actual) || actual != id ||
            !page.TryGetProperty("text", out var text) || text.ValueKind != JsonValueKind.String ||
            !page.TryGetProperty("createdAt", out var created) || !page.TryGetProperty("modifiedAt", out var modified))
            throw new InvalidDataException($"Unrecognized letter or mismatched ID for {Name(id)}.");
        var first = ReadDate(created);
        var last = ReadDate(modified);
        if (created.ValueKind == JsonValueKind.String && modified.ValueKind == JsonValueKind.String) return page;
        // Foundation's older JSON date representation counts seconds from 1 January 2001.
        var normalized = ReadObject(bytes);
        normalized["createdAt"] = first;
        normalized["modifiedAt"] = last;
        return JsonSerializer.SerializeToElement(normalized);
    }

    private static DateTimeOffset ReadDate(JsonElement date)
    {
        if (date.ValueKind == JsonValueKind.String && date.TryGetDateTimeOffset(out var time)) return time;
        if (date.ValueKind == JsonValueKind.Number && date.TryGetDouble(out double seconds)
            && seconds is >= -63113904000 and < 252423993600)
            return DateTimeOffset.FromUnixTimeSeconds(978307200).AddSeconds(seconds);
        throw new InvalidDataException("Invalid letter date.");
    }

    private static bool TryDecode(byte[]? bytes, Guid id, out JsonElement page)
    {
        page = default;
        if (bytes == null) return false;
        try { page = Decode(bytes, id); return true; }
        catch (JsonException) { return false; }
        catch (InvalidDataException) { return false; }
    }

    private static IEnumerable<Guid> PageIDs(string folder)
    {
        var ids = new HashSet<Guid>();
        foreach (var path in Directory.EnumerateFileSystemEntries(folder))
        {
            string name = Path.GetFileName(path);
            if (name.Length <= 36 || !Guid.TryParseExact(name[..36], "D", out var id)) continue;
            if (name[36..] is ".json" or ".json.bak" or ".transfer") ids.Add(id);
        }
        return ids;
    }

    private List<JsonElement> ListPages(bool trash, List<string> warnings)
    {
        var pages = new List<JsonElement>();
        foreach (var id in PageIDs(trash ? Trash : Letters))
        {
            try
            {
                Reconcile(id);
                string path = PagePath(id, trash);
                byte[]? primary = ReadOptional(path);
                string? backupHash = null;
                if (!TryDecode(primary, id, out var page))
                {
                    byte[]? backup = ReadOptional(path + ".bak");
                    if (backup == null && primary == null) continue;
                    if (!TryDecode(backup, id, out page))
                        throw new InvalidDataException($"Could not read the letter {Name(id)} or its backup.");
                    warnings.Add($"Opened the previous saved copy of {Name(id)}.");
                    backupHash = Hash(backup);
                }
                var missing = new List<MissingPhoto>();
                pages.Add(LoadPhotos(page, warnings, missing));
                if (!trash) revisions.TryAdd(id, new Revision(Hash(primary), backupHash, missing));
            }
            catch (Exception error) { warnings.Add(error.Message); }
        }
        return pages.OrderByDescending(page => page.GetProperty("modifiedAt").GetDateTimeOffset()).ToList();
    }

    private static void Changed() => throw new IOException("The saved copy changed. Export your edits and reopen Inkrail.");

    private void VerifyRevision(Guid id, string path, byte[]? primary)
    {
        revisions.TryGetValue(id, out var known);
        if (Hash(primary) != known?.Primary) Changed();
        if (known?.RecoveredBackup != null && Hash(ReadOptional(path + ".bak")) != known.RecoveredBackup) Changed();
    }

    private string RecoveryPath(Guid id, string extension)
    {
        string recovery = Path.Combine(Location, "Recovery");
        CreateFolder(recovery);
        return Path.Combine(recovery, $"{Name(id)}-{Guid.NewGuid():N}.{extension}");
    }

    // Shared with PageRepository on Mac. Order by archive time, since a
    // rename or several saves can share the same letter modification date.
    private sealed record Snapshot(string Path, long Milliseconds, bool Checkpoint);

    private string? HistoryFolder(Guid id, bool create = false)
    {
        string history = Path.Combine(Location, "History");
        string folder = Path.Combine(history, Name(id));
        foreach (var path in new[] { history, folder })
        {
            try { RequireDirectory(path); }
            catch (Exception error) when (error is DirectoryNotFoundException or FileNotFoundException)
            {
                if (!create) return null;
                CreateFolder(path);
            }
        }
        return folder;
    }

    private static List<Snapshot> Snapshots(string folder)
    {
        var files = new List<Snapshot>();
        foreach (string path in Directory.EnumerateFileSystemEntries(folder))
        {
            string name = Path.GetFileName(path);
            bool checkpoint = name.EndsWith(".keep.json", StringComparison.Ordinal);
            string suffix = checkpoint ? ".keep.json" : ".json";
            if (name.EndsWith(suffix, StringComparison.Ordinal) &&
                long.TryParse(name.AsSpan(0, name.Length - suffix.Length), out long stamp) &&
                stamp is > 0 and < 1_000_000_000_000_000 && name == stamp + suffix)
                files.Add(new Snapshot(path, stamp, checkpoint));
        }
        return files.OrderByDescending(file => file.Milliseconds).ToList();
    }

    private static bool SameContent(JsonElement a, JsonElement b)
    {
        foreach (string key in new[] { "text", "formatting", "privateTitle", "seal", "polaroids" })
        {
            if (a.TryGetProperty(key, out var first) != b.TryGetProperty(key, out var second)) return false;
            if (first.ValueKind != JsonValueKind.Undefined && !JsonElement.DeepEquals(first, second)) return false;
        }
        return true;
    }

    private static int PhotoCount(JsonElement page) =>
        page.TryGetProperty("polaroids", out var photos) && photos.ValueKind == JsonValueKind.Array
            ? photos.GetArrayLength() : 0;

    private const int MaximumPhotoCount = 8;
    private const int MaximumPhotoBytes = 256 * 1024;

    private static bool IsPhotoHash(string? hash) =>
        hash is { Length: 64 } && hash.All(c => c is >= '0' and <= '9' or >= 'a' and <= 'f');

    private static string? PhotoHash(JsonElement photo) =>
        photo.TryGetProperty("sha256", out var value) && value.ValueKind == JsonValueKind.String &&
        value.GetString() is string hash && IsPhotoHash(hash) ? hash : null;

    private static int PhotoSheet(JsonElement photo) =>
        photo.ValueKind == JsonValueKind.Object && photo.TryGetProperty("sheet", out var value) &&
        value.ValueKind == JsonValueKind.Number && value.TryGetInt32(out int sheet) ? sheet : -1;

    private string PhotoPath(string hash) => Path.Combine(Photos, hash + ".jpg");

    private FileStream? OpenPhoto(string hash)
    {
        try
        {
            RequireDirectory(Photos);
            string path = PhotoPath(hash);
            if (IsFile(path)) return File.OpenRead(path);
        }
        catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException) { }
        return null;
    }

    // Check references before committing a letter. Streaming keeps the JPEGs
    // out of the managed large object heap on ordinary text-only edits.
    private bool HasPhoto(string hash)
    {
        using var file = OpenPhoto(hash);
        return file is { Length: > 0 and <= MaximumPhotoBytes } &&
            Convert.ToHexStringLower(SHA256.HashData(file)) == hash;
    }

    private void StorePhoto(string hash, byte[] jpeg)
    {
        if (HasPhoto(hash)) return;
        CreateFolder(Photos);
        string path = PhotoPath(hash);
        if (IsFile(path)) throw new IOException($"The photo at {path} has changed. Its file was kept.");
        WriteFile(path, jpeg, false);
    }

    private static JsonObject Without(JsonElement element, string key)
    {
        var result = new JsonObject();
        foreach (var property in element.EnumerateObject())
            if (!property.NameEquals(key)) result[property.Name] = property.Value.Deserialize<JsonNode>();
        return result;
    }

    // Preserve the shape of the page outside its photos. The desk can send a
    // mix of newly rendered JPEGs and hashes returned by a previous save.
    private static string[]? PreparePhotos(ref JsonElement page, Dictionary<string, byte[]> uploads)
    {
        int count = PhotoCount(page);
        if (count == 0) return null;
        if (count > MaximumPhotoCount) throw new InvalidDataException("Too many Polaroids.");
        var hashes = new string[count];
        var photos = page.GetProperty("polaroids");
        for (int i = 0; i < count; i++)
        {
            var photo = photos[i];
            if (photo.TryGetProperty("jpeg", out var encoded))
            {
                if (encoded.ValueKind != JsonValueKind.String || !encoded.TryGetBytesFromBase64(out var jpeg) ||
                    jpeg.Length is 0 or > MaximumPhotoBytes)
                    throw new InvalidDataException("Invalid Polaroid data.");
                hashes[i] = Convert.ToHexStringLower(SHA256.HashData(jpeg));
                uploads.TryAdd(hashes[i], jpeg);
            }
            else hashes[i] = PhotoHash(photo) ?? throw new InvalidDataException("Invalid Polaroid reference.");
        }
        if (uploads.Count == 0) return hashes;
        var compact = Without(page, "polaroids");
        var refs = new JsonArray();
        for (int i = 0; i < count; i++)
        {
            var entry = Without(photos[i], "jpeg");
            entry["sha256"] = hashes[i];
            refs.Add(entry);
        }
        compact["polaroids"] = refs;
        page = JsonSerializer.SerializeToElement(compact);
        return hashes;
    }

    private byte[]? LoadPhoto(string hash)
    {
        try
        {
            using var file = OpenPhoto(hash);
            if (file is not { Length: > 0 and <= MaximumPhotoBytes }) return null;
            var data = new byte[file.Length];
            file.ReadExactly(data);
            return Convert.ToHexStringLower(SHA256.HashData(data)) == hash ? data : null;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { return null; }
    }

    // Legacy letters and exports carry inline JPEGs. Expand references only
    // for the desk, never to archive or rotate saved versions.
    private JsonElement LoadPhotos(JsonElement page, List<string>? warnings = null, List<MissingPhoto>? missing = null)
    {
        // This field is private to the desk bridge. Derive it from each read.
        if (page.TryGetProperty("unavailablePhotoSheets", out _))
            page = JsonSerializer.SerializeToElement(Without(page, "unavailablePhotoSheets"));
        if (PhotoCount(page) == 0) return page;
        missing ??= new();
        var expanded = Without(page, "polaroids");
        var photos = new JsonArray();
        // The editor returns missing slots in sheet order. Match that order
        // even for older files whose photos are interleaved across sheets.
        int previousSheet = -1, firstOnSheet = 0;
        foreach (var photo in page.GetProperty("polaroids").EnumerateArray().Take(MaximumPhotoCount).OrderBy(PhotoSheet))
        {
            if (photo.ValueKind != JsonValueKind.Object) continue;
            int sheet = PhotoSheet(photo);
            if (sheet != previousSheet)
            {
                previousSheet = sheet;
                firstOnSheet = photos.Count + missing.Count;
            }
            if (!photo.TryGetProperty("sha256", out _))
            {
                photos.Add(photo.Deserialize<JsonNode>());
                continue;
            }
            string? hash = PhotoHash(photo);
            if (hash != null && LoadPhoto(hash) is byte[] jpeg)
            {
                var entry = Without(photo, "sha256");
                entry["jpeg"] = JsonValue.Create(jpeg);
                photos.Add(entry);
            }
            else if (hash != null && sheet >= 0 && sheet <= page.GetProperty("text").GetString()!.Count(c => c == '\f'))
                missing.Add(new MissingPhoto(photos.Count + missing.Count - firstOnSheet, sheet, photo.Clone()));
            else warnings?.Add($"Invalid Polaroid reference in {Name(PageID(page))}.");
        }
        if (missing.Count > 0)
        {
            expanded["unavailablePhotoSheets"] = JsonSerializer.SerializeToNode(missing.Select(photo => photo.Sheet));
            warnings?.Add($"Some Polaroids for {Name(PageID(page))} could not be opened. " +
                          "Their places are saved. Reopen Inkrail after the Photos folder finishes syncing or is restored.");
        }
        if (photos.Count > 0) expanded["polaroids"] = photos;
        return JsonSerializer.SerializeToElement(expanded);
    }

    // The editor walks sheets in order. Descending hints would reassign
    // a hidden image to another sheet on the next autosave.
    private static bool ValidPhotoSheets(JsonElement sheets, int count, int lastSheet)
    {
        if (sheets.ValueKind != JsonValueKind.Array || sheets.GetArrayLength() != count) return false;
        int previous = 0;
        foreach (var hint in sheets.EnumerateArray())
        {
            if (hint.ValueKind != JsonValueKind.Number || !hint.TryGetInt32(out int index) ||
                index < previous || index > lastSheet) return false;
            previous = index;
        }
        return true;
    }

    // Only the photos the editor actually saw can be removed by an edit. Keep
    // unavailable references with the accepted revision until a fresh load,
    // even if their JPEGs arrive between opening the letter and saving it.
    private static JsonElement KeepMissingPhotos(JsonElement page, ref List<MissingPhoto>? missing)
    {
        bool hasSheets = page.TryGetProperty("unavailablePhotoSheets", out var sheets);
        if (missing is not { Count: > 0 } && !hasSheets) return page;
        var stored = Without(page, "unavailablePhotoSheets");
        if (missing is { Count: > 0 })
        {
            if (PhotoCount(page) + missing.Count > MaximumPhotoCount)
                throw new IOException("This letter reserves space for unavailable Polaroids. Remove a newly added photo and try saving again.");
            // Inserting a print on an earlier sheet must never displace a
            // missing print on this one. Preserve order within each sheet.
            var groups = new SortedDictionary<int, List<JsonElement>>();
            List<JsonElement> OnSheet(int index)
            {
                if (!groups.TryGetValue(index, out var group)) groups[index] = group = new();
                return group;
            }
            if (PhotoCount(page) > 0)
                foreach (var visible in page.GetProperty("polaroids").EnumerateArray())
                    OnSheet(PhotoSheet(visible)).Add(visible);
            int lastSheet = page.GetProperty("text").GetString()!.Count(c => c == '\f');
            // The desk can move sheets, but cannot supply or erase hidden hashes.
            if (hasSheets && ValidPhotoSheets(sheets, missing.Count, lastSheet))
                missing = missing.Select((photo, i) => photo with { Sheet = sheets[i].GetInt32() }).ToList();
            foreach (var photo in missing)
            {
                var entry = Without(photo.Reference, "jpeg");
                int sheet = Math.Min(photo.Sheet, lastSheet);
                entry["sheet"] = sheet;
                var group = OnSheet(sheet);
                group.Insert(Math.Min(photo.SlotOnSheet, group.Count), JsonSerializer.SerializeToElement(entry));
            }
            stored["polaroids"] = JsonSerializer.SerializeToNode(groups.Values.SelectMany(group => group));
        }
        return JsonSerializer.SerializeToElement(stored);
    }

    private static bool HasContent(JsonElement page) =>
        PhotoCount(page) > 0 || !string.IsNullOrWhiteSpace(page.GetProperty("text").GetString());

    private static bool LostWriting(JsonElement prior, JsonElement current)
    {
        if (PhotoCount(prior) > PhotoCount(current)) return true;
        string before = prior.GetProperty("text").GetString()!, after = current.GetProperty("text").GetString()!;
        if (before.Length == 0) return false;
        if (after.Length * 4L <= before.Length * 3L) return true;
        if (!before.Contains('\f')) return string.IsNullOrWhiteSpace(after);
        static int WrittenSheets(string text) => text.Split('\f').Count(sheet => !string.IsNullOrWhiteSpace(sheet));
        return WrittenSheets(after) < WrittenSheets(before);
    }

    // Archive the outgoing backup before ReplaceFile can displace it. The two
    // limits keep typing bursts from evicting pre-deletion checkpoints.
    private void Archive(Guid id, byte[] bytes, JsonElement current)
    {
        if (!TryDecode(bytes, id, out var prior))
        {
            WriteFile(RecoveryPath(id, "damaged"), bytes, false);
            return;
        }
        if (!HasContent(prior) || SameContent(prior, current)) return;
        string folder = HistoryFolder(id, create: true)!;
        var files = Snapshots(folder);
        if (files.Count > 0)
        {
            try { if (ReadOptional(files[0].Path)?.SequenceEqual(bytes) == true) return; }
            catch (IOException) { /* Keep inaccessible entries untouched. */ }
        }
        long stamp = Math.Max(DateTimeOffset.UtcNow.ToUnixTimeMilliseconds(), (files.FirstOrDefault()?.Milliseconds ?? 0) + 1);
        long lastCheckpoint = files.FirstOrDefault(file => file.Checkpoint)?.Milliseconds ?? 0;
        bool checkpoint = stamp - lastCheckpoint >= 300_000 || LostWriting(prior, current);
        string destination = Path.Combine(folder, stamp + (checkpoint ? ".keep.json" : ".json"));
        WriteFile(destination, bytes, false);
        foreach (var old in files.Where(file => file.Checkpoint == checkpoint).Skip(9))
        {
            try { if (!TryDecode(ReadOptional(old.Path), id, out _)) continue; }
            catch (IOException) { continue; }
            File.Delete(old.Path);
        }
    }

    private List<string> VersionPaths(Guid id, List<string> warnings)
    {
        var paths = new List<string> { PagePath(id, false) + ".bak" };
        try
        {
            if (HistoryFolder(id) is string folder) paths.AddRange(Snapshots(folder).Select(file => file.Path));
        }
        catch (Exception error) { warnings.Add(error.Message); }
        return paths;
    }

    private object Versions(Guid id)
    {
        string path = PagePath(id, false);
        var pages = new List<JsonElement>();
        var warnings = new List<string>();
        // Reading history cannot accept an external edit for a stale editor.
        if (!TryDecode(ReadOptional(path), id, out var current))
            current = Decode(ReadOptional(path + ".bak") ?? throw new IOException("The letter is unavailable."), id);
        var visible = LoadPhotos(current, warnings);
        foreach (var source in VersionPaths(id, warnings))
        {
            try
            {
                var data = ReadOptional(source);
                if (data == null) continue;
                var saved = Decode(data, id);
                var page = LoadPhotos(saved, warnings);
                // Two photo-only versions can look equally blank while syncing.
                // Compare their original captions and references in that case.
                bool partial = page.TryGetProperty("unavailablePhotoSheets", out _);
                bool compareSaved = partial || visible.TryGetProperty("unavailablePhotoSheets", out _);
                if (!(partial || HasContent(page)) ||
                    (compareSaved ? SameContent(saved, current) : SameContent(page, visible))) continue;
                if (partial)
                {
                    var preview = Without(page, "versionKey");
                    preview["versionKey"] = Hash(data);
                    page = JsonSerializer.SerializeToElement(preview);
                }
                pages.Add(page);
                current = saved;
                visible = page;
            }
            catch (Exception) { warnings.Add($"Could not read the saved version at {source}. Its file was kept."); }
        }
        return new { pages, warnings };
    }

    // Copy the exact version previewed, even if its backup rotated into
    // History. Only the host has the original unavailable photo references.
    private JsonElement CopyVersion(Guid id, string? key)
    {
        foreach (string source in VersionPaths(id, new()))
        {
            if (ReadOptional(source) is not byte[] data || Hash(data) != key) continue;
            var saved = Decode(data, id);
            var now = DateTimeOffset.UtcNow;
            var copy = new JsonObject { ["id"] = Name(Guid.NewGuid()), ["createdAt"] = now, ["modifiedAt"] = now };
            foreach (string field in new[] { "text", "formatting", "privateTitle", "seal", "polaroids" })
                if (saved.TryGetProperty(field, out var value)) copy[field] = value.Deserialize<JsonNode>();
            var missing = new List<MissingPhoto>();
            var page = LoadPhotos(JsonSerializer.SerializeToElement(copy), missing: missing);
            Save(page, missing);
            return page;
        }
        throw new IOException("This saved copy has changed. Reopen Earlier versions and choose a version again.");
    }

    private void RemoveHistory(Guid id)
    {
        if (HistoryFolder(id) is not string folder) return;
        foreach (var file in Snapshots(folder))
        {
            if (ReadOptional(file.Path) is not byte[] bytes) continue;
            Decode(bytes, id);
            File.Delete(file.Path);
        }
        if (!Directory.EnumerateFileSystemEntries(folder).Any()) Directory.Delete(folder);
    }

    private object? Save(JsonElement page, List<MissingPhoto>? missing = null)
    {
        Guid id = PageID(page);
        var uploads = new Dictionary<string, byte[]>();
        var hashes = PreparePhotos(ref page, uploads);
        // Acknowledge hashes only for the photos submitted by the desk.
        missing ??= revisions.GetValueOrDefault(id)?.Missing;
        page = KeepMissingPhotos(page, ref missing);
        byte[] bytes = JsonSerializer.SerializeToUtf8Bytes(page);
        Decode(bytes, id);
        // Retry with the editor's inline copy only before any mutation. A
        // revision conflict must never be mistaken for a missing photo.
        if (hashes != null && hashes.Except(uploads.Keys).Any(hash => !HasPhoto(hash)))
            return new { needPhotoData = true };
        Reconcile(id);
        string path = PagePath(id, false);
        byte[]? previous = ReadOptional(path);
        VerifyRevision(id, path, previous);
        bool hasBackup = IsFile(path + ".bak");
        if (!revisions.ContainsKey(id) && (hasBackup || IsFile(PagePath(id, true)) || IsFile(PagePath(id, true) + ".bak")))
            throw new IOException("A letter with this ID already exists.");
        foreach (var (hash, jpeg) in uploads) StorePhoto(hash, jpeg);
        // ReplaceFile captures the bytes actually displaced, including an outside edit
        // that raced with the revision check. Keep the readable .bak when repairing.
        string? displaced = null;
        if (previous != null)
        {
            if (TryDecode(previous, id, out var current))
            {
                displaced = path + ".bak";
                if (hasBackup) Archive(id, File.ReadAllBytes(displaced), current);
            }
            else displaced = RecoveryPath(id, "damaged");
        }
        WriteFile(path, bytes, previous != null, displaced);
        revisions[id] = new Revision(Hash(bytes), Missing: missing);
        if (displaced != null && Hash(ReadOptional(displaced)) != Hash(previous))
        {
            string conflict = RecoveryPath(id, "conflict");
            File.Copy(displaced, conflict);
            throw new IOException($"Your edits were saved. Another version changed during the save and was preserved at {conflict}.");
        }
        return hashes;
    }

    private void CommitSettings(JsonObject next)
    {
        if (!settingsReady) throw new IOException("The original preferences could not be read.");
        byte[]? previous = ReadOptional(SettingsFile);
        if (Hash(previous) != settingsHash)
            throw new IOException("Preferences changed on disk. Reopen Inkrail before saving.");
        byte[] bytes = JsonSerializer.SerializeToUtf8Bytes(next);
        string? displaced = previous == null ? null : SettingsFile + "." + Guid.NewGuid().ToString("N") + ".previous";
        WriteFile(SettingsFile, bytes, previous != null, displaced);
        settingsHash = Hash(bytes);
        settings = next;
        if (displaced != null && Hash(ReadOptional(displaced)) == Hash(previous))
            File.Delete(displaced);
    }

    public object? Dispatch(string operation, JsonElement args)
    {
        using var profileLock = LockPath(profile);
        using var guard = LockPath(Location);
        if (operation == "settings")
        {
            var next = (JsonObject)settings.DeepClone();
            var preferences = next["preferences"] as JsonObject ?? new JsonObject();
            foreach (var field in args.GetProperty("preferences").EnumerateObject())
                preferences[field.Name] = JsonNode.Parse(field.Value.GetRawText());
            next["preferences"] = preferences;
            next["selectedID"] = JsonNode.Parse(args.GetProperty("selectedID").GetRawText());
            CommitSettings(next);
            return null;
        }
        if (!available) throw new IOException("The library is unavailable.");
        CheckCurrentLocation();
        CheckFolders();
        var warnings = new List<string>();
        switch (operation)
        {
            case "save": return Save(args);
            case "versions": return Versions(PageID(args));
            case "copyVersion": return CopyVersion(PageID(args), args.GetProperty("versionKey").GetString());
            case "list": return new { pages = ListPages(args.GetProperty("trash").GetBoolean(), warnings), warnings };
            case "cleanup":
                var removedIDs = new List<string>();
                Cleanup(removedIDs, warnings);
                return new { warnings, removedIDs };
            case "trash": MoveLetter(PageID(args), deleting: true); return null;
            case "restore":
                var restoredID = PageID(args);
                // Adopting a new revision also requires replacing the open
                // editor buffer. Older clients cannot make that guarantee.
                if (revisions.ContainsKey(restoredID) &&
                    (!args.TryGetProperty("replacingOpenLetter", out var replace) || replace.ValueKind != JsonValueKind.True))
                    Changed();
                return MoveLetter(restoredID, deleting: false);
            default: throw new ArgumentException($"Unknown library operation: {operation}");
        }
    }

    private void WriteReceipt(Guid id, DateTimeOffset now)
    {
        string path = Receipt(id);
        byte[] bytes = JsonSerializer.SerializeToUtf8Bytes(new { version = 1, id = Name(id), deletedAt = (now - DateTimeOffset.UnixEpoch).TotalSeconds });
        WriteFile(path, bytes, IsFile(path));
    }

    private JsonElement MoveLetter(Guid id, bool deleting)
    {
        Reconcile(id);
        string from = PagePath(id, !deleting), to = PagePath(id, deleting);
        if (IsFile(to) || IsFile(to + ".bak")) throw new IOException("The destination already contains this letter.");
        byte[]? primary = ReadOptional(from);
        byte[]? backup = ReadOptional(from + ".bak");
        if (deleting) VerifyRevision(id, from, primary);
        if (!TryDecode(primary, id, out var page))
        {
            if (!TryDecode(backup, id, out page)) throw new InvalidDataException("Neither saved copy of this letter is readable.");
            WriteFile(from, backup!, primary != null, primary != null ? RecoveryPath(id, "damaged") : null);
            primary = backup;
            if (deleting) revisions[id] = new Revision(Hash(primary), Missing: revisions.GetValueOrDefault(id)?.Missing);
        }
        if (deleting) WriteReceipt(id, DateTimeOffset.UtcNow);
        WriteFile(Marker(id), Encoding.UTF8.GetBytes(deleting ? "trash-v1" : "restore-v1"), false);
        try
        {
            if (backup != null) File.Move(from + ".bak", to + ".bak");
            File.Move(from, to);
        }
        finally { FinishTransfer(id); }
        if (deleting)
        {
            revisions.Remove(id);
            return page;
        }
        var missing = new List<MissingPhoto>();
        var restored = LoadPhotos(page, missing: missing);
        revisions[id] = new Revision(Hash(primary), Missing: missing);
        return restored;
    }

    // The primary rename commits a move. Roll a prematurely moved backup back on restart.
    private void FinishTransfer(Guid id)
    {
        string marker = Marker(id);
        byte[]? journal = ReadOptional(marker);
        if (journal == null) return;
        bool deleting = Encoding.UTF8.GetString(journal) switch {
            "trash-v1" => true, "restore-v1" => false, _ => throw new InvalidDataException($"Unrecognized transfer at {marker}.")
        };
        string from = PagePath(id, !deleting), to = PagePath(id, deleting);
        bool pending = IsFile(from);
        if (pending == IsFile(to)) throw new IOException($"The interrupted transfer needs attention at {marker}.");
        if (pending && IsFile(to + ".bak")) File.Move(to + ".bak", from + ".bak");
        if (pending == deleting && IsFile(Receipt(id))) File.Delete(Receipt(id));
        File.Delete(marker);
    }

    private DateTimeOffset? ReadDeletionDate(Guid id)
    {
        byte[]? metadata = ReadOptional(Receipt(id));
        if (metadata == null) return null;
        JsonElement receipt;
        try { receipt = JsonSerializer.Deserialize<JsonElement>(metadata); }
        catch (JsonException) { return null; }
        if (receipt.ValueKind != JsonValueKind.Object ||
            !receipt.TryGetProperty("version", out var version) || version.ValueKind != JsonValueKind.Number ||
            !version.TryGetInt32(out int number)) return null;
        if (number != 1) throw new InvalidDataException("Unrecognized deletion record version.");
        if (!receipt.TryGetProperty("id", out var key) || key.ValueKind != JsonValueKind.String ||
            !key.TryGetGuid(out var actual) || actual != id || !receipt.TryGetProperty("deletedAt", out var date)) return null;
        if (date.ValueKind == JsonValueKind.String && date.TryGetDateTimeOffset(out var time)) return time;
        if (date.ValueKind == JsonValueKind.Number && date.TryGetDouble(out var seconds) &&
            seconds is >= -62135596800 and < 253402300800)
            return DateTimeOffset.UnixEpoch.AddSeconds(seconds);
        return null;
    }

    private void Reconcile(Guid id)
    {
        FinishTransfer(id);
        // Earlier versions could move a primary without its backup and without a journal.
        string active = PagePath(id, false), deleted = PagePath(id, true);
        string activeBackup = active + ".bak", trashBackup = deleted + ".bak";
        if (!IsFile(active) && IsFile(deleted) && IsFile(activeBackup))
        {
            var current = Decode(File.ReadAllBytes(deleted), id);
            var previous = Decode(File.ReadAllBytes(activeBackup), id);
            var priorDate = ReadDate(previous.GetProperty("modifiedAt"));
            var deletionDate = ReadDeletionDate(id);
            if (IsFile(trashBackup) || deletionDate == null || deletionDate < priorDate ||
                ReadDate(current.GetProperty("createdAt")) != ReadDate(previous.GetProperty("createdAt")) ||
                ReadDate(current.GetProperty("modifiedAt")) < priorDate)
                throw new IOException($"A split letter needs attention at {activeBackup}.");
            File.Move(activeBackup, trashBackup);
        }
        else if (IsFile(active) && !IsFile(deleted) && IsFile(trashBackup))
        {
            byte[] candidate = File.ReadAllBytes(trashBackup);
            var prior = Decode(candidate, id);
            if (TryDecode(File.ReadAllBytes(active), id, out var current) &&
                (ReadDate(current.GetProperty("createdAt")) != ReadDate(prior.GetProperty("createdAt")) ||
                 ReadDate(current.GetProperty("modifiedAt")) < ReadDate(prior.GetProperty("modifiedAt"))))
                throw new IOException($"A split letter needs attention at {trashBackup}.");
            byte[]? other = ReadOptional(activeBackup);
            if (other == null) File.Move(trashBackup, activeBackup);
            else if (other.SequenceEqual(candidate)) File.Delete(trashBackup);
            else if (!TryDecode(other, id, out _))
            {
                WriteFile(activeBackup, candidate, true, RecoveryPath(id, "damaged"));
                File.Delete(trashBackup);
            }
            else throw new IOException($"Two different backups were kept for {Name(id)}.");
        }
    }

    private void Cleanup(List<string> removed, List<string> warnings)
    {
        var now = DateTimeOffset.UtcNow;
        foreach (var id in PageIDs(Trash))
        {
            try
            {
                Reconcile(id);
                string path = PagePath(id, true);
                byte[]? main = ReadOptional(path), backup = ReadOptional(path + ".bak");
                if (main == null && backup == null) continue;
                if (IsFile(PagePath(id, false)) || IsFile(PagePath(id, false) + ".bak"))
                    throw new IOException("Both Letters and Recently Deleted contain this ID.");
                // Leave damaged or mismatched pairs available for manual recovery.
                var createdAt = DateTimeOffset.MinValue;
                foreach (var copy in new[] { main, backup })
                {
                    if (copy == null) continue;
                    if (!TryDecode(copy, id, out var letter)) throw new InvalidDataException("A saved copy could not be identified.");
                    var created = ReadDate(letter.GetProperty("createdAt"));
                    if (created > createdAt) createdAt = created;
                }
                DateTimeOffset? deleted = ReadDeletionDate(id);
                // Older records only have whole-second precision. A date
                // before the letter existed must never authorize deletion.
                if (deleted == null || deleted.Value.ToUnixTimeSeconds() < createdAt.ToUnixTimeSeconds())
                {
                    bool hadReceipt = IsFile(Receipt(id));
                    WriteReceipt(id, now > createdAt ? now : createdAt);
                    if (hadReceipt)
                        warnings.Add($"The deletion date for {Name(id)} could not be verified. The letter has a fresh 30-day restore period.");
                    continue;
                }
                if (now - deleted < TimeSpan.FromDays(30)) continue;
                RemoveHistory(id);
                File.Delete(path + ".bak");
                File.Delete(path);
                File.Delete(Receipt(id));
                removed.Add(Name(id));
            }
            catch (Exception error) { warnings.Add($"Recently Deleted kept {Name(id)}: {error.Message}"); }
        }
        try { RemoveUnusedPhotos(now); }
        catch (Exception error) { warnings.Add($"Could not finish cleaning up unused Polaroids. {error.Message}"); }
    }

    // Run under the existing library lock at launch and periodic trash cleanup,
    // never on the typing path. Finish the reference scan before any deletion.
    private void RemoveUnusedPhotos(DateTimeOffset now)
    {
        string tracking = Path.Combine(Location, ".inkrail-unused-photos-v1.json");
        byte[]? previous = ReadOptional(tracking);
        try { RequireDirectory(Photos); }
        catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException)
        {
            if (previous != null) File.Delete(tracking);
            return;
        }
        var unused = new HashSet<string>();
        foreach (var path in Directory.EnumerateFileSystemEntries(Photos))
        {
            string file = Path.GetFileName(path);
            if (file.EndsWith(".jpg", StringComparison.Ordinal) && IsPhotoHash(file[..^4]))
                unused.Add(file[..^4]);
        }
        if (unused.Count == 0 && previous == null) return;

        void Scan(string directory)
        {
            foreach (var path in Directory.EnumerateFileSystemEntries(directory))
            {
                if (unused.Count == 0) return;
                var attributes = File.GetAttributes(path);
                if (attributes.HasFlag(FileAttributes.ReparsePoint) || Path.GetExtension(path) == ".icloud")
                    throw new IOException($"The library contains a link or placeholder at {path}.");
                if (attributes.HasFlag(FileAttributes.Directory)) { Scan(path); continue; }
                // Include unpaired backups, interrupted writes, and conflict
                // copies produced by both hosts and Windows Store migration.
                if (Path.GetExtension(path) is not (".json" or ".bak" or ".pending" or ".tmp" or
                    ".conflict" or ".damaged" or ".before-store-migration")) continue;
                using var record = JsonDocument.Parse(File.ReadAllBytes(path));
                if (!record.RootElement.TryGetProperty("polaroids", out var photos)) continue;
                foreach (var photo in photos.EnumerateArray())
                {
                    if (!photo.TryGetProperty("sha256", out _)) continue;
                    unused.Remove(PhotoHash(photo) ?? throw new InvalidDataException($"Invalid Polaroid in {path}."));
                }
            }
        }

        Scan(Letters);
        Scan(Trash);
        foreach (string path in new[] { Path.Combine(Location, "History"), Path.Combine(Location, "Recovery") })
        {
            try { RequireDirectory(path); }
            catch (Exception error) when (error is FileNotFoundException or DirectoryNotFoundException) { continue; }
            Scan(path);
        }
        // A sync service can deliver even an old JPEG ahead of its letter.
        // Share first-observed Unix seconds with macOS across complete scans.
        // A reference or a missing file cancels the candidate's grace period.
        Dictionary<string, long> observed = new();
        if (previous != null)
        {
            try { observed = JsonSerializer.Deserialize<Dictionary<string, long>>(previous) ?? new(); }
            catch (JsonException) { /* Unreadable dates start a fresh grace period. */ }
        }
        long seconds = now.ToUnixTimeSeconds();
        var pending = new Dictionary<string, long>();
        foreach (string hash in unused)
        {
            if (!HasPhoto(hash)) continue;
            if (!observed.TryGetValue(hash, out long first) || first <= 0 || first > seconds)
                first = seconds;
            if (seconds - first >= 30L * 24 * 60 * 60) File.Delete(PhotoPath(hash));
            else pending[hash] = first;
        }
        if (pending.Count == 0)
        {
            if (previous != null) File.Delete(tracking);
        }
        else if (pending.Count != observed.Count || pending.Any(p => observed.GetValueOrDefault(p.Key) != p.Value))
            WriteFile(tracking, JsonSerializer.SerializeToUtf8Bytes(pending), previous != null);
    }

    private static Dictionary<string, string?> Inventory(string root)
    {
        var entries = new Dictionary<string, string?>();
        void Visit(string directory)
        {
            foreach (string item in Directory.EnumerateFileSystemEntries(directory))
            {
                var attributes = File.GetAttributes(item);
                string relative = Path.GetRelativePath(root, item);
                if ((attributes & FileAttributes.ReparsePoint) != 0) throw new IOException($"The library contains a link at {relative}.");
                if ((attributes & FileAttributes.Directory) != 0)
                {
                    entries.Add(relative, null);
                    Visit(item);
                }
                else
                {
                    using var stream = File.OpenRead(item);
                    entries.Add(relative, Convert.ToHexString(SHA256.HashData(stream)));
                }
            }
        }
        Visit(root);
        return entries;
    }

    private static string PhysicalDirectory(DirectoryInfo folder)
    {
        string path = folder.Parent is null ? folder.FullName
            : Path.Combine(PhysicalDirectory(folder.Parent), folder.Name);
        var current = new DirectoryInfo(path);
        return current.Attributes.HasFlag(FileAttributes.ReparsePoint)
            ? (current.ResolveLinkTarget(returnFinalTarget: true) ?? current).FullName : path;
    }

    private void CheckCurrentLocation()
    {
        byte[]? current = ReadOptional(SettingsFile);
        if (Hash(current) == settingsHash) return;
        string? saved = current == null ? null : ReadObject(current)["libraryLocation"]?.GetValue<string>();
        string root = string.IsNullOrEmpty(saved) ? Path.Combine(profile, "Library") : Path.GetFullPath(saved);
        if (!string.Equals(Path.TrimEndingDirectorySeparator(root), Path.TrimEndingDirectorySeparator(Location),
            PathComparison))
            throw new IOException("Another copy of Inkrail changed the library folder. Export pending edits and reopen Inkrail.");
    }

    // Only a session that started without a library can reconnect. Validate
    // the entire choice before changing preferences or accepting pending saves.
    public object Locate(string destination, JsonElement pending)
    {
        using var profileLock = LockPath(profile);
        if (available || !settingsReady) throw new IOException("Cannot switch libraries in this session.");
        string target = Path.TrimEndingDirectorySeparator(PhysicalDirectory(new DirectoryInfo(destination)));
        using var guard = LockPath(target);
        var candidate = new Library(profile) { Location = target };
        candidate.CheckFolders();
        VerifyWritable(target);
        foreach (var value in pending.EnumerateArray())
        {
            Guid id = value.GetGuid();
            foreach (string path in new[] { candidate.PagePath(id, false), candidate.PagePath(id, true) })
                if (IsFile(path) || IsFile(path + ".bak"))
                    throw new IOException("A draft already exists in that library. Export your writing before reopening.");
        }
        var warnings = new List<string>();
        var pages = candidate.ListPages(false, warnings);
        var next = (JsonObject)settings.DeepClone();
        next["libraryLocation"] = target;
        CommitSettings(next);
        Location = target;
        revisions.Clear();
        foreach (var entry in candidate.revisions) revisions.Add(entry.Key, entry.Value);
        available = true;
        return new { path = target, pages, warnings };
    }

    private static void VerifyWritable(string root)
    {
        foreach (string folder in new[] { root, Path.Combine(root, "Letters"), Path.Combine(root, "Recently Deleted") })
        {
            using var probe = new FileStream(Path.Combine(folder, $".inkrail-{Guid.NewGuid():N}.tmp"),
                FileMode.CreateNew, FileAccess.Write, FileShare.None, 4096, FileOptions.DeleteOnClose);
            probe.WriteByte(1);
            probe.Flush(true);
        }
    }

    public void Relocate(string destination)
    {
        using var profileLock = LockPath(profile);
        using var guard = LockPath(Location);
        if (!available) throw new IOException("The library is unavailable.");
        CheckCurrentLocation();
        CheckFolders();
        destination = Path.TrimEndingDirectorySeparator(Path.GetFullPath(destination));
        string source = Path.TrimEndingDirectorySeparator(PhysicalDirectory(new DirectoryInfo(Location)));
        string targetRoot = Path.TrimEndingDirectorySeparator(PhysicalDirectory(new DirectoryInfo(destination)));
        static string Prefix(string folder) => Path.EndsInDirectorySeparator(folder) ? folder : folder + Path.DirectorySeparatorChar;
        if (Prefix(source).StartsWith(Prefix(targetRoot), PathComparison) ||
            Prefix(targetRoot).StartsWith(Prefix(source), PathComparison))
            throw new IOException("Choose a folder outside the current library.");
        if (Directory.EnumerateFileSystemEntries(targetRoot).Any()) throw new IOException("Choose an empty destination folder.");

        var original = Inventory(source);
        foreach (var (relative, digest) in original)
        {
            string target = Path.Combine(targetRoot, relative);
            if (digest == null) Directory.CreateDirectory(target);
            else File.Copy(Path.Combine(source, relative), target, overwrite: false);
        }
        foreach (var root in new[] { source, targetRoot })
        {
            var snapshot = Inventory(root);
            if (snapshot.Count != original.Count || original.Any(p => !snapshot.TryGetValue(p.Key, out var value) || p.Value != value))
                throw new IOException("The library copy could not be verified. The original folder remains selected.");
        }
        // A readable copy can still be an unusable library on a read-only volume.
        VerifyWritable(targetRoot);
        var next = (JsonObject)settings.DeepClone();
        // Future saves must use the same folder we just copied and verified.
        next["libraryLocation"] = targetRoot;
        CommitSettings(next);
        Location = targetRoot;
    }
}
