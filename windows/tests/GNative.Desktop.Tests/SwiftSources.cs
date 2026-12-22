using System.Text.RegularExpressions;

namespace GNative.Desktop.Tests;

/// <summary>
/// Finds the Swift design sources of the macOS app by walking up from the test binaries. Present when the tests run
/// from the repository (the Mac); absent on the remote Windows machine, which only gets windows/. The parity tests that
/// read them return early when they are absent: the literal tables in the tests still run everywhere.
/// </summary>
internal static class SwiftSources
{
    public static string? Find(string relativePath)
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
        {
            var candidate = Path.Combine(dir.FullName, relativePath);
            if (File.Exists(candidate))
            {
                return candidate;
            }
        }

        return null;
    }

    public static readonly string TokenFile = Path.Combine("Packages", "GNativeKit", "Sources", "GNDesign", "GNToken.swift");

    public static readonly string PaletteFile = Path.Combine("Packages", "GNativeKit", "Sources", "GNDesign", "AccountPalette.swift");

    /// <summary>The <c>case .name: "#HEX"</c> lines between two markers of the token file, by case name.</summary>
    public static Dictionary<string, string> TokenTable(string text, string fromMarker, string toMarker)
    {
        var start = text.IndexOf(fromMarker, StringComparison.Ordinal);
        var end = text.IndexOf(toMarker, start, StringComparison.Ordinal);
        var segment = text[start..end];
        return Regex.Matches(segment, "case \\.(\\w+): \"(#[0-9A-Fa-f]{6})\"")
            .ToDictionary(match => match.Groups[1].Value, match => match.Groups[2].Value.ToUpperInvariant());
    }

    public static List<(string Name, string Dark, string Light)> PaletteEntries(string text) =>
        [.. Regex.Matches(text, "entry\\(\"(\\w+)\", dark: \"(#[0-9A-Fa-f]{6})\", light: \"(#[0-9A-Fa-f]{6})\"\\)")
            .Select(match => (match.Groups[1].Value, match.Groups[2].Value.ToUpperInvariant(), match.Groups[3].Value.ToUpperInvariant()))];
}
