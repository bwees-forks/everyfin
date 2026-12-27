using System.Net;
using System.Reflection;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;
using Xunit;

namespace Jellyfin.Plugin.Everyfin.Tests;

/// <summary>A web server with nothing but the plugin in it, which hands out the folder "web" beside it.</summary>
public sealed class WebServer : IAsyncLifetime
{
    private readonly WebApplication _app;
    private HttpClient? _client;

    public WebServer()
        : this(typeof(WebController).Assembly)
    {
    }

    internal WebServer(Assembly plugin)
    {
        var builder = WebApplication.CreateSlimBuilder();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        builder.Services.AddResponseCompression();
        builder.Services.AddControllers().AddApplicationPart(plugin);
        builder.Logging.ClearProviders();
        _app = builder.Build();
        _app.UseResponseCompression();
        _app.MapControllers();
    }

    public async ValueTask InitializeAsync()
    {
        await _app.StartAsync();
        _client = new(new SocketsHttpHandler { AllowAutoRedirect = false, AutomaticDecompression = DecompressionMethods.None })
        {
            BaseAddress = new(_app.Urls.Single()),
        };
    }

    public async ValueTask DisposeAsync()
    {
        _client?.Dispose();
        await _app.DisposeAsync();
    }

    /// <summary>Asks for an address, with headers as "Name: value".</summary>
    public async Task<HttpResponseMessage> Ask(string address, string[]? headers = null, HttpMethod? method = null)
    {
        using var request = new HttpRequestMessage(method ?? HttpMethod.Get, address);
        foreach (var header in headers ?? [])
        {
            var (name, value) = (header[..header.IndexOf(':')], header[(header.IndexOf(':') + 1)..].Trim());
            Assert.True(request.Headers.TryAddWithoutValidation(name, value));
        }

        return await _client!.SendAsync(request, TestContext.Current.CancellationToken);
    }
}
