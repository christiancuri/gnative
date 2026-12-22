using System.Globalization;
using GNative.Desktop.Design;

namespace GNative.Desktop.Launch;

/// <summary>
/// Command line of the app: <c>--theme light|dark</c> forces the theme (screenshots; default follows the system),
/// <c>--fixtures</c> uses the fictitious mailbox (the only data source until the data phase),
/// <c>--size WIDTHxHEIGHT</c> sizes the window. <c>win run</c> cannot pass environment variables, so everything is an argument.
/// </summary>
public sealed record LaunchOptions
{
    public GnTheme? Theme { get; init; }

    public bool Fixtures { get; init; } = true;

    public (int Width, int Height)? WindowSize { get; init; }

    /// <summary>Arguments that were not understood; the app ignores them but tests can see them.</summary>
    public IReadOnlyList<string> Unrecognized { get; init; } = [];

    public static LaunchOptions Parse(IReadOnlyList<string> args)
    {
        ArgumentNullException.ThrowIfNull(args);
        var options = new LaunchOptions();
        var unrecognized = new List<string>();
        for (var index = 0; index < args.Count; index++)
        {
            var arg = args[index];
            switch (arg.ToLowerInvariant())
            {
                case "--theme" when index + 1 < args.Count && TryTheme(args[index + 1], out var theme):
                    options = options with { Theme = theme };
                    index++;
                    break;
                case "--fixtures":
                    options = options with { Fixtures = true };
                    break;
                case "--size" when index + 1 < args.Count && TrySize(args[index + 1], out var size):
                    options = options with { WindowSize = size };
                    index++;
                    break;
                default:
                    unrecognized.Add(arg);
                    break;
            }
        }

        return options with { Unrecognized = unrecognized };
    }

    private static bool TryTheme(string text, out GnTheme theme)
    {
        switch (text.ToLowerInvariant())
        {
            case "light":
                theme = GnTheme.Light;
                return true;
            case "dark":
                theme = GnTheme.Dark;
                return true;
            default:
                theme = default;
                return false;
        }
    }

    private static bool TrySize(string text, out (int Width, int Height) size)
    {
        size = default;
        var parts = text.ToLowerInvariant().Split('x');
        if (parts.Length != 2
            || !int.TryParse(parts[0], NumberStyles.None, CultureInfo.InvariantCulture, out var width)
            || !int.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out var height)
            || width < 200 || height < 200 || width > 10_000 || height > 10_000)
        {
            return false;
        }

        size = (width, height);
        return true;
    }
}
