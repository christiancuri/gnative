using System.Globalization;

namespace GNative.Desktop.Updates;

/// <summary>
/// The update service's diagnostic lines go to <c>updates.log</c> in the logs folder. The lines carry versions and HTTP
/// status codes only, never paths or addresses. The file is cut back when it grows past a quarter of a megabyte.
/// </summary>
public static class UpdateLog
{
    private const long MaxBytes = 256 * 1024;
    private static readonly Lock Gate = new();

    public static Action<string> For(string logsDirectory)
    {
        ArgumentException.ThrowIfNullOrEmpty(logsDirectory);
        return line => Append(logsDirectory, line, DateTimeOffset.UtcNow);
    }

    internal static void Append(string logsDirectory, string line, DateTimeOffset now)
    {
        try
        {
            lock (Gate)
            {
                Directory.CreateDirectory(logsDirectory);
                var path = Path.Combine(logsDirectory, "updates.log");
                if (File.Exists(path) && new FileInfo(path).Length > MaxBytes)
                {
                    File.Delete(path);
                }

                File.AppendAllText(path, string.Create(CultureInfo.InvariantCulture, $"{now.UtcDateTime:O} {line}\n"));
            }
        }
        catch (IOException)
        {
            // A log must never break the app.
        }
        catch (UnauthorizedAccessException)
        {
        }
    }
}
