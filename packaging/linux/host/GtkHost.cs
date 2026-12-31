using System.Runtime.InteropServices;

namespace Inkrail.Linux;

// Keep in sync with the native chooser kinds in inkrail-gtk.c.
internal enum Chooser { Import, Text, Markdown, Interactive, Pdf, Folder, Rtf, TextPdf, Reader, QRCard }

internal static class GtkHost
{
    private const string Library = "libinkrail-gtk.so";

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    internal delegate void Request([MarshalAs(UnmanagedType.LPUTF8Str)] string json);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    internal delegate void Signal();

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)]
    internal delegate void PrintFinished(int success);

    // UTF-8 and cdecl are the platform defaults for the Linux C ABI.
    [DllImport(Library, EntryPoint = "inkrail_run")]
    internal static extern int Run(string ui, string token, string? smokeDir, Request receive, Signal close);

    [DllImport(Library, EntryPoint = "inkrail_startup_error")]
    internal static extern void StartupError(string message);

    [DllImport(Library, EntryPoint = "inkrail_eval")]
    internal static extern void Evaluate(string script);

    [DllImport(Library, EntryPoint = "inkrail_quit")]
    internal static extern void Quit();

    [DllImport(Library, EntryPoint = "inkrail_sensitive")]
    internal static extern void SetSensitive(int enabled);

    [DllImport(Library, EntryPoint = "inkrail_close_timer")]
    internal static extern void CloseTimer(int milliseconds, Signal? expired);

    [DllImport(Library, EntryPoint = "inkrail_discard")]
    internal static extern int ConfirmDiscard();

    [DllImport(Library, EntryPoint = "inkrail_reveal")]
    internal static extern int Reveal(string path);

    [DllImport(Library, EntryPoint = "inkrail_open_uri")]
    internal static extern int OpenUri(string uri);

    [DllImport(Library, EntryPoint = "inkrail_copy_reader_link")]
    internal static extern void CopyReaderLink(string link);

    [DllImport(Library, EntryPoint = "inkrail_window_action")]
    internal static extern int WindowAction(string action);

    [DllImport(Library, EntryPoint = "inkrail_print")]
    internal static extern void Print(string path, double width, double height, PrintFinished finished);

    [DllImport(Library, EntryPoint = "inkrail_choose")]
    private static extern nint ChoosePath(Chooser kind, string? suggested);

    [DllImport(Library, EntryPoint = "inkrail_free")]
    private static extern void Free(nint text);

    internal static string? Choose(Chooser kind, string? suggested = null)
    {
        nint path = ChoosePath(kind, suggested);
        if (path == 0) return null;
        try { return Marshal.PtrToStringUTF8(path); }
        finally { Free(path); }
    }
}
