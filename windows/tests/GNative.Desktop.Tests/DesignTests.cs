using GNative.Desktop.Design;

namespace GNative.Desktop.Tests;

public class DesignTests
{
    // GNToken.swift, copied literally: any change on the Swift side must be mirrored here.
    private static readonly (GnToken Token, string Name, string Dark, string Light)[] Expected =
    [
        (GnToken.BgRail, "bg-rail", "#131519", "#DCE0E6"),
        (GnToken.BgSide, "bg-side", "#181B20", "#E9ECF0"),
        (GnToken.BgSurface, "bg-surface", "#1D2025", "#F6F7F9"),
        (GnToken.BgRaised, "bg-raised", "#262A31", "#FFFFFF"),
        (GnToken.BgInset, "bg-inset", "#16181C", "#E6E9EE"),
        (GnToken.BgHover, "bg-hover", "#2A2F37", "#E3E7EC"),
        (GnToken.Border, "border", "#2F343C", "#D3D8DF"),
        (GnToken.Text, "text", "#EEF0F3", "#171A1F"),
        (GnToken.Text2, "text-2", "#AAB0BA", "#4D5561"),
        (GnToken.Text3, "text-3", "#737A86", "#7C8491"),
        (GnToken.AccP, "acc-p", "#FF6A4D", "#E4472A"),
        (GnToken.AccN, "acc-n", "#5AA2FF", "#2671E0"),
        (GnToken.AccA, "acc-a", "#E8CF3A", "#B08F00"),
        (GnToken.OnAcc, "on-acc", "#14161A", "#FFFFFF"),
        (GnToken.Btn, "btn", "#EEF0F3", "#171A1F"),
        (GnToken.OnBtn, "on-btn", "#14161A", "#FFFFFF"),
        (GnToken.Danger, "danger", "#FF6B6B", "#D12F2F"),
        (GnToken.Ok, "ok", "#3DD68C", "#178F55"),
    ];

    [Fact]
    public void EveryTokenIsCoveredByTheExpectedTable()
    {
        Assert.Equal(18, GnTokens.All.Count);
        Assert.Equal(GnTokens.All.OrderBy(token => token), Expected.Select(row => row.Token).OrderBy(token => token));
    }

    [Fact]
    public void TokenValuesMatchTheSwiftValues()
    {
        foreach (var (token, name, dark, light) in Expected)
        {
            Assert.Equal(name, token.DesignName());
            Assert.Equal(dark, token.DarkHex());
            Assert.Equal(light, token.LightHex());
            Assert.Equal(dark, token.Hex(GnTheme.Dark));
            Assert.Equal(light, token.Hex(GnTheme.Light));
            Assert.Equal(dark, token.Rgb(GnTheme.Dark).Hex);
        }
    }

    [Fact]
    public void TokenValuesMatchTheSwiftSourceWhenItIsAvailable()
    {
        var path = SwiftSources.Find(SwiftSources.TokenFile);
        if (path is null)
        {
            return; // Not running from the repository (the remote machine): the literal table above still applies.
        }

        var text = File.ReadAllText(path);
        var dark = SwiftSources.TokenTable(text, "var darkHex", "var lightHex");
        var light = SwiftSources.TokenTable(text, "var lightHex", "func hex(for");
        Assert.Equal(GnTokens.All.Count, dark.Count);
        Assert.Equal(GnTokens.All.Count, light.Count);
        foreach (var token in GnTokens.All)
        {
            var key = char.ToLowerInvariant(token.ToString()[0]) + token.ToString()[1..];
            Assert.Equal(dark[key], token.DarkHex());
            Assert.Equal(light[key], token.LightHex());
        }
    }

    [Fact]
    public void ResourceKeysAreUnique()
    {
        Assert.Equal(GnTokens.All.Count, GnTokens.All.Select(token => token.ResourceKey()).Distinct().Count());
        Assert.Equal("GN.BgRail", GnToken.BgRail.ResourceKey());
    }

    [Fact]
    public void MetricsMatchTheSwiftValues()
    {
        Assert.Equal(76, GnSize.Rail);
        Assert.Equal(216, GnSize.Sidebar);
        Assert.Equal(52, GnSize.ColumnHeader);
        Assert.Equal(440, GnSize.ListIdealWidth);
        Assert.Equal(340, GnSize.ListMinWidth);
        Assert.Equal(640, GnSize.ListMaxWidth);
        Assert.Equal(420, GnSize.ReaderMinWidth);
        Assert.Equal(1100, GnSize.WindowMinWidth);
        Assert.Equal(640, GnSize.WindowMinHeight);
        Assert.Equal(40, GnSize.Spool);
        Assert.Equal(50, GnSize.SpoolActiveRing);
        Assert.Equal(28, GnSize.IconButton);
        Assert.Equal(new[] { 4.0, 6, 7, 8, 9, 12, 14, 22 }, new[] { GnRadius.Chip, GnRadius.MenuItem, GnRadius.Control, GnRadius.Field, GnRadius.Row, GnRadius.Card, GnRadius.Sheet, GnRadius.Toast });
        Assert.Equal(new[] { 2.0, 4, 8, 12, 16, 24, 32 }, new[] { GnSpacing.Xxs, GnSpacing.Xs, GnSpacing.S, GnSpacing.M, GnSpacing.L, GnSpacing.Xl, GnSpacing.Xxl });
    }

    [Fact]
    public void RgbParsesAndFormats()
    {
        Assert.True(GnRgb.TryParse("#ff6a4d", out var color));
        Assert.Equal(new GnRgb(0xFF, 0x6A, 0x4D), color);
        Assert.Equal("#FF6A4D", color.Hex);
        Assert.True(GnRgb.TryParse("5AA2FF", out _));
        Assert.False(GnRgb.TryParse("#12345", out _));
        Assert.False(GnRgb.TryParse("zzzzzz", out _));
        Assert.False(GnRgb.TryParse(null, out _));
        Assert.Throws<FormatException>(() => GnRgb.Parse("nope"));
    }

    [Fact]
    public void ContrastFollowsWcag()
    {
        var black = new GnRgb(0, 0, 0);
        var white = new GnRgb(255, 255, 255);
        Assert.Equal(21, black.Contrast(white), 6);
        Assert.Equal(1, white.Contrast(white), 6);
        Assert.Equal(white.Contrast(black), black.Contrast(white), 12);
    }

    [Fact]
    public void PaletteHasSixteenDistinctColours()
    {
        Assert.Equal(16, AccountPalette.Entries.Count);
        Assert.Equal(16, AccountPalette.Entries.Select(entry => entry.Name).Distinct().Count());
        Assert.Equal(16, AccountPalette.Entries.Select(entry => entry.Tint).Distinct().Count());
    }

    [Fact]
    public void EveryPaletteColourPassesContrast()
    {
        foreach (var entry in AccountPalette.Entries)
        {
            var report = AccountContrast.ReportFor(entry.Tint);
            Assert.True(report.DarkObject >= 3, $"{entry.Name} dark on bg-surface: {report.DarkObject}");
            Assert.True(report.LightObject >= 3, $"{entry.Name} light on bg-surface: {report.LightObject}");
            Assert.True(report.DarkText >= 4.5, $"{entry.Name} on-acc on dark: {report.DarkText}");
            Assert.True(report.LightText >= 4.5, $"{entry.Name} on-acc on light: {report.LightText}");
            Assert.True(report.Passes);
        }
    }

    [Fact]
    public void PaletteMatchesTheSwiftSourceWhenItIsAvailable()
    {
        var path = SwiftSources.Find(SwiftSources.PaletteFile);
        if (path is null)
        {
            return; // Not running from the repository: the other palette tests still apply.
        }

        var swift = SwiftSources.PaletteEntries(File.ReadAllText(path));
        Assert.Equal(16, swift.Count);
        for (var index = 0; index < swift.Count; index++)
        {
            Assert.Equal(swift[index].Name, AccountPalette.Entries[index].Name);
            Assert.Equal(swift[index].Dark, AccountPalette.Entries[index].Tint.DarkHex);
            Assert.Equal(swift[index].Light, AccountPalette.Entries[index].Tint.LightHex);
        }
    }

    [Fact]
    public void FreeColoursExcludeTheUsedOnes()
    {
        var entries = AccountPalette.Entries.Select(entry => entry.Tint).ToList();
        var used = entries.Take(5).Append(entries[9]).ToList();
        var free = AccountPalette.Free(used);
        Assert.Equal(10, free.Count);
        Assert.DoesNotContain(entries[0], free);
        Assert.Equal(entries[5], free[0]);
    }

    [Fact]
    public void PaletteNamesRoundTrip()
    {
        Assert.Equal("Tomato", AccountPalette.NameOf(AccountPalette.Named("Tomato")));
        Assert.Null(AccountPalette.NameOf(new AccountTint("#000000", "#FFFFFF")));
    }
}
