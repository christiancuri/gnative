using GNative.Desktop.Diagnostics;
using GNative.Desktop.Launch;
using GNative.Updates;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.Windows.AppLifecycle;

namespace GNative.App;

/// <summary>
/// Entry point. Single instance per user: a second launch hands its activation to the running instance and exits.
/// A crash writes a report without personal data to <c>%LOCALAPPDATA%\gnative Data\logs</c>.
/// </summary>
public static class Program
{
    /// <summary>AppInstance keys are per user, so two users on the same machine each get their own instance.</summary>
    private const string InstanceKey = "dev.christiancuri.gnative.main";

    [STAThread]
    private static int Main(string[] args)
    {
        // First: when Setup or the updater started this process for an install or update hook, the process ends here.
        // Before the single instance check, which would hand the hook over to the running app.
        InstallHooks.Build().Run();
        InstallCrashHandlers();
        WinRT.ComWrappersSupport.InitializeComWrappers();
        var instance = AppInstance.FindOrRegisterForKey(InstanceKey);
        if (!instance.IsCurrent)
        {
            // Only the running instance may take the foreground when it handles this launch.
            _ = Native.AllowSetForegroundWindow(instance.ProcessId);
            var activation = AppInstance.GetCurrent().GetActivatedEventArgs();
            // Redirect off the STA thread: waiting on it here would block the COM call it needs.
            Task.Run(() => instance.RedirectActivationToAsync(activation).AsTask()).Wait();
            return 0;
        }

        var options = LaunchOptions.Parse(args);
        instance.Activated += (_, _) => App.Current?.BringToFront();
        Application.Start(callback =>
        {
            var context = new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread());
            SynchronizationContext.SetSynchronizationContext(context);
            _ = new App(options);
            GC.KeepAlive(callback);
        });
        return 0;
    }

    internal static void ReportCrash(Exception? exception)
    {
        if (exception is null)
        {
            return;
        }

        var version = typeof(Program).Assembly.GetName().Version?.ToString() ?? "unknown";
        _ = CrashLog.Write(AppPaths.ForCurrentUser().Logs, exception, version, DateTimeOffset.UtcNow);
    }

    private static void InstallCrashHandlers()
    {
        AppDomain.CurrentDomain.UnhandledException += (_, e) => ReportCrash(e.ExceptionObject as Exception);
        TaskScheduler.UnobservedTaskException += (_, e) =>
        {
            ReportCrash(e.Exception);
            e.SetObserved();
        };
    }
}
