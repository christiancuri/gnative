using System.Globalization;
using System.Net;
using GNative.Desktop.Design;

namespace GNative.Desktop.Launch;

/// <summary>
/// Command line of the app: <c>--theme light|dark</c> forces the theme (screenshots; default follows the system),
/// <c>--fixtures</c> uses the fictitious mailbox (the only data source until the data phase),
/// <c>--size WIDTHxHEIGHT</c> sizes the window, <c>--update-feed http://127.0.0.1:PORT/</c> reads updates from a server on this machine
/// for this run only (rehearsals; loopback <c>http</c> only), <c>--threads N</c> fills the fixture mailbox with N generated conversations
/// (list stress runs; without it the hand-written fixtures are used). <c>win run</c> cannot pass environment variables, so everything is an argument.
/// </summary>
public sealed record LaunchOptions
{
    /// <summary>Upper bound of <c>--threads</c>, so a typo cannot ask for gigabytes.</summary>
    public const int MaxThreads = 1_000_000;

    public GnTheme? Theme { get; init; }

    public bool Fixtures { get; init; } = true;

    public (int Width, int Height)? WindowSize { get; init; }

    /// <summary>Number of generated fictitious conversations (1 to 1,000,000), or null for the hand-written fixtures.</summary>
    public int? ThreadCount { get; init; }

    /// <summary>A feed on this machine (loopback <c>http</c> only), or null for the real one.</summary>
    public string? UpdateFeed { get; init; }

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
                case "--update-feed" when index + 1 < args.Count && IsLocalServer(args[index + 1]):
                    options = options with { UpdateFeed = args[index + 1] };
                    index++;
                    break;
                case "--threads" when index + 1 < args.Count && TryCount(args[index + 1], out var count):
                    options = options with { ThreadCount = count };
                    index++;
                    break;
                default:
                    unrecognized.Add(arg);
                    break;
            }
        }

        return options with { Unrecognized = unrecognized };
    }

    /// <summary>
    /// The address itself, not a name (what a name means is configurable), over plain <c>http</c>, with no user part, which
    /// can make a URL look local. It can never point the app at another computer.
    /// </summary>
    internal static bool IsLocalServer(string url) =>
        Uri.TryCreate(url, UriKind.Absolute, out var uri) && uri.Scheme == Uri.UriSchemeHttp && uri.UserInfo.Length == 0
        && IPAddress.TryParse(uri.Host.Trim('[', ']'), out var address) && IPAddress.IsLoopback(address);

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

    private static bool TryCount(string text, out int count) =>
        int.TryParse(text, NumberStyles.None, CultureInfo.InvariantCulture, out count) && count is >= 1 and <= MaxThreads;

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
