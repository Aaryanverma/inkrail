using System.Net;
using System.Text.Json;
using Inkrail.Windows;

// Exercise the shared Windows/Linux checker without contacting GitHub.
internal static class ReleaseChecks
{
    private sealed class Feed : HttpMessageHandler
    {
        internal string Body = "";
        internal HttpStatusCode Status = HttpStatusCode.OK;
        internal int Calls;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            Calls++;
            if (request.Method != HttpMethod.Get || request.Content != null ||
                request.RequestUri?.AbsoluteUri != "https://api.github.com/repos/Aaryanverma/inkrail/releases/latest" ||
                request.Headers.UserAgent.ToString() != "Inkrail")
                throw new InvalidOperationException("Unexpected request for release information.");
            return Task.FromResult(new HttpResponseMessage(Status) { Content = new StringContent(Body) });
        }
    }

    internal static async Task Run()
    {
        var feed = new Feed();
        using var client = new HttpClient(feed);
        var store = new AppRelease("0.1.3", true);
        try { await store.CheckAsync(client); }
        catch (InvalidOperationException) { }
        if (feed.Calls != 0 || store.Page != "https://apps.microsoft.com/detail/9nq2fds73hpz")
            throw new InvalidOperationException("The Store build should use the Store only.");

        foreach (var (installed, tag, available) in new[]
        {
            ("0.1.9", "v0.1.10", true), ("0.1.10", "0.1.10", false),
            ("0.10.0", "v0.9.12", false), ("0.2.0-rc.1", "v0.2.0", true),
            ("1.0.0-beta", "v0.2.1", false), ("1.9.9", "v2.0.0", true)
        })
        {
            feed.Body = JsonSerializer.Serialize(new { tag_name = tag, draft = false, prerelease = false,
                html_url = "https://example.invalid/" });
            var app = new AppRelease(installed, false);
            var result = await app.CheckAsync(client);
            if (result.Available != available || result.Latest != tag.TrimStart('v') ||
                app.Page != "https://github.com/Aaryanverma/inkrail/releases/latest")
                throw new InvalidOperationException($"Wrong release result for {installed} and {tag}.");
        }

        foreach (string body in new[]
        {
            "invalid", "{}", """{"tag_name":"v1.0.0"}""",
            """{"tag_name":"v1.0.0","draft":true,"prerelease":false}""",
            """{"tag_name":"v1.0.0","draft":false,"prerelease":true}""",
            """{"tag_name":"v1.0.0-rc","draft":false,"prerelease":false}""",
            """{"tag_name":"1.0","draft":false,"prerelease":false}""",
            """{"tag_name":"1.01.2","draft":false,"prerelease":false}""",
            """{"tag_name":"v1.2.3/redirect","draft":false,"prerelease":false}"""
        })
        {
            feed.Body = body;
            try { await new AppRelease("0.1.3", false).CheckAsync(client); }
            catch (InvalidDataException) { continue; }
            throw new InvalidOperationException("Accepted an invalid release.");
        }
        feed.Status = HttpStatusCode.TooManyRequests;
        try { await new AppRelease("0.1.3", false).CheckAsync(client); }
        catch (IOException) { Console.WriteLine("Passed release checks."); return; }
        throw new InvalidOperationException("The release check ignored an HTTP error.");
    }
}
