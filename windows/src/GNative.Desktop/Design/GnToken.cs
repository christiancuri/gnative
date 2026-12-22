namespace GNative.Desktop.Design;

/// <summary>The colour tokens of HANDOFF section 5 (ported from GNToken.swift), in both themes.</summary>
public enum GnToken
{
    BgRail,
    BgSide,
    BgSurface,
    BgRaised,
    BgInset,
    BgHover,
    Border,
    Text,
    Text2,
    Text3,
    AccP,
    AccN,
    AccA,
    OnAcc,
    Btn,
    OnBtn,
    Danger,
    Ok,
}

public static class GnTokens
{
    public static IReadOnlyList<GnToken> All { get; } = Enum.GetValues<GnToken>();

    /// <summary>Name as written in the design file (<c>bg-rail</c>, <c>text-2</c>).</summary>
    public static string DesignName(this GnToken token) => token switch
    {
        GnToken.BgRail => "bg-rail",
        GnToken.BgSide => "bg-side",
        GnToken.BgSurface => "bg-surface",
        GnToken.BgRaised => "bg-raised",
        GnToken.BgInset => "bg-inset",
        GnToken.BgHover => "bg-hover",
        GnToken.Border => "border",
        GnToken.Text => "text",
        GnToken.Text2 => "text-2",
        GnToken.Text3 => "text-3",
        GnToken.AccP => "acc-p",
        GnToken.AccN => "acc-n",
        GnToken.AccA => "acc-a",
        GnToken.OnAcc => "on-acc",
        GnToken.Btn => "btn",
        GnToken.OnBtn => "on-btn",
        GnToken.Danger => "danger",
        GnToken.Ok => "ok",
        _ => throw new ArgumentOutOfRangeException(nameof(token)),
    };

    /// <summary>The resource key the app registers the token under (<c>GN.BgRail</c>).</summary>
    public static string ResourceKey(this GnToken token) => "GN." + token;

    public static string DarkHex(this GnToken token) => token switch
    {
        GnToken.BgRail => "#131519",
        GnToken.BgSide => "#181B20",
        GnToken.BgSurface => "#1D2025",
        GnToken.BgRaised => "#262A31",
        GnToken.BgInset => "#16181C",
        GnToken.BgHover => "#2A2F37",
        GnToken.Border => "#2F343C",
        GnToken.Text => "#EEF0F3",
        GnToken.Text2 => "#AAB0BA",
        GnToken.Text3 => "#737A86",
        GnToken.AccP => "#FF6A4D",
        GnToken.AccN => "#5AA2FF",
        GnToken.AccA => "#E8CF3A",
        GnToken.OnAcc => "#14161A",
        GnToken.Btn => "#EEF0F3",
        GnToken.OnBtn => "#14161A",
        GnToken.Danger => "#FF6B6B",
        GnToken.Ok => "#3DD68C",
        _ => throw new ArgumentOutOfRangeException(nameof(token)),
    };

    public static string LightHex(this GnToken token) => token switch
    {
        GnToken.BgRail => "#DCE0E6",
        GnToken.BgSide => "#E9ECF0",
        GnToken.BgSurface => "#F6F7F9",
        GnToken.BgRaised => "#FFFFFF",
        GnToken.BgInset => "#E6E9EE",
        GnToken.BgHover => "#E3E7EC",
        GnToken.Border => "#D3D8DF",
        GnToken.Text => "#171A1F",
        GnToken.Text2 => "#4D5561",
        GnToken.Text3 => "#7C8491",
        GnToken.AccP => "#E4472A",
        GnToken.AccN => "#2671E0",
        GnToken.AccA => "#B08F00",
        GnToken.OnAcc => "#FFFFFF",
        GnToken.Btn => "#171A1F",
        GnToken.OnBtn => "#FFFFFF",
        GnToken.Danger => "#D12F2F",
        GnToken.Ok => "#178F55",
        _ => throw new ArgumentOutOfRangeException(nameof(token)),
    };

    public static string Hex(this GnToken token, GnTheme theme) =>
        theme == GnTheme.Dark ? token.DarkHex() : token.LightHex();

    public static GnRgb Rgb(this GnToken token, GnTheme theme) => GnRgb.Parse(token.Hex(theme));
}
