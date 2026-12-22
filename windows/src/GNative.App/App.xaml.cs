using GNative.App.Theming;
using GNative.Desktop.Launch;
using Microsoft.UI.Xaml;

namespace GNative.App;

/// <summary>The application: registers the theme resources and opens the main window.</summary>
public partial class App : Application
{
    private readonly LaunchOptions _options;
    private MainWindow? _window;

    internal App(LaunchOptions options)
    {
        _options = options;
        Current = this;
        UnhandledException += (_, e) =>
        {
            Program.ReportCrash(e.Exception);
            e.Handled = false;
        };
        try
        {
            InitializeComponent();
        }
        catch (Exception exception)
        {
            Program.ReportCrash(exception);
            throw;
        }
    }

    public static new App? Current { get; private set; }

    internal void BringToFront() => _window?.DispatcherQueue.TryEnqueue(() => _window.BringToFront());

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        try
        {
            // Application.Resources cannot be read from the constructor (E_UNEXPECTED); the theme resources go in here,
            // before the first window so every {ThemeResource GN.*} resolves.
            ThemeResources.Install(Resources);
            _window = new MainWindow(_options);
            _window.Activate();
        }
        catch (Exception exception)
        {
            Program.ReportCrash(exception);
            throw;
        }
    }
}
