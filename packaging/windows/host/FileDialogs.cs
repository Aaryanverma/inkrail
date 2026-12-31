using Microsoft.Web.WebView2.Core;
using System.Text.Json;

namespace Inkrail.Windows;

internal static class FileDialogs
{
    internal static object? Import(IWin32Window owner)
    {
        using var dialog = new OpenFileDialog {
            Title = "Import a letter", CheckFileExists = true, RestoreDirectory = true,
            Filter = "Text and Markdown files|*.txt;*.md;*.markdown;*.mdown;*.mkd|All files|*.*"
        };
        return dialog.ShowDialog(owner) == DialogResult.OK ? LetterFiles.Import(dialog.FileName) : null;
    }

    private static string? ChooseExportPath(IWin32Window owner, string name, string extension, string filter)
    {
        using var dialog = new SaveFileDialog {
            Title = "Keep a copy of your letter", DefaultExt = extension,
            FileName = name + "." + extension,
            Filter = filter, OverwritePrompt = true, RestoreDirectory = true
        };
        return dialog.ShowDialog(owner) == DialogResult.OK ? Path.GetFullPath(dialog.FileName) : null;
    }

    internal static bool Export(IWin32Window owner, JsonElement args)
    {
        var (extension, filter) = args.TryGetProperty("rtf", out var rtf) && rtf.GetBoolean()
            ? ("rtf", "Rich Text Format|*.rtf")
            : args.GetProperty("markdown").GetBoolean() ? ("md", "Markdown file|*.md") : ("txt", "Text file|*.txt");
        string name = LetterFiles.ExportName(args.GetProperty("body").GetString() ?? "");
        string? path = ChooseExportPath(owner, name, extension, filter);
        if (path is null) return false;
        LetterFiles.WriteTextExport(path, args.GetProperty("text").GetString() ?? "", File.Exists(path));
        return true;
    }

    internal static bool ExportInteractive(IWin32Window owner, JsonElement args)
    {
        string? path = ChooseExportPath(owner, "A letter for you", "html", "Interactive letter|*.html");
        if (path is null) return false;
        LetterFiles.WriteTextExport(path, args.GetProperty("html").GetString() ?? throw new InvalidDataException("The letter is missing."), File.Exists(path));
        return true;
    }

    internal static bool SaveReaderFile(IWin32Window owner, JsonElement args)
    {
        string? path = ChooseExportPath(owner, "A letter for you", "inkrail", "Inkrail reader file|*.inkrail");
        if (path is null) return false;
        LetterFiles.WriteTextExport(path, args.GetString() ?? throw new InvalidDataException("The letter is missing."), File.Exists(path));
        return true;
    }

    internal static bool SaveQRCard(IWin32Window owner, JsonElement args)
    {
        string? path = ChooseExportPath(owner, "A letter for you", "png", "Inkrail QR card|*.png");
        if (path is null) return false;
        LetterFiles.WriteQRCard(path, args.GetString(), File.Exists(path));
        return true;
    }

    internal static async Task<bool> ExportPdf(IWin32Window owner, CoreWebView2 webView, JsonElement args)
    {
        bool textOnly = args.TryGetProperty("textOnly", out var flag) && flag.GetBoolean();
        string name = LetterFiles.ExportName(args.GetProperty("body").GetString() ?? "", textOnly);
        string? path = ChooseExportPath(owner, name, "pdf", "PDF document|*.pdf");
        if (path is null) return false;
        bool overwrite = File.Exists(path);
        var settings = webView.Environment.CreatePrintSettings();
        settings.PageWidth = args.GetProperty("width").GetDouble() / 96;
        settings.PageHeight = args.GetProperty("height").GetDouble() / 96;
        settings.MarginLeft = settings.MarginRight = settings.MarginTop = settings.MarginBottom = 0;
        settings.ShouldPrintBackgrounds = true;
        settings.ShouldPrintHeaderAndFooter = false;
        string temporary = LetterFiles.TemporaryExport(path);
        try
        {
            if (!await webView.PrintToPdfAsync(temporary, settings))
                throw new IOException("The letter could not be exported as a PDF.");
            File.Move(temporary, path, overwrite);
            return true;
        }
        finally { File.Delete(temporary); }
    }

    internal static object? ChangeLocation(IWin32Window owner, Library library, JsonElement? pending = null)
    {
        using var dialog = new FolderBrowserDialog {
            Description = pending == null ? "Choose an empty folder for your Inkrail library" : "Locate your existing Inkrail library",
            UseDescriptionForTitle = true, ShowNewFolderButton = pending == null
        };
        if (dialog.ShowDialog(owner) != DialogResult.OK) return null;
        if (pending is JsonElement drafts) return library.Locate(dialog.SelectedPath, drafts);
        library.Relocate(dialog.SelectedPath);
        return library.Location;
    }
}
