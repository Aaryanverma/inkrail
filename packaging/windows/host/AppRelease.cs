using System.Net.Http;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Serialization;
using System.Text.RegularExpressions;

namespace Inkrail.Windows;

// Both hosts expose only the installed version and channel to the desk.
// Neither the desk nor the GitHub response supplies a URL to open.
internal sealed record AppRelease(string Version, bool Store)
{
    internal sealed record Update(string Latest, bool Available);
    private sealed record Release([property: JsonPropertyName("tag_name")] string? Tag,
                                  [property: JsonPropertyName("draft")] bool? Draft,
                                  [property: JsonPropertyName("prerelease")] bool? Prerelease);

    internal static readonly AppRelease Current = new(ReadVersion(), IsPackaged());
    internal const string StoreProductId = "9nq2fds73hpz";
    internal string Page => Store ? "https://apps.microsoft.com/detail/" + StoreProductId
                                  : "https://github.com/Aaryanverma/inkrail/releases/latest";
    private static readonly HttpClient Client = new(new HttpClientHandler
    {
        AllowAutoRedirect = false,
        UseCookies = false
    }) { Timeout = TimeSpan.FromSeconds(10), MaxResponseContentBufferSize = 1024 * 1024 };

    [DllImport("kernel32.dll", ExactSpelling = true)]
    private static extern int GetCurrentPackageFamilyName(ref uint length, nint name);

    private static bool IsPackaged()
    {
        uint length = 0;
        const int insufficientBuffer = 122;
        return OperatingSystem.IsWindows() && GetCurrentPackageFamilyName(ref length, 0) == insufficientBuffer;
    }

    private static string ReadVersion()
    {
        try
        {
            string tag = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "version.txt")).Trim();
            if (tag.StartsWith('v')) tag = tag[1..];
            tag = tag.Replace('~', '-');
            return Number(tag, installed: true) == null ? "" : tag;
        }
        catch (Exception error) when (error is IOException or UnauthorizedAccessException) { return ""; }
    }

    private static Version? Number(string? tag, bool installed)
    {
        if (tag == null) return null;
        if (!installed && tag.StartsWith('v')) tag = tag[1..];
        var match = Regex.Match(tag, @"\A([0-9]+\.[0-9]+\.[0-9]+)(-[a-zA-Z0-9]+(?:\.[a-zA-Z0-9]+)*)?\z");
        if (!match.Success || (!installed && match.Groups[2].Success)) return null;
        string number = match.Groups[1].Value;
        return System.Version.TryParse(number, out var parsed) && parsed.ToString() == number ? parsed : null;
    }

    internal async Task<Update> CheckAsync(HttpClient? client = null)
    {
        if (Store) throw new InvalidOperationException("Check for Inkrail updates in the Microsoft Store.");
        var installed = Number(Version, installed: true)
            ?? throw new InvalidDataException("Inkrail couldn’t read the installed version.");
        using var request = new HttpRequestMessage(HttpMethod.Get,
            "https://api.github.com/repos/Aaryanverma/inkrail/releases/latest");
        request.Headers.UserAgent.ParseAdd("Inkrail");
        request.Headers.Accept.ParseAdd("application/vnd.github+json");
        try
        {
            using var response = await (client ?? Client).SendAsync(request).ConfigureAwait(false);
            response.EnsureSuccessStatusCode();
            var data = await response.Content.ReadAsByteArrayAsync().ConfigureAwait(false);
            var release = JsonSerializer.Deserialize<Release>(data);
            if (release is not { Draft: false, Prerelease: false } ||
                Number(release.Tag, installed: false) is not { } latest)
                throw new JsonException();
            return new Update(latest.ToString(), latest > installed || (latest == installed && Version.Contains('-')));
        }
        catch (JsonException)
        {
            throw new InvalidDataException("Inkrail couldn’t verify the latest release. Try again later.");
        }
        catch (Exception error) when (error is HttpRequestException or OperationCanceledException)
        {
            throw new IOException("Inkrail couldn’t check for updates. Check your connection or try again later.");
        }
    }
}
