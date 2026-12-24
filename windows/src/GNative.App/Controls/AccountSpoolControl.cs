using GNative.Desktop.Design;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace GNative.App.Controls;

public enum SpoolKind
{
    Account,
    All,
    View,
    Add,
}

/// <summary>
/// The account "spool" of the rail (HANDOFF section 3): a 40 px disc with concentric rings and the account initial, laid out in a
/// 76 wide, 50 high cell. A saved view draws its initial in a raised disc inside a ring of one arc per member. The active one gets a 2 px ring and a 4x30 mark on the rail's edge; the unread count is a pill at the corner.
/// </summary>
public sealed partial class AccountSpoolControl : ThemedControl
{
    public static readonly DependencyProperty KindProperty =
        DependencyProperty.Register(nameof(Kind), typeof(SpoolKind), typeof(AccountSpoolControl), new PropertyMetadata(SpoolKind.Account, Redraw));

    public static readonly DependencyProperty TintKeyProperty =
        DependencyProperty.Register(nameof(TintKey), typeof(string), typeof(AccountSpoolControl), new PropertyMetadata(null, Redraw));

    public static readonly DependencyProperty TintKeysProperty =
        DependencyProperty.Register(nameof(TintKeys), typeof(IReadOnlyList<string>), typeof(AccountSpoolControl), new PropertyMetadata(null, Redraw));

    public static readonly DependencyProperty InitialProperty =
        DependencyProperty.Register(nameof(Initial), typeof(string), typeof(AccountSpoolControl), new PropertyMetadata(string.Empty, Redraw));

    public static readonly DependencyProperty IsActiveProperty =
        DependencyProperty.Register(nameof(IsActive), typeof(bool), typeof(AccountSpoolControl), new PropertyMetadata(false, Redraw));

    public static readonly DependencyProperty UnreadTextProperty =
        DependencyProperty.Register(nameof(UnreadText), typeof(string), typeof(AccountSpoolControl), new PropertyMetadata(null, Redraw));

    public AccountSpoolControl()
    {
        Width = GnSize.Rail;
        Height = GnSize.SpoolActiveRing;
    }

    public SpoolKind Kind
    {
        get => (SpoolKind)GetValue(KindProperty);
        set => SetValue(KindProperty, value);
    }

    public string? TintKey
    {
        get => (string?)GetValue(TintKeyProperty);
        set => SetValue(TintKeyProperty, value);
    }

    public IReadOnlyList<string>? TintKeys
    {
        get => (IReadOnlyList<string>?)GetValue(TintKeysProperty);
        set => SetValue(TintKeysProperty, value);
    }

    public string Initial
    {
        get => (string)GetValue(InitialProperty);
        set => SetValue(InitialProperty, value);
    }

    public bool IsActive
    {
        get => (bool)GetValue(IsActiveProperty);
        set => SetValue(IsActiveProperty, value);
    }

    public string? UnreadText
    {
        get => (string?)GetValue(UnreadTextProperty);
        set => SetValue(UnreadTextProperty, value);
    }

    protected override void Render()
    {
        var root = new Grid { Width = GnSize.Rail, Height = GnSize.SpoolActiveRing };
        if (IsActive)
        {
            root.Children.Add(new Border
            {
                Width = 4,
                Height = 30,
                CornerRadius = new CornerRadius(2),
                HorizontalAlignment = HorizontalAlignment.Left,
                VerticalAlignment = VerticalAlignment.Center,
                Margin = new Thickness(-2, 0, 0, 0),
                Background = Token(GnToken.Text),
            });
        }

        var spool = new Grid { Width = GnSize.SpoolActiveRing, Height = GnSize.SpoolActiveRing, HorizontalAlignment = HorizontalAlignment.Center };
        if (IsActive)
        {
            spool.Children.Add(Ring(GnSize.SpoolActiveRing - 1, 2, Token(GnToken.Text)));
        }

        switch (Kind)
        {
            case SpoolKind.Account when TintKey is { } key:
                DrawDisc(spool, [key]);
                spool.Children.Add(new TextBlock
                {
                    Text = Initial.Length > 0 ? Initial[..1].ToUpperInvariant() : string.Empty,
                    FontSize = 17,
                    FontWeight = FontWeights.Bold,
                    Foreground = Token(GnToken.OnAcc),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                });
                break;
            case SpoolKind.All when TintKeys is { Count: > 0 } keys:
                DrawDisc(spool, keys);
                break;
            case SpoolKind.View when TintKeys is { Count: > 0 } keys:
                DrawViewDisc(spool, keys);
                break;
            case SpoolKind.Add:
                spool.Children.Add(new Ellipse
                {
                    Width = GnSize.Spool,
                    Height = GnSize.Spool,
                    Stroke = Token(GnToken.Text3),
                    StrokeThickness = 1.2,
                    StrokeDashArray = [3, 3],
                });
                spool.Children.Add(new FontIcon { Glyph = "\uE710", FontSize = 16, FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"), Foreground = Token(GnToken.Text2) });
                break;
            default:
                break;
        }

        if (UnreadText is { } text)
        {
            spool.Children.Add(new Border
            {
                MinWidth = 18,
                Height = 18,
                CornerRadius = new CornerRadius(9),
                Padding = new Thickness(5, 0, 5, 0),
                Background = Token(GnToken.BgRail),
                BorderBrush = Token(GnToken.BgRail),
                BorderThickness = new Thickness(1.5),
                HorizontalAlignment = HorizontalAlignment.Right,
                VerticalAlignment = VerticalAlignment.Bottom,
                Margin = new Thickness(0, 0, -6, -2),
                Child = new TextBlock
                {
                    Text = text,
                    FontSize = GnFont.Counter,
                    FontWeight = FontWeights.SemiBold,
                    FontFamily = new FontFamily(GnFont.MonoFamily),
                    Foreground = Token(GnToken.Text),
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                },
            });
        }

        root.Children.Add(spool);
        Content = root;
    }

    /// <summary>One colour: a disc with an inner ring. Several: interlaced rings, one colour each.</summary>
    private void DrawDisc(Grid host, IReadOnlyList<string> keys)
    {
        if (keys.Count == 1)
        {
            host.Children.Add(new Ellipse { Width = GnSize.Spool, Height = GnSize.Spool, Fill = Tint(keys[0]) });
            host.Children.Add(Ring(30, 1.5, Token(GnToken.OnAcc), 0.28));
            host.Children.Add(Ring(21, 1.5, Token(GnToken.OnAcc), 0.18));
            return;
        }

        var diameter = GnSize.Spool - 2.25;
        for (var index = 0; index < Math.Min(keys.Count, 3); index++)
        {
            host.Children.Add(Ring(diameter - (index * 9), 4.5, Tint(keys[index])));
        }
    }

    /// <summary>A saved view: a raised disc with the first letter of its name, inside a ring cut into one arc per member.</summary>
    private void DrawViewDisc(Grid host, IReadOnlyList<string> keys)
    {
        host.Children.Add(new Ellipse { Width = GnSize.Spool, Height = GnSize.Spool, Fill = Token(GnToken.BgRaised) });
        const double thickness = 3.5;
        const double gap = 16;
        var radius = (GnSize.Spool - thickness) / 2;
        var centre = GnSize.Spool / 2;
        var share = 360d / keys.Count;
        var canvas = new Canvas { Width = GnSize.Spool, Height = GnSize.Spool };
        for (var index = 0; index < keys.Count; index++)
        {
            var start = -90 + (index * share) + (gap / 2);
            var end = -90 + ((index + 1) * share) - (gap / 2);
            var figure = new PathFigure { StartPoint = PointAt(centre, radius, start), IsClosed = false };
            figure.Segments.Add(new ArcSegment
            {
                Point = PointAt(centre, radius, end),
                Size = new Windows.Foundation.Size(radius, radius),
                SweepDirection = SweepDirection.Clockwise,
                IsLargeArc = end - start > 180,
            });
            var geometry = new PathGeometry();
            geometry.Figures.Add(figure);
            canvas.Children.Add(new Microsoft.UI.Xaml.Shapes.Path
            {
                Data = geometry,
                Stroke = Tint(keys[index]),
                StrokeThickness = thickness,
                StrokeStartLineCap = PenLineCap.Round,
                StrokeEndLineCap = PenLineCap.Round,
            });
        }

        host.Children.Add(canvas);
        host.Children.Add(new TextBlock
        {
            Text = Initial.Length > 0 ? Initial[..1].ToUpperInvariant() : string.Empty,
            FontSize = 17,
            FontWeight = FontWeights.Bold,
            Foreground = Token(GnToken.Text),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
        });
    }

    private static Windows.Foundation.Point PointAt(double centre, double radius, double degrees)
    {
        var radians = degrees * Math.PI / 180;
        return new Windows.Foundation.Point(centre + (radius * Math.Cos(radians)), centre + (radius * Math.Sin(radians)));
    }

    private static Ellipse Ring(double diameter, double thickness, Brush stroke, double opacity = 1) => new()
    {
        Width = diameter,
        Height = diameter,
        Stroke = stroke,
        StrokeThickness = thickness,
        Opacity = opacity,
    };
}
