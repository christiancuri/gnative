using GNative.Desktop.Design;
using GNative.Desktop.Diagnostics;
using GNative.Desktop.Launch;

namespace GNative.Desktop.Tests;

public class LaunchAndDiagnosticsTests
{
    [Fact]
    public void ThemeFollowsTheSystemByDefault()
    {
        Assert.Null(LaunchOptions.Parse([]).Theme);
        Assert.True(LaunchOptions.Parse([]).Fixtures);
    }

    [Theory]
    [InlineData("light", GnTheme.Light)]
    [InlineData("dark", GnTheme.Dark)]
    [InlineData("DARK", GnTheme.Dark)]
    public void ForcesTheTheme(string value, GnTheme expected) =>
        Assert.Equal(expected, LaunchOptions.Parse(["--theme", value]).Theme);

    [Fact]
    public void ABadThemeIsReportedAndIgnored()
    {
        var options = LaunchOptions.Parse(["--theme", "sepia"]);
        Assert.Null(options.Theme);
        Assert.Equal(["--theme", "sepia"], options.Unrecognized);
        Assert.Equal(["--theme"], LaunchOptions.Parse(["--theme"]).Unrecognized);
    }

    [Fact]
    public void ParsesTheWindowSize()
    {
        Assert.Equal((1280, 800), LaunchOptions.Parse(["--size", "1280x800"]).WindowSize);
        Assert.Null(LaunchOptions.Parse(["--size", "huge"]).WindowSize);
        Assert.Null(LaunchOptions.Parse(["--size", "10x10"]).WindowSize);
        Assert.Null(LaunchOptions.Parse(["--size", "-5x800"]).WindowSize);
    }

    [Fact]
    public void ParsesTheGeneratedThreadCount()
    {
        Assert.Null(LaunchOptions.Parse([]).ThreadCount);
        Assert.Equal(50_000, LaunchOptions.Parse(["--threads", "50000"]).ThreadCount);
        Assert.Equal(1, LaunchOptions.Parse(["--THREADS", "1"]).ThreadCount);
        Assert.Equal(LaunchOptions.MaxThreads, LaunchOptions.Parse(["--threads", "1000000"]).ThreadCount);
        foreach (var bad in new[] { "0", "-3", "many", "1000001", "5.5", "" })
        {
            var options = LaunchOptions.Parse(["--threads", bad]);
            Assert.Null(options.ThreadCount);
            Assert.Equal(["--threads", bad], options.Unrecognized);
        }

        Assert.Equal(["--threads"], LaunchOptions.Parse(["--threads"]).Unrecognized);
    }

    [Fact]
    public void ParsesOptionsInAnyOrder()
    {
        var options = LaunchOptions.Parse(["--fixtures", "--size", "1280x800", "--threads", "5000", "--theme", "light"]);
        Assert.Equal(5000, options.ThreadCount);
        Assert.Equal(GnTheme.Light, options.Theme);
        Assert.Equal((1280, 800), options.WindowSize);
        Assert.Empty(options.Unrecognized);
    }

    [Fact]
    public void LogsLiveInTheDataFolderThatVelopackLeavesAlone()
    {
        var paths = new AppPaths(Path.Combine("root", "gnative Data"));
        Assert.Equal(Path.Combine("root", "gnative Data", "logs"), paths.Logs);
        Assert.Equal("gnative Data", AppPaths.DataFolderName);
        Assert.EndsWith("gnative Data", AppPaths.ForCurrentUser().DataRoot, StringComparison.Ordinal);
    }

    [Fact]
    public void ACrashReportHoldsNoMessageAndNoPaths()
    {
        var directory = Path.Combine(Path.GetTempPath(), "gnative-crash-" + Guid.NewGuid().ToString("N"));
        try
        {
            Exception thrown;
            try
            {
                throw new InvalidOperationException("could not open lia@personal.example in C:\\Users\\someone\\mail.db");
            }
            catch (InvalidOperationException exception)
            {
                thrown = new InvalidOperationException("outer: secret-subject", exception);
            }

            var path = CrashLog.Write(directory, thrown, "0.1.0", new DateTimeOffset(2026, 12, 22, 5, 0, 0, TimeSpan.Zero));
            Assert.NotNull(path);
            Assert.StartsWith(directory, path, StringComparison.Ordinal);
            var text = File.ReadAllText(path);
            Assert.Contains("System.InvalidOperationException", text, StringComparison.Ordinal);
            Assert.Contains("app: 0.1.0", text, StringComparison.Ordinal);
            Assert.Contains("2026-12-22T05:00:00", text, StringComparison.Ordinal);
            Assert.DoesNotContain("lia@personal.example", text, StringComparison.Ordinal);
            Assert.DoesNotContain("secret-subject", text, StringComparison.Ordinal);
            Assert.DoesNotContain("someone", text, StringComparison.Ordinal);
            Assert.DoesNotContain(" in /", text, StringComparison.Ordinal);
            Assert.DoesNotContain(".cs:line", text, StringComparison.Ordinal);
        }
        finally
        {
            if (Directory.Exists(directory))
            {
                Directory.Delete(directory, recursive: true);
            }
        }
    }

    [Fact]
    public void FramesDropTheSourcePath() =>
        Assert.Equal("  at A.B.C(Int32 x)", CrashLog.Frame("   at A.B.C(Int32 x) in C:\\Users\\someone\\File.cs:line 12"));

    [Fact]
    public void ReportingToAnUnwritableFolderDoesNotThrow()
    {
        var file = Path.GetTempFileName();
        try
        {
            // A file where the folder should be: CreateDirectory fails.
            Assert.Null(CrashLog.Write(Path.Combine(file, "logs"), new InvalidOperationException(), "0.1.0", DateTimeOffset.UnixEpoch));
        }
        finally
        {
            File.Delete(file);
        }
    }
}
