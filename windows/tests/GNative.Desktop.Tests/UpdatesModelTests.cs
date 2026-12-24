using GNative.Core.Mail;
using GNative.Desktop.Launch;
using GNative.Desktop.Mail;
using GNative.Desktop.Updates;
using GNative.Desktop.ViewModels;
using GNative.Updates;

namespace GNative.Desktop.Tests;

public sealed class UpdatesModelTests
{
    private sealed class FakeUpdates : IUpdateService
    {
        public event EventHandler? StatusChanged;

        public string? CurrentVersion => "1.2.0";

        public UpdateStatus Status { get; private set; } = new() { Phase = UpdatePhase.Idle };

        public bool AutomaticChecks { get; set; }

        public int Restarts { get; private set; }

        public void Set(UpdateStatus status)
        {
            Status = status;
            StatusChanged?.Invoke(this, EventArgs.Empty);
        }

        public void Start()
        {
        }

        public Task CheckAsync() => Task.CompletedTask;

        public Task<bool> RestartToUpdateAsync()
        {
            Restarts++;
            return Task.FromResult(true);
        }

        public bool IsRestarting => false;

        public bool ApplyOnExit() => false;

        public void CancelRestart()
        {
        }

        public void Dispose()
        {
        }
    }

    [Fact]
    public void The_preview_label_names_the_version_of_the_app()
    {
        using var model = new UpdatesModel(new FakeUpdates(), "0.0.0");
        Assert.Equal("Preview · sample data", model.PreviewLabel);
        Assert.Contains("1.2.0", model.PreviewToolTip, StringComparison.Ordinal);
    }

    [Fact]
    public void A_development_build_uses_the_version_it_was_given()
    {
        using var model = new UpdatesModel(new NoUpdates(), "0.1.0");
        Assert.Contains("0.1.0", model.PreviewToolTip, StringComparison.Ordinal);
        Assert.False(model.IsReady);
    }

    [Fact]
    public async Task The_restart_item_appears_only_when_an_update_is_ready()
    {
        var service = new FakeUpdates();
        using var model = new UpdatesModel(service, "0.0.0");
        var changed = new List<string?>();
        model.PropertyChanged += (_, e) => changed.Add(e.PropertyName);
        Assert.False(model.IsReady);

        service.Set(new() { Phase = UpdatePhase.Downloading, Version = "1.3.0", Progress = 40 });
        Assert.False(model.IsReady);

        service.Set(new() { Phase = UpdatePhase.ReadyToRestart, Version = "1.3.0" });
        Assert.True(model.IsReady);
        Assert.Equal("Restart to update", model.RestartLabel);
        Assert.Equal("Restart to update to version 1.3.0", model.RestartToolTip);
        Assert.Contains(string.Empty, changed);

        Assert.True(await model.RestartAsync());
        Assert.Equal(1, service.Restarts);

        service.Set(new() { Phase = UpdatePhase.Failed, Failure = UpdateFailure.CheckFailed });
        Assert.False(model.IsReady);
    }

    [Fact]
    public void The_main_window_model_carries_the_updates_model()
    {
        var service = new FakeUpdates();
        using var updates = new UpdatesModel(service, "0.0.0");
        var model = new MainWindowViewModel(new FixtureMailSource(), TimeZoneInfo.Utc, FixtureMailSource.TintOf, updates);
        Assert.Same(updates, model.Updates);
        Assert.False(new MainWindowViewModel(new FixtureMailSource(), TimeZoneInfo.Utc, FixtureMailSource.TintOf).Updates.IsReady);
    }

    [Theory]
    [InlineData("http://127.0.0.1:8080/", true)]
    [InlineData("http://127.0.0.1:8080", true)]
    [InlineData("http://[::1]:9/feed/", true)]
    [InlineData("https://127.0.0.1:8080/", false)]
    [InlineData("http://example.com/", false)]
    [InlineData("http://localhost:8080/", false)]
    [InlineData("http://192.168.1.5:8080/", false)]
    [InlineData("http://user@127.0.0.1:8080/", false)]
    [InlineData("file:///C:/feed", false)]
    [InlineData("not a url", false)]
    public void The_update_feed_option_accepts_loopback_http_only(string url, bool accepted)
    {
        var options = LaunchOptions.Parse(["--update-feed", url]);
        Assert.Equal(accepted ? url : null, options.UpdateFeed);
        Assert.Equal(accepted ? 0 : 2, options.Unrecognized.Count);
    }

    [Fact]
    public void The_update_log_keeps_one_line_per_event_and_never_throws()
    {
        var folder = Path.Combine(Path.GetTempPath(), "gnative-updatelog-" + Guid.NewGuid().ToString("N"));
        try
        {
            UpdateLog.Append(folder, "update 1.3.0: ready", new DateTimeOffset(2026, 12, 24, 10, 0, 0, TimeSpan.Zero));
            var text = File.ReadAllText(Path.Combine(folder, "updates.log"));
            Assert.Equal("2026-12-24T10:00:00.0000000Z update 1.3.0: ready\n", text);
            UpdateLog.Append(Path.Combine(folder, "updates.log", "nested"), "x", DateTimeOffset.UtcNow);
        }
        finally
        {
            if (Directory.Exists(folder))
            {
                Directory.Delete(folder, recursive: true);
            }
        }
    }
}
