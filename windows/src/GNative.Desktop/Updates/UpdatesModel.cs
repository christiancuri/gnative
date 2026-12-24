using GNative.Desktop.ViewModels;
using GNative.Updates;

// CA1822: x:Bind in the main window reads these two through the instance, so they cannot be static.
#pragma warning disable CA1822

namespace GNative.Desktop.Updates;

/// <summary>
/// What the main window shows about updates: the "Restart to update" item of the rail, and the "Preview" label of the
/// title area. This build shows sample data only, so the label says so.
/// </summary>
public sealed class UpdatesModel : ObservableObject, IDisposable
{
    private readonly IUpdateService _service;
    private readonly string _version;

    /// <param name="service">The update service.</param>
    /// <param name="version">The program's own version, for a build that was not installed by the setup.</param>
    public UpdatesModel(IUpdateService service, string version)
    {
        ArgumentNullException.ThrowIfNull(service);
        ArgumentException.ThrowIfNullOrEmpty(version);
        _service = service;
        _version = service.CurrentVersion ?? version;
        service.StatusChanged += OnStatusChanged;
    }

    public string PreviewLabel => "Preview · sample data";

    /// <summary>Shown when hovering the preview label.</summary>
    public string PreviewToolTip => $"gnative {_version}. A preview with sample data: Gmail arrives in a later version.";

    /// <summary>A newer version is downloaded and waits for a restart.</summary>
    public bool IsReady => _service.Status.Phase == UpdatePhase.ReadyToRestart;

    public string RestartLabel => "Restart to update";

    public string RestartToolTip => _service.Status.Version is { Length: > 0 } version
        ? $"Restart to update to version {version}"
        : "Restart to update";

    public string RestartAutomationName => RestartToolTip;

    /// <summary>Closes the app; the update is installed and the new version opens. Does nothing when no update is ready.</summary>
    public Task<bool> RestartAsync() => _service.RestartToUpdateAsync();

    public void Dispose() => _service.StatusChanged -= OnStatusChanged;

    private void OnStatusChanged(object? sender, EventArgs e) => Raise(string.Empty);
}
