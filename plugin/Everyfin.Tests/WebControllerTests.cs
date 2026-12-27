using System.Net;
using Xunit;

namespace Jellyfin.Plugin.Everyfin.Tests;

public sealed class WebControllerTests(WebServer sut) : IClassFixture<WebServer>
{
    private const string Main = "/everyfin/main.3f2a9c41d07be5a8.js";
    private const string Engine = "/everyfin/engine.90c4be1f6a3d2857.wasm";

    [Theory]
    [InlineData("/everyfin/", "text/html")]
    [InlineData("/everyfin/index.html", "text/html")]
    [InlineData("/Everyfin/", "text/html")]
    [InlineData(Main, "text/javascript")]
    [InlineData("/everyfin/main.dart.7be5a83f2a9c41d0.mjs", "text/javascript")]
    [InlineData(Engine, "application/wasm")]
    [InlineData("/everyfin/version.json", "application/json")]
    [InlineData("/everyfin/5c1e0a77d2b94f36/assets/NOTICES", "application/octet-stream")]
    public async Task A_file_has_its_type(string address, string type)
    {
        using var answer = await sut.Ask(address);

        Assert.Equal(HttpStatusCode.OK, answer.StatusCode);
        Assert.Equal(type, answer.Content.Headers.ContentType?.MediaType);
        Assert.Equal("nosniff", Header(answer, "X-Content-Type-Options"));
    }

    [Theory]
    [InlineData("/everyfin", "everyfin/")]
    [InlineData("/everyfin?from=here", "everyfin/?from=here")]
    public async Task The_address_without_a_slash_leads_to_the_one_with_it_also_behind_a_folder(string address, string target)
    {
        using var answer = await sut.Ask(address);

        Assert.Equal(HttpStatusCode.Redirect, answer.StatusCode);
        Assert.Equal(target, Header(answer, "Location"));
    }

    [Theory]
    [InlineData("gzip, deflate, br, zstd", "br", "brotli")]
    [InlineData("gzip, deflate", "gzip", "gzip")]
    [InlineData("br;q=0, *", "gzip", "gzip")]
    [InlineData("*", "br", "brotli")]
    public async Task A_file_that_lies_there_packed_is_handed_out_as_the_browser_can_unpack_it(string accepts, string encoding, string packer)
    {
        using var answer = await sut.Ask(Main, [$"Accept-Encoding: {accepts}"]);

        Assert.Equal(encoding, Header(answer, "Content-Encoding"));
        Assert.Equal($"main.js, packed with {packer}\n", await Read(answer));
        Assert.Equal("text/javascript", answer.Content.Headers.ContentType?.MediaType);
        Assert.Equal("Accept-Encoding", Header(answer, "Vary"));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("identity")]
    [InlineData("gzip;q=0, br;q=0")]
    public async Task Whoever_cannot_unpack_gets_the_file_itself(string? accepts)
    {
        using var answer = await sut.Ask(Main, accepts is null ? [] : [$"Accept-Encoding: {accepts}"]);

        Assert.Null(Header(answer, "Content-Encoding"));
        Assert.Equal("document.title = \"Everyfin runs\";\n", await Read(answer));
        Assert.Equal("Accept-Encoding", Header(answer, "Vary"));
    }

    [Theory]
    [InlineData(Main)]
    [InlineData("/everyfin/5c1e0a77d2b94f36/assets/NOTICES")]
    public async Task What_changes_its_name_with_its_content_is_kept_for_ever(string address)
    {
        using var answer = await sut.Ask(address);

        Assert.Equal("public, max-age=31536000, immutable", Header(answer, "Cache-Control"));
    }

    [Theory]
    [InlineData("/everyfin/")]
    [InlineData("/everyfin/version.json")]
    public async Task Everything_else_is_asked_for_anew_each_time_and_sent_only_when_it_has_changed(string address)
    {
        using var first = await sut.Ask(address);
        var tag = Header(first, "ETag")!;

        using var second = await sut.Ask(address, [$"If-None-Match: {tag}"]);
        using var other = await sut.Ask(address, ["If-None-Match: \"another\""]);

        Assert.Equal("no-cache", Header(first, "Cache-Control"));
        Assert.Equal(HttpStatusCode.NotModified, second.StatusCode);
        Assert.Equal("no-cache", Header(second, "Cache-Control"));
        Assert.Empty(await Read(second));
        Assert.Equal(HttpStatusCode.OK, other.StatusCode);
    }

    // Everything in a package has the same date, so an older page would pass for the newest one.
    [Fact]
    public async Task No_file_is_told_from_another_by_its_date()
    {
        using var answer = await sut.Ask("/everyfin/", ["If-Modified-Since: Fri, 01 Jan 2100 00:00:00 GMT"]);

        Assert.Equal(HttpStatusCode.OK, answer.StatusCode);
        Assert.Null(Header(answer, "Last-Modified"));
    }

    [Fact]
    public async Task Each_way_of_packing_has_a_tag_of_its_own()
    {
        var tags = new HashSet<string?>();
        foreach (var accepts in new[] { "identity", "gzip", "br" })
        {
            using var answer = await sut.Ask("/everyfin/", [$"Accept-Encoding: {accepts}"]);
            tags.Add(Header(answer, "ETag"));
        }

        Assert.Equal(3, tags.Count);
    }

    [Fact]
    public async Task Head_says_the_same_without_the_content()
    {
        using var answer = await sut.Ask(Engine, method: HttpMethod.Head);

        Assert.Equal(HttpStatusCode.OK, answer.StatusCode);
        Assert.Equal(11, answer.Content.Headers.ContentLength);
        Assert.Equal("application/wasm", answer.Content.Headers.ContentType?.MediaType);
        Assert.Empty(await Read(answer));
    }

    [Fact]
    public async Task A_part_of_a_file_can_be_had()
    {
        using var answer = await sut.Ask(Engine, ["Range: bytes=2-4"]);
        using var beyond = await sut.Ask(Engine, ["Range: bytes=100-"]);

        Assert.Equal(HttpStatusCode.PartialContent, answer.StatusCode);
        Assert.Equal("bytes 2-4/11", Header(answer, "Content-Range"));
        Assert.Equal("234", await Read(answer));
        Assert.Equal(HttpStatusCode.RequestedRangeNotSatisfiable, beyond.StatusCode);
    }

    [Theory]
    [InlineData("/everyfin/")]
    [InlineData(Main)]
    public async Task Only_our_own_files_and_the_server_are_let_in(string address)
    {
        using var answer = await sut.Ask(address);
        var policy = Header(answer, "Content-Security-Policy")!;

        Assert.StartsWith("default-src 'self';", policy, StringComparison.Ordinal);
        Assert.DoesNotContain("http", policy, StringComparison.Ordinal);
        Assert.DoesNotContain("'unsafe-eval'", policy, StringComparison.Ordinal);
        Assert.Equal("same-origin", Header(answer, "Referrer-Policy"));
    }

    [Theory]
    [InlineData("/everyfin/nothing.js")]
    [InlineData("/everyfin/5c1e0a77d2b94f36")]
    [InlineData("/everyfin/5c1e0a77d2b94f36/assets/")]
    [InlineData("/everyfin/.build_id")]
    [InlineData("/everyfin/%2e%2e/Jellyfin.Plugin.Everyfin.dll")]
    [InlineData("/everyfin/..%2fJellyfin.Plugin.Everyfin.dll")]
    [InlineData("/everyfin/..%5cJellyfin.Plugin.Everyfin.dll")]
    [InlineData("/everyfin/5c1e0a77d2b94f36/%2e%2e/%2e%2e/Jellyfin.Plugin.Everyfin.dll")]
    [InlineData("/everyfin//etc/passwd")]
    [InlineData("/everyfin/%2fetc%2fpasswd")]
    public async Task Nothing_else_is_there(string address)
    {
        Assert.True(File.Exists(Path.Combine(AppContext.BaseDirectory, "Jellyfin.Plugin.Everyfin.dll")));

        using var answer = await sut.Ask(address);

        Assert.Equal(HttpStatusCode.NotFound, answer.StatusCode);
    }

    private static string? Header(HttpResponseMessage answer, string name) =>
        answer.Headers.TryGetValues(name, out var values) || answer.Content.Headers.TryGetValues(name, out values)
            ? string.Join(", ", values)
            : null;

    private static Task<string> Read(HttpResponseMessage answer) =>
        answer.Content.ReadAsStringAsync(TestContext.Current.CancellationToken);
}
