using System.Security.Cryptography;
using System.Text.Json;
using Inkrail.Windows;

namespace Inkrail.Linux;

internal sealed class Desk
{
    private sealed record Request(long Id, string Token, string Op, JsonElement Args);
    private sealed record FileStamp(long Length, DateTime LastWritten)
    {
        internal static FileStamp? Read(string path)
        {
            var file = new FileInfo(path);
            return file.Exists ? new(file.Length, file.LastWriteTimeUtc) : null;
        }
    }

    private sealed record PrintJob(long Id, string Destination, string Temporary, FileStamp? Original);
    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    private readonly Library library;
    private readonly string token = Convert.ToHexString(RandomNumberGenerator.GetBytes(32));
    private readonly string? smokeScript;
    private readonly ConcurrentExclusiveSchedulerPair disk = new(TaskScheduler.Default, maxConcurrencyLevel: 1);
    // GTK retains these callbacks after their registration call returns.
    private readonly GtkHost.Signal closeTimeout;
    private readonly GtkHost.PrintFinished printFinished;
    private PrintJob? printing;
    private bool bootRequested, ready, pdfActive, closeAfterPdf, closePending, askingToDiscard, savedClose, smokePassed;
    private int quitting;

    internal Desk(string profile, string? smokeScript)
    {
        library = new Library(profile);
        this.smokeScript = smokeScript;
        closeTimeout = CloseFailed;
        printFinished = FinishPrint;
    }

    internal int Run(string ui, string? smokeDir)
    {
        using var deadline = smokeDir == null ? null : new Timer(_ =>
        {
            Console.Error.WriteLine("The Linux desk smoke test timed out.");
            Quit();
        }, null, TimeSpan.FromSeconds(90), Timeout.InfiniteTimeSpan);
        try
        {
            int result = GtkHost.Run(ui, token, smokeDir, Receive, RequestClose);
            return result != 0 || (smokeDir != null && !(smokePassed && savedClose)) ? 1 : 0;
        }
        finally
        {
            Interlocked.Exchange(ref quitting, 1);
            disk.Complete();
            disk.Completion.GetAwaiter().GetResult();
            if (printing != null) File.Delete(printing.Temporary);
        }
    }

    private void Receive(string json)
    {
        if (Volatile.Read(ref quitting) != 0) return;
        Request? request;
        try { request = JsonSerializer.Deserialize<Request>(json, Json); }
        catch (JsonException) { return; }
        if (request == null || request.Token != token) return;
        try { Dispatch(request); }
        catch (Exception error) { Reply(request.Id, error: error.Message); }
    }

    private void Dispatch(Request request)
    {
        long id = request.Id;
        JsonElement args = request.Args;
        switch (request.Op)
        {
            case "boot":
                // app.js registers its close handler before requesting the library;
                // on first launch it enables editing before the windowReady message.
                bootRequested = true;
                OnDisk(id, library.Boot);
                break;
            case "appInfo":
                Reply(id, AppRelease.Current);
                break;
            case "checkForUpdates":
                _ = CheckForUpdates(id);
                break;
            case "openReleases":
                if (GtkHost.OpenUri(AppRelease.Current.Page) == 0)
                    throw new IOException("Inkrail couldn’t open the release page in your browser.");
                Reply(id);
                break;
            case "import":
                string? source = GtkHost.Choose(Chooser.Import);
                if (source == null) Reply(id);
                else OnDisk(id, () => LetterFiles.Import(source));
                break;
            case "export":
            case "exportInteractive":
            case "saveReaderFile":
                ExportText(request);
                break;
            case "saveQRCard":
                string? cardPath = GtkHost.Choose(Chooser.QRCard, "A letter for you.png");
                if (cardPath == null) { Reply(id, false); break; }
                bool replaceCard = File.Exists(cardPath);
                OnDisk(id, () => { LetterFiles.WriteQRCard(cardPath, args.GetString(), replaceCard); return true; });
                break;
            case "copyReaderLink":
                GtkHost.CopyReaderLink(LetterFiles.ReaderLink(args.GetString()));
                Reply(id);
                break;
            case "beginPdfExport":
                bool granted = !closePending && !askingToDiscard && !pdfActive;
                if (granted) pdfActive = true;
                Reply(id, granted);
                break;
            case "exportPDF":
                StartPrint(request);
                break;
            case "endPdfExport":
                if (printing != null) throw new InvalidOperationException("The letter is still printing.");
                bool resumeClose = closeAfterPdf && args.GetBoolean();
                pdfActive = closeAfterPdf = false;
                Reply(id);
                if (resumeClose) RequestClose();
                break;
            case "changeStorage":
            case "locateStorage":
                string? folder = GtkHost.Choose(Chooser.Folder);
                if (folder == null) Reply(id);
                else if (request.Op == "locateStorage") OnDisk(id, () => library.Locate(folder, args));
                else OnDisk(id, () => { library.Relocate(folder); return library.Location; });
                break;
            case "revealStorage":
                string path = library.Location;
                if (!Directory.Exists(path) || GtkHost.Reveal(path) == 0)
                    throw new IOException($"Could not open the library folder at {path}.");
                Reply(id);
                break;
            case "windowDirty":
                Reply(id);
                break;
            case "windowAction":
                int windowState = GtkHost.WindowAction(args.GetString() ?? "");
                if (windowState < 0) throw new InvalidOperationException("Unknown window action.");
                Reply(id, new { maximized = (windowState & 1) != 0, fullscreen = (windowState & 2) != 0 });
                break;
            case "windowReady":
                bool firstReady = !ready;
                ready = true;
                Reply(id);
                if (firstReady && smokeScript != null) StartSmoke(smokeScript);
                break;
            case "windowClosed":
                Reply(id);
                if (closePending)
                {
                    savedClose = true;
                    Quit();
                }
                break;
            case "windowCloseFailed":
                Reply(id);
                CloseFailed();
                break;
            case "smokeFinished" when smokeScript != null:
                if (args.ValueKind == JsonValueKind.Null)
                {
                    smokePassed = true;
                    RequestClose();
                }
                else
                {
                    Console.Error.WriteLine("Linux desk smoke test: " + args.GetString());
                    Quit();
                }
                break;
            default:
                OnDisk(id, () => library.Dispatch(request.Op, args));
                break;
        }
    }

    private void Reply(long id, object? value = null, string? error = null)
    {
        if (Volatile.Read(ref quitting) != 0) return;
        string response = JsonSerializer.Serialize(new { id, value, error }, Json);
        GtkHost.Evaluate($"window.__inkrailReply({response})");
    }

    // A slow connection must never hold up autosave or the final flush on close.
    private async Task CheckForUpdates(long id)
    {
        try { Reply(id, await AppRelease.Current.CheckAsync()); }
        catch (Exception error) { Reply(id, error: error.Message); }
    }

    // Preserve request order, including revisions and preference writes. The GTK
    // main loop never waits for an fsync, a library inventory, or a disk mutex.
    private void OnDisk(long id, Func<object?> operation)
    {
        _ = Task.Factory.StartNew(() =>
        {
            try { Reply(id, operation()); }
            catch (Exception error) { Reply(id, error: error.Message); }
        }, CancellationToken.None, TaskCreationOptions.DenyChildAttach, disk.ExclusiveScheduler);
    }

    private void ExportText(Request request)
    {
        JsonElement args = request.Args;
        string name, text;
        Chooser kind;
        if (request.Op == "saveReaderFile")
        {
            kind = Chooser.Reader;
            name = "A letter for you.inkrail";
            text = args.GetString() ?? throw new InvalidDataException("The letter is missing.");
        }
        else if (request.Op == "exportInteractive")
        {
            kind = Chooser.Interactive;
            name = "A letter for you.html";
            text = args.GetProperty("html").GetString() ?? throw new InvalidDataException("The letter is missing.");
        }
        else
        {
            string extension;
            (kind, extension) = args.TryGetProperty("rtf", out var rtf) && rtf.GetBoolean()
                ? (Chooser.Rtf, ".rtf")
                : args.GetProperty("markdown").GetBoolean() ? (Chooser.Markdown, ".md") : (Chooser.Text, ".txt");
            name = LetterFiles.ExportName(args.GetProperty("body").GetString() ?? "") + extension;
            text = args.GetProperty("text").GetString() ?? "";
        }
        string? destination = GtkHost.Choose(kind, name);
        if (destination == null) { Reply(request.Id, false); return; }
        bool overwrite = File.Exists(destination);
        OnDisk(request.Id, () => { LetterFiles.WriteTextExport(destination, text, overwrite); return true; });
    }

    private void StartPrint(Request request)
    {
        if (!pdfActive || printing != null) throw new InvalidOperationException("PDF export is unavailable.");
        JsonElement args = request.Args;
        double width = args.GetProperty("width").GetDouble();
        double height = args.GetProperty("height").GetDouble();
        if (!double.IsFinite(width) || !double.IsFinite(height) || width <= 0 || height <= 0)
            throw new InvalidDataException("The printed letter has an invalid paper size.");
        bool textOnly = args.TryGetProperty("textOnly", out var flag) && flag.GetBoolean();
        string name = LetterFiles.ExportName(args.GetProperty("body").GetString() ?? "", textOnly) + ".pdf";
        string? destination = GtkHost.Choose(textOnly ? Chooser.TextPdf : Chooser.Pdf, name);
        if (destination == null) { Reply(request.Id, false); return; }
        var job = new PrintJob(request.Id, destination, LetterFiles.TemporaryExport(destination), FileStamp.Read(destination));
        printing = job;
        try { GtkHost.Print(job.Temporary, width, height, printFinished); }
        catch
        {
            printing = null;
            File.Delete(job.Temporary);
            throw;
        }
    }

    private void FinishPrint(int success)
    {
        var job = printing;
        printing = null;
        if (job == null) return;
        try
        {
            try
            {
                if (success == 0) throw new IOException("The PDF printer could not finish the letter.");
                using (var pdf = File.OpenRead(job.Temporary))
                {
                    Span<byte> header = stackalloc byte[5];
                    pdf.ReadExactly(header);
                    if (!header.SequenceEqual("%PDF-"u8)) throw new InvalidDataException("The printer did not produce a PDF.");
                }
                // Rendering can take seconds. Require new confirmation if the
                // previously approved destination changed while WebKit printed.
                if (job.Original != null && job.Original != FileStamp.Read(job.Destination))
                    throw new IOException("The destination changed while printing. Export again to choose a file.");
                File.Move(job.Temporary, job.Destination, overwrite: job.Original != null);
            }
            finally { File.Delete(job.Temporary); }
            Reply(job.Id, true);
        }
        catch (Exception error) { Reply(job.Id, error: error.Message); }
    }

    private void RequestClose()
    {
        if (Volatile.Read(ref quitting) != 0 || closePending || askingToDiscard) return;
        if (!bootRequested) { Quit(); return; }
        if (pdfActive) { closeAfterPdf = true; return; }
        closePending = true;
        GtkHost.SetSensitive(0);
        GtkHost.CloseTimer(12000, closeTimeout);
        GtkHost.Evaluate("window.dispatchEvent(new Event('inkrail-close-request')); void 0");
    }

    private void CloseFailed()
    {
        if (!closePending || Volatile.Read(ref quitting) != 0) return;
        closePending = false;
        GtkHost.CloseTimer(0, null);
        GtkHost.SetSensitive(1);
        if (smokeScript != null)
        {
            Console.Error.WriteLine("The desk did not confirm its final save.");
            Quit();
            return;
        }
        askingToDiscard = true;
        try { if (GtkHost.ConfirmDiscard() != 0) Quit(); }
        finally { askingToDiscard = false; }
    }

    private void Quit()
    {
        if (Interlocked.Exchange(ref quitting, 1) == 0) GtkHost.Quit();
    }

    private static void StartSmoke(string script)
    {
        // The script is supplied by the test runner outside the published UI.
        // Gate on the windowReady reply, after which app.js enables editor commands.
        GtkHost.Evaluate("""
            void (async () => {
                const finish = error => window.webkit.messageHandlers.inkrail.postMessage(JSON.stringify({
                    token: location.hash.slice(1), id: 0, op: 'smokeFinished', args: error
                }));
                try {
                    while (document.documentElement.dataset.ready !== 'true')
                        await new Promise(resolve => setTimeout(resolve, 10));
                    await (async () => {
            """ + "\n" + script + "\n" + """
                    })();
                    finish(null);
                } catch (error) { finish(String(error.stack || error)); }
            })()
            """);
    }
}
