using GNative.Desktop.Design;
using GNative.Desktop.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace GNative.App.Theming;

/// <summary>Functions for <c>x:Bind</c>: glyphs and fixed-colour brushes (label colours are the user's, not themed).</summary>
public static class Fx
{
    /// <summary>Segoe Fluent Icons code points of the system mailboxes.</summary>
    public static string Glyph(SidebarGlyph glyph) => glyph switch
    {
        SidebarGlyph.Inbox => "\uE715",
        SidebarGlyph.Starred => "\uE734",
        SidebarGlyph.Snoozed => "\uE121",
        SidebarGlyph.Sent => "\uE724",
        SidebarGlyph.Drafts => "\uE70F",
        SidebarGlyph.AllMail => "\uE8F1",
        SidebarGlyph.Spam => "\uE730",
        SidebarGlyph.Trash => "\uE74D",
        _ => string.Empty,
    };

    public static Brush? LabelBrush(string? hex) =>
        GnRgb.TryParse(hex, out var rgb) ? new SolidColorBrush(ThemeResources.ToColor(rgb)) : null;

    public static Thickness Indent(double left) => new(left, 0, 10, 0);

    /// <summary>Resource key of a sidebar row's text: text for the selected row, text-2 for the others.</summary>
    public static string TextKey(bool selected) => selected ? "GN.Text" : "GN.Text2";

    /// <summary>Resource key of a filter tab's text.</summary>
    public static string TabKey(bool selected) => TextKey(selected);

    public static Thickness TitleMargin(bool spaceBefore) => new(10, spaceBefore ? 14 : 0, 10, 4);

    public static Visibility Show(bool value) => value ? Visibility.Visible : Visibility.Collapsed;

    public static string Chevron(bool? expanded) => expanded == true ? "\uE70D" : "\uE76C";
}
