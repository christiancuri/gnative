using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Shapes;

namespace GNative.App.Theming;

/// <summary>
/// Account colours differ per theme and per account, so a template cannot name them with <c>{ThemeResource}</c>. These attached
/// properties take the resource key (<c>GN.Tint.Tomato</c>) and set the brush from the element's current theme, again when it changes.
/// </summary>
public static class GnTint
{
    private enum Role
    {
        Fill,
        Foreground,
        Background,
        Stroke,
    }

    private sealed class State
    {
        public Dictionary<Role, string?> Keys { get; } = [];

        public bool Hooked { get; set; }
    }

    public static readonly DependencyProperty FillProperty =
        DependencyProperty.RegisterAttached("Fill", typeof(string), typeof(GnTint), new PropertyMetadata(null, (d, e) => Changed(d, Role.Fill, e)));

    public static readonly DependencyProperty ForegroundProperty =
        DependencyProperty.RegisterAttached("Foreground", typeof(string), typeof(GnTint), new PropertyMetadata(null, (d, e) => Changed(d, Role.Foreground, e)));

    public static readonly DependencyProperty BackgroundProperty =
        DependencyProperty.RegisterAttached("Background", typeof(string), typeof(GnTint), new PropertyMetadata(null, (d, e) => Changed(d, Role.Background, e)));

    public static readonly DependencyProperty StrokeProperty =
        DependencyProperty.RegisterAttached("Stroke", typeof(string), typeof(GnTint), new PropertyMetadata(null, (d, e) => Changed(d, Role.Stroke, e)));

    private static readonly DependencyProperty StateProperty =
        DependencyProperty.RegisterAttached("State", typeof(State), typeof(GnTint), new PropertyMetadata(null));

    public static string? GetFill(DependencyObject element) => (string?)element.GetValue(FillProperty);

    public static void SetFill(DependencyObject element, string? value) => element.SetValue(FillProperty, value);

    public static string? GetForeground(DependencyObject element) => (string?)element.GetValue(ForegroundProperty);

    public static void SetForeground(DependencyObject element, string? value) => element.SetValue(ForegroundProperty, value);

    public static string? GetBackground(DependencyObject element) => (string?)element.GetValue(BackgroundProperty);

    public static void SetBackground(DependencyObject element, string? value) => element.SetValue(BackgroundProperty, value);

    public static string? GetStroke(DependencyObject element) => (string?)element.GetValue(StrokeProperty);

    public static void SetStroke(DependencyObject element, string? value) => element.SetValue(StrokeProperty, value);

    private static void Changed(DependencyObject target, Role role, DependencyPropertyChangedEventArgs args)
    {
        if (target is not FrameworkElement element)
        {
            return;
        }

        var state = (State?)element.GetValue(StateProperty);
        if (state is null)
        {
            state = new State();
            element.SetValue(StateProperty, state);
        }

        state.Keys[role] = args.NewValue as string;
        Apply(element, role, state.Keys[role]);
        if (!state.Hooked)
        {
            state.Hooked = true;
            void Refresh(FrameworkElement sender, object? args)
            {
                foreach (var (r, key) in state.Keys)
                {
                    Apply(sender, r, key);
                }
            }

            element.Loaded += (s, a) => Refresh((FrameworkElement)s, a);
            element.ActualThemeChanged += (s, a) => Refresh(s, a);
        }
    }

    private static void Apply(FrameworkElement element, Role role, string? key)
    {
        var brush = key is null ? null : ThemeResources.Brush(key, element.ActualTheme);
        switch (role)
        {
            case Role.Fill when element is Shape shape:
                shape.Fill = brush;
                break;
            case Role.Stroke when element is Shape shape:
                shape.Stroke = brush;
                break;
            case Role.Foreground when element is TextBlock text:
                text.Foreground = brush;
                break;
            case Role.Foreground when element is Control control:
                control.Foreground = brush;
                break;
            case Role.Background when element is Border border:
                border.Background = brush;
                break;
            case Role.Background when element is Panel panel:
                panel.Background = brush;
                break;
            default:
                break;
        }
    }
}
