using GNative.App.Theming;
using GNative.Desktop.Design;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace GNative.App.Controls;

/// <summary>A control drawn in code that redraws when its theme changes (colours come from the registered theme resources).</summary>
public abstract partial class ThemedControl : UserControl
{
    protected ThemedControl()
    {
        Loaded += (_, _) => Render();
        ActualThemeChanged += (_, _) => Render();
    }

    protected SolidColorBrush Token(GnToken token) => ThemeResources.Brush(token, ActualTheme);

    protected SolidColorBrush Tint(string key) => ThemeResources.Brush(key, ActualTheme);

    protected static void Redraw(DependencyObject d, DependencyPropertyChangedEventArgs e) => ((ThemedControl)d).Render();

    protected abstract void Render();
}
