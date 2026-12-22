#if GN_BENCH
using System.Diagnostics;
using Microsoft.UI.Dispatching;

namespace GNative.App.Bench;

/// <summary>
/// Measures how long the UI thread keeps the dispatcher waiting: a background thread queues a no-op every ~8 ms and records how
/// late it ran. A blocked layout, bind or rebuild shows up as one long wait (not as frame rate, which is meaningless without a GPU).
/// </summary>
internal sealed class StallMonitor : IDisposable
{
    private readonly DispatcherQueue _queue;
    private readonly List<double> _waits = [];
    private readonly Thread _thread;
    private volatile bool _stop;

    public StallMonitor(DispatcherQueue queue)
    {
        _queue = queue;
        _thread = new Thread(Loop) { IsBackground = true, Name = "stall-monitor" };
        _thread.Start();
    }

    /// <summary>Position to pass to <see cref="Since"/> later.</summary>
    public int Mark()
    {
        lock (_waits)
        {
            return _waits.Count;
        }
    }

    public Dictionary<string, object?> Since(int mark)
    {
        double[] waits;
        lock (_waits)
        {
            waits = [.. _waits.Skip(mark)];
        }

        return new Dictionary<string, object?>
        {
            ["samples"] = waits.Length,
            ["maxMs"] = Math.Round(waits.Length == 0 ? 0 : waits.Max(), 1),
            ["over50"] = waits.Count(wait => wait > 50),
            ["over100"] = waits.Count(wait => wait > 100),
            ["over16"] = waits.Count(wait => wait > 16),
        };
    }

    public void Dispose()
    {
        _stop = true;
        _thread.Join();
    }

    private void Loop()
    {
        using var done = new ManualResetEventSlim();
        while (!_stop)
        {
            done.Reset();
            var queued = Stopwatch.GetTimestamp();
            double wait = 0;
            if (_queue.TryEnqueue(() =>
            {
                wait = Stopwatch.GetElapsedTime(queued).TotalMilliseconds;
                done.Set();
            }))
            {
                if (done.Wait(30_000))
                {
                    lock (_waits)
                    {
                        _waits.Add(wait);
                    }
                }
            }

            Thread.Sleep(8);
        }
    }
}
#endif
