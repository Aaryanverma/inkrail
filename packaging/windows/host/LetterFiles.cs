using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace Inkrail.Windows;

internal static class LetterFiles
{
    private static readonly UTF8Encoding Utf8 = new(false, true);

    internal static object Import(string path)
    {
        string extension = Path.GetExtension(path).ToLowerInvariant();
        if (extension == ".inkrail")
            throw new IOException("Open this file in the Inkrail Letter Reader at https://aaryanverma.github.io/inkrail/reader/.");
        if (extension is ".rtf" or ".rtfd" or ".html" or ".htm" or ".xhtml")
            throw new IOException("Convert formatted documents to plain text or Markdown before importing.");
        string text;
        byte[] bytes = File.ReadAllBytes(path);
        ReadOnlySpan<byte> content = bytes;
        try
        {
            if (content.StartsWith(Encoding.Unicode.Preamble))
                text = new UnicodeEncoding(false, false, true).GetString(content[2..]);
            else if (content.StartsWith(Encoding.BigEndianUnicode.Preamble))
                text = new UnicodeEncoding(true, false, true).GetString(content[2..]);
            else
                text = Utf8.GetString(content.StartsWith(Encoding.UTF8.Preamble) ? content[3..] : content);
        }
        catch (DecoderFallbackException error)
        {
            throw new IOException("Save a copy in UTF-8 or in UTF-16 with a byte order mark and try again.", error);
        }
        return new { text, markdown = extension is ".md" or ".markdown" or ".mdown" or ".mkd" };
    }

    // The authenticated desk can copy a reader address or a complete reader
    // link. Keep this operation narrower than general clipboard access.
    internal static string ReaderLink(string? value)
    {
        if (value is null || value.Length > 1_900_000 ||
            !Regex.IsMatch(value, @"\Ahttps://aaryanverma\.github\.io/inkrail/reader/(?:#[vp]1\.[A-Za-z0-9_-]+)?\z"))
            throw new InvalidDataException("The reader link is missing or incomplete.");
        return value;
    }

    internal static string ExportName(string body, bool textOnlyPdf = false)
    {
        ReadOnlySpan<char> first = default;
        foreach (var range in Regex.EnumerateSplits(body, @"\r\n|[\r\n\v\f\u0085\u2028\u2029]"))
        {
            first = body.AsSpan()[range].Trim();
            if (!first.IsEmpty) break;
        }
        var title = new StringBuilder();
        string suffix = textOnlyPdf ? " (Text Only)" : "";
        int bytes = Encoding.UTF8.GetByteCount(suffix);
        for (int i = 0; i < 64 && !first.IsEmpty; i++)
        {
            int length = StringInfo.GetNextTextElementLength(first);
            var element = first[..length];
            // Leave room for the extension on Linux filesystems with 255-byte names.
            bytes += Encoding.UTF8.GetByteCount(element);
            if (bytes > 240) break;
            title.Append(element);
            first = first[length..];
        }
        // Keep the suggested name transferable between desktop platforms.
        const string invalid = "<>:\"/\\|?*%";
        string safe = string.Concat(title.ToString().Select(c => c < ' ' || invalid.Contains(c) ? '-' : c))
            .Trim().Trim('.').Trim();
        if (safe.Length == 0) safe = "Untitled letter";
        if (Regex.IsMatch(safe, @"^(?:CON|PRN|AUX|NUL|COM[1-9¹²³]|LPT[1-9¹²³])(?:\.|$)",
            RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)) safe = "_" + safe;
        return safe + suffix;
    }

    internal static string TemporaryExport(string path) => Path.Combine(Path.GetDirectoryName(path)!,
        ".inkrail-export-" + Guid.NewGuid().ToString("N") + Path.GetExtension(path));

    internal static void WriteTextExport(string path, string text, bool overwrite)
        => WriteExport(path, overwrite, temporary => File.WriteAllText(temporary, text, Utf8));

    // Keep the original bytes. Re-encoding the image would discard the letter
    // carried in its PNG metadata.
    internal static void WriteQRCard(string path, string? base64, bool overwrite)
    {
        const int limit = 32 * 1024 * 1024;
        if (!string.Equals(Path.GetExtension(path), ".png", StringComparison.OrdinalIgnoreCase))
            throw new IOException("Save the QR card with a .png extension.");
        if (base64 is null || base64.Length > (limit + 2) / 3 * 4)
            throw new InvalidDataException("The QR card is missing or exceeds 32 MB.");
        byte[] png;
        try { png = Convert.FromBase64String(base64); }
        catch (FormatException) { throw new InvalidDataException("The QR card is incomplete."); }
        if (png.Length > limit ||
            !png.AsSpan().StartsWith(new byte[] {137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82}) ||
            png.AsSpan().IndexOf("tEXtInkrail\0inkrail:"u8) < 0 ||
            !png.AsSpan().EndsWith(new byte[] {0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130}))
            throw new InvalidDataException("The PNG does not contain a complete Inkrail QR card.");
        WriteExport(path, overwrite, temporary => File.WriteAllBytes(temporary, png));
    }

    private static void WriteExport(string path, bool overwrite, Action<string> write)
    {
        string temporary = TemporaryExport(path);
        try
        {
            write(temporary);
            File.Move(temporary, path, overwrite);
        }
        finally { File.Delete(temporary); }
    }
}
