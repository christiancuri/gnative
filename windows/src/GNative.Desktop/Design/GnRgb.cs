using System.Globalization;

namespace GNative.Desktop.Design;

/// <summary>An sRGB colour with the WCAG 2 maths the design system needs (ported from ColorMath.swift).</summary>
public readonly record struct GnRgb(byte R, byte G, byte B)
{
    /// <summary>Parses <c>#RRGGBB</c> (the <c>#</c> is optional).</summary>
    public static bool TryParse(string? hex, out GnRgb color)
    {
        color = default;
        var text = hex?.Trim() ?? string.Empty;
        if (text.StartsWith('#'))
        {
            text = text[1..];
        }

        if (text.Length != 6 || !uint.TryParse(text, NumberStyles.AllowHexSpecifier, CultureInfo.InvariantCulture, out var value))
        {
            return false;
        }

        color = new GnRgb((byte)(value >> 16), (byte)(value >> 8), (byte)value);
        return true;
    }

    public static GnRgb Parse(string hex) =>
        TryParse(hex, out var color) ? color : throw new FormatException($"Not a #RRGGBB colour: '{hex}'.");

    /// <summary><c>#RRGGBB</c>, upper case.</summary>
    public string Hex => string.Create(CultureInfo.InvariantCulture, $"#{R:X2}{G:X2}{B:X2}");

    /// <summary>WCAG 2 relative luminance.</summary>
    public double RelativeLuminance =>
        (0.2126 * Linear(R)) + (0.7152 * Linear(G)) + (0.0722 * Linear(B));

    /// <summary>WCAG 2 contrast ratio, 1 to 21, symmetric.</summary>
    public double Contrast(GnRgb other)
    {
        var first = RelativeLuminance;
        var second = other.RelativeLuminance;
        return (Math.Max(first, second) + 0.05) / (Math.Min(first, second) + 0.05);
    }

    private static double Linear(byte channel)
    {
        var c = channel / 255.0;
        return c <= 0.04045 ? c / 12.92 : Math.Pow((c + 0.055) / 1.055, 2.4);
    }
}
