namespace GNative.Desktop.Design;

/// <summary>A per-account colour: one value for the dark theme and one for the light theme.</summary>
public sealed record AccountTint(string DarkHex, string LightHex)
{
    public string Hex(GnTheme theme) => theme == GnTheme.Dark ? DarkHex : LightHex;

    public GnRgb Rgb(GnTheme theme) => GnRgb.Parse(Hex(theme));
}

/// <summary>Contrast rules for account colours: a graphic object on bg-surface (3:1) that carries on-acc text (4.5:1), in each theme.</summary>
public static class AccountContrast
{
    public const double ObjectMinimum = 3.0;
    public const double TextMinimum = 4.5;

    public readonly record struct Report(double DarkObject, double DarkText, double LightObject, double LightText)
    {
        public bool Passes =>
            DarkObject >= ObjectMinimum && LightObject >= ObjectMinimum
            && DarkText >= TextMinimum && LightText >= TextMinimum;
    }

    public static Report ReportFor(AccountTint tint)
    {
        ArgumentNullException.ThrowIfNull(tint);
        var dark = tint.Rgb(GnTheme.Dark);
        var light = tint.Rgb(GnTheme.Light);
        return new Report(
            dark.Contrast(GnToken.BgSurface.Rgb(GnTheme.Dark)),
            dark.Contrast(GnToken.OnAcc.Rgb(GnTheme.Dark)),
            light.Contrast(GnToken.BgSurface.Rgb(GnTheme.Light)),
            light.Contrast(GnToken.OnAcc.Rgb(GnTheme.Light)));
    }
}

/// <summary>The 16 account colours of HANDOFF-3 section 2.5, with the light values already adjusted for contrast.</summary>
public static class AccountPalette
{
    public sealed record Entry(string Name, AccountTint Tint);

    public static IReadOnlyList<Entry> Entries { get; } =
    [
        new("Tomato", new("#FF6A4D", "#D83B1E")),
        new("Orange", new("#FF9447", "#C0570E")),
        new("Amber", new("#F5B83D", "#9E6C14")),
        new("Citron", new("#E8CF3A", "#8D7315")),
        new("Lime", new("#A8D94A", "#518313")),
        new("Green", new("#4FD17A", "#13873F")),
        new("Mint", new("#4FD1A1", "#128661")),
        new("Teal", new("#3CC8C8", "#168383")),
        new("Sky", new("#4DB8F0", "#167CB4")),
        new("Blue", new("#5AA2FF", "#2671E0")),
        new("Indigo", new("#7C8CFF", "#4B58DB")),
        new("Violet", new("#A58BFF", "#7350E0")),
        new("Purple", new("#C77DFF", "#9A3FDB")),
        new("Pink", new("#F27CB1", "#CE3B83")),
        new("Rose", new("#FF6F91", "#D9335E")),
        new("Graphite", new("#A3B1C6", "#5F6E85")),
    ];

    public static AccountTint Named(string name) =>
        Entries.First(entry => entry.Name == name).Tint;

    /// <summary>Palette name of a tint, or null for a custom colour.</summary>
    public static string? NameOf(AccountTint tint) =>
        Entries.FirstOrDefault(entry => entry.Tint == tint)?.Name;

    /// <summary>Palette colours that are not in <paramref name="used"/>, in palette order.</summary>
    public static IReadOnlyList<AccountTint> Free(IEnumerable<AccountTint> used)
    {
        var taken = used.ToHashSet();
        return [.. Entries.Select(entry => entry.Tint).Where(tint => !taken.Contains(tint))];
    }
}
