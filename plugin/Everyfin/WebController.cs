using System.Security.Cryptography;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Http;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.FileProviders;
using Microsoft.Net.Http.Headers;

namespace Jellyfin.Plugin.Everyfin;

/// <summary>Hands out Everyfin at "everyfin/" of the server. Like Jellyfin's own page it is there for everybody, and whoever opens it signs in.</summary>
[AllowAnonymous]
[ApiExplorerSettings(IgnoreApi = true)]
public sealed class WebController : ControllerBase
{
    // Flutter compiles WebAssembly and writes styles into the page. Pictures, videos and the helper of hls.js are made in the page itself.
    private const string Policy =
        "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self' 'unsafe-inline'; img-src 'self' blob: data:; "
        + "media-src 'self' blob:; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'self'";

    [HttpGet("everyfin/{**path}")]
    [HttpHead("everyfin/{**path}")]
    public async Task<IActionResult> GetFile(string? path)
    {
        if (path is null && !Request.Path.Value!.EndsWith('/'))
        {
            // Not from the root, because only the browser knows in which folder of a proxy the server is.
            return new RedirectResult($"everyfin/{Request.QueryString}");
        }

        if (WebFolder.Find(path, Request.GetTypedHeaders().AcceptEncoding) is not { } file)
        {
            return NotFound();
        }

        Response.Headers.ContentSecurityPolicy = Policy;
        Response.Headers.XContentTypeOptions = "nosniff";
        // The address of someone's server is nobody else's business.
        Response.Headers["Referrer-Policy"] = "same-origin";
        Response.Headers.Vary = HeaderNames.AcceptEncoding;
        Response.Headers.ContentEncoding = file.Encoding;
        Response.Headers.CacheControl = file.IsForEver ? "public, max-age=31536000, immutable" : "no-cache";

        var tag = file.IsForEver ? null : await GetTag(file.File);
        return new FileStreamResult(file.File.CreateReadStream(), file.Type) { EntityTag = tag, EnableRangeProcessing = true };
    }

    // From the content, because every file in a package has the same date.
    private async Task<EntityTagHeaderValue> GetTag(IFileInfo file)
    {
        await using var content = file.CreateReadStream();
        return new($"\"{Convert.ToHexString(await SHA256.HashDataAsync(content, HttpContext.RequestAborted))}\"");
    }
}
