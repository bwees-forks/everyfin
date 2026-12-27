using System.Reflection;
using Xunit;

namespace Jellyfin.Plugin.Everyfin.Tests;

public sealed class PluginTests
{
    [Fact]
    public void Jellyfin_learns_its_name_and_its_version()
    {
        var sut = new Plugin();

        Assert.Equal("Everyfin", sut.Name);
        Assert.Equal(typeof(Plugin).Assembly.GetName().Version, sut.Version);
        Assert.Equal(typeof(Plugin).Assembly.Location, sut.AssemblyFilePath);
    }

    [Fact]
    public void Its_page_is_in_the_menu_and_names_the_version()
    {
        var page = Assert.Single(new Plugin().GetPages());
        var assembly = typeof(Plugin).Assembly;

        using var content = new StreamReader(assembly.GetManifestResourceStream(page.EmbeddedResourcePath)!);
        var text = content.ReadToEnd();

        var version = assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()!.InformationalVersion;
        Assert.True(page.EnableInMainMenu);
        Assert.Contains($"<p>Version {version}</p>", text, StringComparison.Ordinal);
        Assert.Contains("ApiClient.getUrl('everyfin/');", text, StringComparison.Ordinal);
    }
}
