#if GN_BENCH
#pragma warning disable CA2007 // The harness is UI code: every await must resume on the UI thread, so ConfigureAwait(false) is wrong here.
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
using GNative.App.Controls;
using GNative.Core.Mail;
using GNative.Desktop.Mail;
using GNative.Desktop.ViewModels;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using Windows.Foundation;

namespace GNative.App.Bench;

/// <summary>
/// WIN-03 measurement (built only with <c>-p:GnBench=true</c>, started by <c>--bench RESULT.json</c>): drives the real window with real
/// mouse and key input and writes timings, UI-thread stalls, memory and realized containers as JSON. Not part of the product build.
/// </summary>
internal sealed class ListBench
{
    private static readonly JsonSerializerOptions JsonOptions = new() { WriteIndented = true };

    private readonly Window _window;
    private readonly ListView _list;
    private readonly FrameworkElement _root;
    private readonly FrameworkElement _filterBar;
    private readonly MainWindowViewModel _vm;
    private readonly FixtureMailSource _source;
    private readonly string _outPath;
    private readonly nint _hwnd;
    private readonly Dictionary<string, object?> _result = [];
    private readonly TaskCompletionSource _firstThread = new();
    private int _binds;

    public ListBench(Window window, nint hwnd, ListView list, FrameworkElement root, FrameworkElement filterBar, MainWindowViewModel vm, FixtureMailSource source, string outPath)
    {
        _window = window;
        _hwnd = hwnd;
        _list = list;
        _root = root;
        _filterBar = filterBar;
        _vm = vm;
        _source = source;
        _outPath = outPath;
        list.ContainerContentChanging += (_, args) =>
        {
            if (args.Phase == 0 && !args.InRecycleQueue)
            {
                _binds++;
                if (args.Item is ThreadListEntry { IsThread: true })
                {
                    _firstThread.TrySetResult();
                }
            }
        };
    }

    public static string? PathFromArguments()
    {
        var args = Environment.GetCommandLineArgs();
        var index = Array.FindIndex(args, arg => string.Equals(arg, "--bench", StringComparison.OrdinalIgnoreCase));
        return index >= 0 && index + 1 < args.Length ? args[index + 1] : null;
    }

    /// <summary>Screenshot mode (<c>--bench-hold wheel|drag</c>): scroll with real input, click a row, then stay open for a minute.</summary>
    private async Task HoldAsync(string how)
    {
        for (var attempt = 0; attempt < 5 && BenchNative.ForegroundWindow() != _hwnd; attempt++)
        {
            BenchNative.Foreground(_hwnd);
            await Task.Delay(600);
        }

        await Task.Delay(1500);
        if (how == "none")
        {
            await Task.Delay(60_000);
            return;
        }

        var scroller = Descendants(_list).OfType<ScrollViewer>().First();
        if (how == "drag")
        {
            await DragScrollbar(scroller);
        }
        else
        {
            var (lx, ly, lw, lh) = ScreenBounds(_list);
            BenchNative.MoveTo((int)(lx + (lw / 2)), (int)(ly + (lh / 2)));
            await Task.Delay(300);
            for (var i = 0; i < 30; i++)
            {
                BenchNative.WheelNotches(-1);
                await Task.Delay(40);
            }
        }

        await Task.Delay(800);
        await ClickRow(2);
        var grid = (Grid)_list.Parent;
        _result["layout"] = new Dictionary<string, object?>
        {
            ["listActualHeight"] = _list.ActualHeight,
            ["listScreen"] = ScreenBounds(_list),
            ["viewport"] = scroller.ViewportHeight,
            ["scrollerActual"] = scroller.ActualHeight,
            ["rows"] = grid.RowDefinitions.Select(row => row.ActualHeight).ToArray(),
            ["gridActual"] = grid.ActualHeight,
            ["rootActual"] = _root.ActualHeight,
            ["clip"] = _list.Clip?.Rect.ToString(CultureInfo.InvariantCulture) ?? "none",
            ["scrollerClip"] = scroller.Clip?.Rect.ToString(CultureInfo.InvariantCulture) ?? "none",
            ["gridClip"] = grid.Clip?.Rect.ToString(CultureInfo.InvariantCulture) ?? "none",
            ["presenterChain"] = string.Join(" > ", Chain(scroller)),
        };
        File.WriteAllText(_outPath, JsonSerializer.Serialize(_result, JsonOptions));
        await Task.Delay(60_000);
    }

    private static List<string> Chain(DependencyObject start)
    {
        var chain = new List<string>();
        for (var node = VisualTreeHelper.GetParent(start); node is not null; node = VisualTreeHelper.GetParent(node))
        {
            chain.Add(node is FrameworkElement element ? $"{node.GetType().Name}[{element.ActualHeight:0}{(element.Clip is null ? string.Empty : ",clip")}]" : node.GetType().Name);
        }

        return chain;
    }

    public async Task RunAsync()
    {
        var args = Environment.GetCommandLineArgs();
        var hold = Array.FindIndex(args, arg => string.Equals(arg, "--bench-hold", StringComparison.OrdinalIgnoreCase));
        if (hold >= 0 && hold + 1 < args.Length)
        {
            await HoldAsync(args[hold + 1]);
            _window.Close();
            return;
        }

        _result["startedAt"] = DateTime.Now.ToString("s", CultureInfo.InvariantCulture);
        _result["threads"] = _vm.Entries.Count(entry => entry.IsThread);
        try
        {
            using var monitor = new StallMonitor(_window.DispatcherQueue);
            await Launch();
            await Task.Delay(2000);
            _result["afterLaunch"] = Snapshot();
            for (var attempt = 0; attempt < 5 && BenchNative.ForegroundWindow() != _hwnd; attempt++)
            {
                BenchNative.Foreground(_hwnd);
                await Task.Delay(600);
            }

            _result["foreground"] = BenchNative.ForegroundWindow() == _hwnd;
            if (BenchNative.ForegroundWindow() != _hwnd)
            {
                // Real input would land in another window: stop before sending any.
                throw new InvalidOperationException("the window could not take the foreground");
            }

            await ClickFirstRow();
            await KeysJ();
            await AccountSwitches();
            await Filters();
            await Scrolling(monitor);
            _result["afterScroll"] = Snapshot();
            await Incoming();
        }
#pragma warning disable CA1031 // The harness must report any failure in the result file, whatever its type.
        catch (Exception exception)
#pragma warning restore CA1031
        {
            _result["error"] = exception.GetType().FullName + ": " + exception.Message;
        }

        _result["finishedAt"] = DateTime.Now.ToString("s", CultureInfo.InvariantCulture);
        File.WriteAllText(_outPath, JsonSerializer.Serialize(_result, JsonOptions));
        _window.Close();
    }

    private async Task Launch()
    {
        await _firstThread.Task.WaitAsync(TimeSpan.FromSeconds(120));
        await IdleAsync();
        await RenderedAsync();
        _result["launchToVisibleMs"] = Math.Round((DateTime.Now - Process.GetCurrentProcess().StartTime).TotalMilliseconds);
    }

    private async Task ClickFirstRow()
    {
        var (x, y) = RowPoint(0);
        await BenchNative.ClickAsync(x, y);
        await Task.Delay(500);
        _result["firstClickOpened"] = _vm.SelectedThread is not null;
    }

    private async Task KeysJ()
    {
        var runs = new List<Dictionary<string, object?>>();
        for (var i = 0; i < 10; i++)
        {
            runs.Add(await TimeAsync(nameof(MainWindowViewModel.SelectedThread), () => BenchNative.Key(0x4A)));
            await Task.Delay(200);
        }

        _result["j"] = runs;
        _result["jMedianMs"] = Median(runs);
    }

    private async Task AccountSwitches()
    {
        var runs = new Dictionary<string, object?>();
        foreach (var name in new[] { "Nodo", "Atelier", "Personal", "All accounts" })
        {
            var button = FindButton(_root, name, railOnly: true) ?? throw new InvalidOperationException("no rail button " + name);
            var run = await TimeClickAsync(nameof(MainWindowViewModel.Entries), button);
            run["entries"] = _vm.Entries.Count;
            runs[name] = run;
            await Task.Delay(400);
        }

        _result["accountSwitch"] = runs;
    }

    private async Task Filters()
    {
        var runs = new Dictionary<string, object?>();
        foreach (var name in new[] { "Unread", "Starred", "Has files", "All" })
        {
            var button = FindButton(_filterBar, name, railOnly: false) ?? throw new InvalidOperationException("no filter button " + name);
            var run = await TimeClickAsync(nameof(MainWindowViewModel.Entries), button);
            run["entries"] = _vm.Entries.Count;
            runs[name] = run;
            await Task.Delay(400);
        }

        _result["filter"] = runs;
    }

    private async Task Scrolling(StallMonitor monitor)
    {
        var scroller = Descendants(_list).OfType<ScrollViewer>().First();
        var scrolling = new Dictionary<string, object?>();
        await ClickRow(0);
        var (lx, ly, lw, lh) = ScreenBounds(_list);
        BenchNative.MoveTo((int)(lx + (lw / 2)), (int)(ly + (lh / 2)));
        await Task.Delay(300);

        scrolling["wheelDown"] = await Phase(monitor, scroller, async () =>
        {
            for (var i = 0; i < 100; i++)
            {
                BenchNative.WheelNotches(-1);
                await Task.Delay(25);
            }

            await Task.Delay(600);
        });
        scrolling["wheelUp"] = await Phase(monitor, scroller, async () =>
        {
            for (var i = 0; i < 100; i++)
            {
                BenchNative.WheelNotches(1);
                await Task.Delay(25);
            }

            await Task.Delay(600);
        });
        await ClickRow(0);
        scrolling["pageDown"] = await Phase(monitor, scroller, async () =>
        {
            for (var i = 0; i < 15; i++)
            {
                BenchNative.Key(0x22);
                await Task.Delay(150);
            }

            await Task.Delay(600);
        });
        scrolling["end"] = await Phase(monitor, scroller, async () =>
        {
            BenchNative.Key(0x23);
            await Task.Delay(2500);
        });
        scrolling["home"] = await Phase(monitor, scroller, async () =>
        {
            BenchNative.Key(0x24);
            await Task.Delay(2500);
        });
        scrolling["scrollbarDrag"] = await Phase(monitor, scroller, () => DragScrollbar(scroller));
        scrolling["homeAfterDrag"] = await Phase(monitor, scroller, async () =>
        {
            await ClickRow(0);
            BenchNative.Key(0x24);
            await Task.Delay(2000);
        });
        _result["scroll"] = scrolling;
    }

    private async Task<Dictionary<string, object?>> Phase(StallMonitor monitor, ScrollViewer scroller, Func<Task> body)
    {
        var before = scroller.VerticalOffset;
        var mark = monitor.Mark();
        var binds = _binds;
        await body();
        var stalls = monitor.Since(mark);
        stalls["offsetBefore"] = Math.Round(before);
        stalls["offsetAfter"] = Math.Round(scroller.VerticalOffset);
        stalls["scrollableHeight"] = Math.Round(scroller.ScrollableHeight);
        stalls["rowsBound"] = _binds - binds;
        stalls["realizedItems"] = CountItems();
        return stalls;
    }

    private async Task DragScrollbar(ScrollViewer scroller)
    {
        var bar = Descendants(scroller).OfType<ScrollBar>().FirstOrDefault(candidate => candidate.Name == "VerticalScrollBar")
            ?? throw new InvalidOperationException("no vertical scroll bar");
        var (bx, by, bw, bh) = ScreenBounds(bar);
        BenchNative.MoveTo((int)(bx + (bw / 2)), (int)(by + 40));
        await Task.Delay(700);
        var thumb = Descendants(bar).OfType<Thumb>().FirstOrDefault(candidate => candidate.Name == "VerticalThumb");
        var (tx, ty, tw, th) = thumb is null ? (bx, by, bw, 20) : ScreenBounds(thumb);
        var startX = (int)(tx + (tw / 2));
        var startY = (int)(ty + (th / 2));
        BenchNative.MoveTo(startX, startY);
        await Task.Delay(200);
        BenchNative.MouseDown();
        await Task.Delay(200);
        var endY = (int)(by + bh) - 3;
        const int steps = 40;
        for (var step = 1; step <= steps; step++)
        {
            BenchNative.MoveTo(startX, startY + ((endY - startY) * step / steps));
            await Task.Delay(25);
        }

        await Task.Delay(150);
        BenchNative.MouseUp();
        await Task.Delay(1500);
        _result["dragThumbFound"] = thumb is not null;
    }

    private async Task Incoming()
    {
        var scroller = Descendants(_list).OfType<ScrollViewer>().First();
        scroller.ChangeView(null, scroller.ScrollableHeight * 0.4, null, true);
        await Task.Delay(1200);
        await ClickRow(1);
        await Task.Delay(500);
        var selectedBefore = _vm.Navigation.SelectedThread;
        var offsetBefore = scroller.VerticalOffset;
        var top = TopRow();
        var viewModels = _vm.Entries.Where(entry => entry.Key is not null).ToDictionary(entry => entry.Key!.Value, entry => entry);
        var binds = _binds;
        var account = selectedBefore?.Account ?? FixtureMailSource.Nodo;
        var added = _source.AddIncoming(account);
        var wait = WaitPropertyAsync(nameof(MainWindowViewModel.Entries), 3000);
        var t0 = Stopwatch.GetTimestamp();
        _vm.Refresh();
        await IdleAsync();
        _root.UpdateLayout();
        await RenderedAsync();
        var ms = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
        var entriesChanged = await wait.ContinueWith(task => task.IsCompletedSuccessfully, TaskScheduler.Default);
        await Task.Delay(800);
        var topAfter = TopRow();
        var rebuiltRows = 0;
        var reused = 0;
        foreach (var entry in _vm.Entries)
        {
            if (entry.Key is { } entryKey && viewModels.TryGetValue(entryKey, out var old))
            {
                if (ReferenceEquals(old, entry))
                {
                    reused++;
                }
                else
                {
                    rebuiltRows++;
                }
            }
        }

        _result["incoming"] = new Dictionary<string, object?>
        {
            ["refreshMs"] = Math.Round(ms, 1),
            ["entriesEventRaised"] = entriesChanged,
            ["selectedBefore"] = selectedBefore?.ThreadId,
            ["selectedAfter"] = _vm.Navigation.SelectedThread?.ThreadId,
            ["selectionKept"] = selectedBefore == _vm.Navigation.SelectedThread,
            ["newThreadIndex"] = _vm.Entries.Select((entry, index) => (entry, index)).Where(pair => pair.entry.Key == added).Select(pair => pair.index).FirstOrDefault(-1),
            ["topRowBefore"] = top.Key,
            ["topRowAfter"] = topAfter.Key,
            ["topRowYBefore"] = Math.Round(top.Y),
            ["topRowYAfter"] = Math.Round(topAfter.Y),
            ["offsetBefore"] = Math.Round(offsetBefore),
            ["offsetAfter"] = Math.Round(scroller.VerticalOffset),
            ["rowEntriesReused"] = reused,
            ["rowEntriesReplaced"] = rebuiltRows,
            ["containersBound"] = _binds - binds,
            ["realizedItems"] = CountItems(),
        };
    }

    // Timing: from the real input to the view model change, to the dispatcher idle, to the next composed frame.

    private async Task<Dictionary<string, object?>> TimeAsync(string property, Action act)
    {
        var wait = WaitPropertyAsync(property, 10_000);
        var t0 = Stopwatch.GetTimestamp();
        act();
        return await Finish(wait, t0);
    }

    private async Task<Dictionary<string, object?>> TimeClickAsync(string property, FrameworkElement target)
    {
        var (x, y, w, h) = ScreenBounds(target);
        BenchNative.MoveTo((int)(x + (w / 2)), (int)(y + (h / 2)));
        await Task.Delay(120);
        BenchNative.MouseDown();
        await Task.Delay(60);
        var wait = WaitPropertyAsync(property, 10_000);
        var t0 = Stopwatch.GetTimestamp();
        BenchNative.MouseUp();
        return await Finish(wait, t0);
    }

    private async Task<Dictionary<string, object?>> Finish(Task wait, long t0)
    {
        await wait;
        var changed = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
        await IdleAsync();
        var idle = Stopwatch.GetElapsedTime(t0).TotalMilliseconds;
        _root.UpdateLayout();
        var frame = await RenderedAsync();
        var rendered = frame ? Stopwatch.GetElapsedTime(t0).TotalMilliseconds : idle;
        return new Dictionary<string, object?>
        {
            ["changedMs"] = Math.Round(changed, 1),
            ["idleMs"] = Math.Round(idle, 1),
            ["renderedMs"] = Math.Round(rendered, 1),
            ["noFrame"] = !frame,
        };
    }

    private static double Median(List<Dictionary<string, object?>> runs)
    {
        var values = runs.Select(run => (double)run["renderedMs"]!).Order().ToList();
        return values.Count == 0 ? 0 : values[values.Count / 2];
    }

    private Task WaitPropertyAsync(string name, int timeoutMs)
    {
        var tcs = new TaskCompletionSource();
        PropertyChangedEventHandler? handler = null;
        handler = (_, e) =>
        {
            if (e.PropertyName == name)
            {
                _vm.PropertyChanged -= handler;
                tcs.TrySetResult();
            }
        };
        _vm.PropertyChanged += handler;
        return tcs.Task.WaitAsync(TimeSpan.FromMilliseconds(timeoutMs));
    }

    private Task IdleAsync()
    {
        var tcs = new TaskCompletionSource();
        return _window.DispatcherQueue.TryEnqueue(DispatcherQueuePriority.Low, () => tcs.TrySetResult())
            ? tcs.Task.WaitAsync(TimeSpan.FromSeconds(30))
            : Task.CompletedTask;
    }

    /// <summary>Waits for the next composed frame; false when none came within a second (nothing left to draw).</summary>
    private static async Task<bool> RenderedAsync()
    {
        var tcs = new TaskCompletionSource();
        void Handler(object? sender, object e)
        {
            CompositionTarget.Rendered -= Handler;
            tcs.TrySetResult();
        }

        CompositionTarget.Rendered += Handler;
        if (await Task.WhenAny(tcs.Task, Task.Delay(1000)) == tcs.Task)
        {
            return true;
        }

        CompositionTarget.Rendered -= Handler;
        return false;
    }

    // Snapshots and the visual tree.

    private Dictionary<string, object?> Snapshot()
    {
        GC.Collect();
        GC.WaitForPendingFinalizers();
        GC.Collect();
        using var process = Process.GetCurrentProcess();
        var scroller = Descendants(_list).OfType<ScrollViewer>().FirstOrDefault();
        return new Dictionary<string, object?>
        {
            ["privateMb"] = Math.Round(process.PrivateMemorySize64 / 1048576.0, 1),
            ["workingSetMb"] = Math.Round(process.WorkingSet64 / 1048576.0, 1),
            ["managedMb"] = Math.Round(GC.GetTotalMemory(true) / 1048576.0, 1),
            ["realizedItems"] = CountItems(),
            ["realizedRows"] = Descendants(_list).OfType<ThreadRowControl>().Count(),
            ["entries"] = _vm.Entries.Count,
            ["scrollableHeight"] = Math.Round(scroller?.ScrollableHeight ?? 0),
        };
    }

    private int CountItems() => Descendants(_list).OfType<ListViewItem>().Count();

    private static IEnumerable<DependencyObject> Descendants(DependencyObject parent)
    {
        var count = VisualTreeHelper.GetChildrenCount(parent);
        for (var i = 0; i < count; i++)
        {
            var child = VisualTreeHelper.GetChild(parent, i);
            yield return child;
            foreach (var nested in Descendants(child))
            {
                yield return nested;
            }
        }
    }

    private (double X, double Y, double W, double H) ScreenBounds(FrameworkElement element)
    {
        var point = element.TransformToVisual(_root).TransformPoint(new Point(0, 0));
        var scale = _root.XamlRoot.RasterizationScale;
        var (ox, oy) = BenchNative.ClientOrigin(_hwnd);
        return (ox + (point.X * scale), oy + (point.Y * scale), element.ActualWidth * scale, element.ActualHeight * scale);
    }

    private Button? FindButton(FrameworkElement scope, string name, bool railOnly)
    {
        var pattern = new Regex("^" + Regex.Escape(name) + "(, .*)?$", RegexOptions.None, TimeSpan.FromSeconds(1));
        var railWidth = 76 * _root.XamlRoot.RasterizationScale;
        var (rootX, _, _, _) = ScreenBounds(_root);
        return Descendants(scope).OfType<Button>().FirstOrDefault(button =>
            pattern.IsMatch(AutomationProperties.GetName(button) ?? string.Empty)
            && (!railOnly || ScreenBounds(button).X - rootX < railWidth));
    }

    /// <summary>Realized thread rows fully inside the list, top to bottom, as (screen centre, key).</summary>
    private List<(int X, int Y, ThreadKey? Key, double ListY)> VisibleRows()
    {
        var (lx, ly, lw, lh) = ScreenBounds(_list);
        var scale = _root.XamlRoot.RasterizationScale;
        var rows = new List<(int X, int Y, ThreadKey? Key, double ListY)>();
        foreach (var item in Descendants(_list).OfType<ListViewItem>())
        {
            if (item.Content is not ThreadListEntry entry || item.ActualHeight == 0)
            {
                continue;
            }

            var (x, y, w, h) = ScreenBounds(item);
            if (y >= ly && y + h <= ly + lh)
            {
                rows.Add(((int)(x + (w / 2)), (int)(y + (h / 2)), entry.Thread?.Key, (y - ly) / scale));
            }
        }

        _ = lx + lw;
        rows.Sort((a, b) => a.Y.CompareTo(b.Y));
        return rows;
    }

    private (string Key, double Y) TopRow()
    {
        var first = VisibleRows().FirstOrDefault();
        return (first.Key?.ThreadId ?? "header", first.ListY);
    }

    private (int X, int Y) RowPoint(int index)
    {
        var rows = VisibleRows().Where(row => row.Key is not null).ToList();
        var row = rows[Math.Min(index, rows.Count - 1)];
        return (row.X, row.Y);
    }

    private async Task ClickRow(int index)
    {
        var (x, y) = RowPoint(index);
        await BenchNative.ClickAsync(x, y);
        await Task.Delay(400);
    }
}
#endif
