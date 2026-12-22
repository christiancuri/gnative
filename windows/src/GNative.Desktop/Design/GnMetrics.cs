namespace GNative.Desktop.Design;

/// <summary>Corner radii, spacing and fixed sizes (ported from GNMetrics.swift and MainWindowView.swift). Device-independent pixels.</summary>
public static class GnRadius
{
    public const double Chip = 4;
    public const double MenuItem = 6;
    public const double Control = 7;
    public const double Field = 8;
    public const double Row = 9;
    public const double Card = 12;
    public const double Sheet = 14;
    public const double Toast = 22;
}

public static class GnSpacing
{
    public const double Xxs = 2;
    public const double Xs = 4;
    public const double S = 8;
    public const double M = 12;
    public const double L = 16;
    public const double Xl = 24;
    public const double Xxl = 32;
}

public static class GnSize
{
    public const double Spool = 40;
    public const double SpoolActiveRing = 50;
    public const double Rail = 76;
    public const double IconButton = 28;
    public const double SendButton = 32;
    public const double Popup = 28;
    public const double Chip = 22;
    public const double MenuItem = 28;
    public const double SettingsRow = 44;
    public const double SwitchWidth = 36;
    public const double SwitchHeight = 22;
    public const double ToastWidth = 320;
    public const double ToastHeight = 44;

    // Main window layout (MainWindowView.swift and the column views).
    public const double Sidebar = 216;
    public const double ColumnHeader = 52;
    public const double ListIdealWidth = 440;
    public const double ListMinWidth = 340;
    public const double ListMaxWidth = 640;
    public const double ReaderMinWidth = 420;
    public const double ThreadRowHeight = 60;
    public const double GroupTitleHeight = 28;
    public const double SenderAvatar = 34;
    public const double WindowMinWidth = 1100;
    public const double WindowMinHeight = 640;
}

/// <summary>Type scale (HANDOFF section 5), in Segoe UI Variable and Cascadia Mono. Sizes in device-independent pixels.</summary>
public static class GnFont
{
    public const string Family = "Segoe UI Variable, Segoe UI";
    public const string MonoFamily = "Cascadia Mono, Consolas";

    public const double Subject = 22;
    public const double Title = 15;
    public const double Sender = 13.5;
    public const double Body = 14;
    public const double Control = 13;
    public const double Hint = 12;
    public const double Mono = 11;
    public const double Counter = 10;
}
