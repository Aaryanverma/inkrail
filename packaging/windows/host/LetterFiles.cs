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
    {
        string temporary = TemporaryExport(path);
        try
        {
            File.WriteAllText(temporary, text, Utf8);
            File.Move(temporary, path, overwrite);
        }
        finally { File.Delete(temporary); }
    }
}
