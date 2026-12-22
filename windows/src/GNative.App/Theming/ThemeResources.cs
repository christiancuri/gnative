using GNative.Desktop.Design;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace GNative.App.Theming;

/// <summary>
/// Turns the design tokens and the account palette (GNative.Desktop.Design) into theme resources: one brush per token and
/// per palette colour in each of the Light and Dark theme dictionaries. XAML uses only these (<c>{ThemeResource GN.BgRail}</c>).
/// </summary>
internal static class ThemeResources
{
    private static readonly Dictionary<GnTheme, Dictionary<string, SolidColorBrush>> Brushes = [];

    public static void Install(ResourceDictionary resources)
    {
        foreach (var theme in new[] { GnTheme.Light, GnTheme.Dark })
        {
            var dictionary = new ResourceDictionary();
            var brushes = new Dictionary<string, SolidColorBrush>();
            foreach (var token in GnTokens.All)
            {
                var brush = new SolidColorBrush(ToColor(token.Rgb(theme)));
                dictionary[token.ResourceKey()] = brush;
                brushes[token.ResourceKey()] = brush;
            }

            foreach (var entry in AccountPalette.Entries)
            {
                var key = Desktop.ViewModels.TintKeys.Prefix + entry.Name;
                var brush = new SolidColorBrush(ToColor(entry.Tint.Rgb(theme)));
                dictionary[key] = brush;
                brushes[key] = brush;
            }

            Brushes[theme] = brushes;
            resources.ThemeDictionaries[theme == GnTheme.Dark ? "Dark" : "Light"] = dictionary;
        }
    }

    public static GnTheme ThemeOf(ElementTheme actual) => actual switch
    {
        ElementTheme.Dark => GnTheme.Dark,
        ElementTheme.Light => GnTheme.Light,
        _ => Application.Current.RequestedTheme == ApplicationTheme.Dark ? GnTheme.Dark : GnTheme.Light,
    };

    public static SolidColorBrush Brush(string key, ElementTheme actual) => Brushes[ThemeOf(actual)][key];

    public static SolidColorBrush Brush(GnToken token, ElementTheme actual) => Brush(token.ResourceKey(), actual);

    public static Color Color(GnToken token, ElementTheme actual) => Brush(token, actual).Color;

    public static Color ToColor(GnRgb rgb) => ColorHelper.FromArgb(255, rgb.R, rgb.G, rgb.B);

    public static Color WithAlpha(Color color, double alpha) =>
        ColorHelper.FromArgb((byte)Math.Round(alpha * 255), color.R, color.G, color.B);
}
