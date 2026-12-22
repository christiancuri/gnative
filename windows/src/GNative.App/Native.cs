using System.Runtime.InteropServices;

namespace GNative.App;

/// <summary>The two Win32 calls that bring a window forward when another launch asks for it.</summary>
internal static partial class Native
{
    [LibraryImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool AllowSetForegroundWindow(uint processId);

    [LibraryImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static partial bool SetForegroundWindow(nint window);
}
