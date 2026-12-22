#if GN_BENCH
using System.Runtime.InteropServices;

namespace GNative.App.Bench;

/// <summary>Real desktop input for the list measurement (WIN-03): the same mouse and key events a user produces.</summary>
internal static partial class BenchNative
{
    private const uint InputMouse = 0;
    private const uint InputKeyboard = 1;
    private const uint MouseMove = 0x1;
    private const uint LeftDown = 0x2;
    private const uint LeftUp = 0x4;
    private const uint Wheel = 0x800;
    private const uint Absolute = 0x8000;
    private const uint KeyUp = 0x2;

    public static void MoveCursor(int x, int y) => _ = SetCursorPos(x, y);

    public static nint ForegroundWindow() => GetForegroundWindow();

    /// <summary>A synthetic Alt tap lets a background process take the foreground.</summary>
    public static bool Foreground(nint window)
    {
        Send(KeyEvent(0x12, 0));
        Send(KeyEvent(0x12, KeyUp));
        return Native.SetForegroundWindow(window);
    }

    public static (int X, int Y) ClientOrigin(nint window)
    {
        var point = default(Point);
        _ = ClientToScreen(window, ref point);
        return (point.X, point.Y);
    }

    public static void WheelNotches(int notches) =>
        Send(MouseEvent(Wheel, 0, 0, unchecked((uint)(notches * 120))));

    public static void MouseDown() => Send(MouseEvent(LeftDown, 0, 0, 0));

    public static void MouseUp() => Send(MouseEvent(LeftUp, 0, 0, 0));

    /// <summary>A real injected move to absolute screen coordinates.</summary>
    public static void MoveTo(int x, int y)
    {
        var width = Math.Max(2, GetSystemMetrics(0));
        var height = Math.Max(2, GetSystemMetrics(1));
        Send(MouseEvent(MouseMove | Absolute, x * 65535 / (width - 1), y * 65535 / (height - 1), 0));
    }

    public static async Task ClickAsync(int x, int y)
    {
        MoveTo(x, y);
        await Task.Delay(60);
        MouseDown();
        await Task.Delay(40);
        MouseUp();
    }

    public static void Key(ushort virtualKey)
    {
        Send(KeyEvent(virtualKey, 0));
        Send(KeyEvent(virtualKey, KeyUp));
    }

    private static Input MouseEvent(uint flags, int dx, int dy, uint data) =>
        new() { Type = InputMouse, U = new InputUnion { Mouse = new MouseInput { Flags = flags, Dx = dx, Dy = dy, MouseData = data } } };

    private static Input KeyEvent(ushort virtualKey, uint flags) =>
        new() { Type = InputKeyboard, U = new InputUnion { Key = new KeyInput { Vk = virtualKey, Flags = flags } } };

    private static unsafe void Send(Input input) => _ = SendInput(1, &input, sizeof(Input));

    [LibraryImport("user32.dll", EntryPoint = "SetCursorPos")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool SetCursorPos(int x, int y);

    [LibraryImport("user32.dll", EntryPoint = "GetForegroundWindow")]
    private static partial nint GetForegroundWindow();

    [LibraryImport("user32.dll", EntryPoint = "GetSystemMetrics")]
    private static partial int GetSystemMetrics(int index);

    [LibraryImport("user32.dll", EntryPoint = "SendInput")]
    private static unsafe partial uint SendInput(uint count, Input* inputs, int size);

    [LibraryImport("user32.dll", EntryPoint = "ClientToScreen")]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static partial bool ClientToScreen(nint window, ref Point point);

    [StructLayout(LayoutKind.Sequential)]
    private struct Point
    {
        public int X;
        public int Y;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct MouseInput
    {
        public int Dx;
        public int Dy;
        public uint MouseData;
        public uint Flags;
        public uint Time;
        public nuint Extra;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct KeyInput
    {
        public ushort Vk;
        public ushort Scan;
        public uint Flags;
        public uint Time;
        public nuint Extra;
    }

    [StructLayout(LayoutKind.Explicit)]
    private struct InputUnion
    {
        [FieldOffset(0)]
        public MouseInput Mouse;

        [FieldOffset(0)]
        public KeyInput Key;
    }

    [StructLayout(LayoutKind.Sequential)]
    private struct Input
    {
        public uint Type;
        public InputUnion U;
    }
}
#endif
