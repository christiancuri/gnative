using GNative.Desktop.Design;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace GNative.App.Controls;

public enum AvatarState
{
    Unread,
    Read,
    Draft,
    Automatic,
}

/// <summary>
/// Sender avatar with the account ring (HANDOFF section 3): unread is a 34 px disc in the account colour around a 25 px face,
/// read a 1.5 px ring, draft a dashed ring, an automatic sender wears a neutral icon. The face is the sender's initials until photos arrive.
/// </summary>
public sealed partial class SenderAvatarControl : ThemedControl
{
    public static readonly DependencyProperty StateProperty =
        DependencyProperty.Register(nameof(State), typeof(AvatarState), typeof(SenderAvatarControl), new PropertyMetadata(AvatarState.Read, Redraw));

    public static readonly DependencyProperty TintKeyProperty =
        DependencyProperty.Register(nameof(TintKey), typeof(string), typeof(SenderAvatarControl), new PropertyMetadata(null, Redraw));

    public static readonly DependencyProperty InitialsProperty =
        DependencyProperty.Register(nameof(Initials), typeof(string), typeof(SenderAvatarControl), new PropertyMetadata(string.Empty, Redraw));

    public static readonly DependencyProperty GapTokenProperty =
        DependencyProperty.Register(nameof(GapToken), typeof(GnToken), typeof(SenderAvatarControl), new PropertyMetadata(GnToken.BgSurface, Redraw));

    public SenderAvatarControl()
    {
        Width = GnSize.SenderAvatar;
        Height = GnSize.SenderAvatar;
    }

    public AvatarState State
    {
        get => (AvatarState)GetValue(StateProperty);
        set => SetValue(StateProperty, value);
    }

    public string? TintKey
    {
        get => (string?)GetValue(TintKeyProperty);
        set => SetValue(TintKeyProperty, value);
    }

    public string Initials
    {
        get => (string)GetValue(InitialsProperty);
        set => SetValue(InitialsProperty, value);
    }

    /// <summary>The token behind the avatar (the card colour), seen through the gap of an unread avatar.</summary>
    public GnToken GapToken
    {
        get => (GnToken)GetValue(GapTokenProperty);
        set => SetValue(GapTokenProperty, value);
    }

    // The visual tree is built once; a change only updates properties, so nothing under the pointer is ever replaced.
    private Ellipse? _disc;
    private Ellipse? _gap;
    private Ellipse? _ring;
    private Ellipse? _faceDisc;
    private FontIcon? _faceIcon;
    private TextBlock? _faceText;
    private Grid? _face;

    protected override void Render()
    {
        if (_face is null)
        {
            Build();
        }

        var tint = TintKey is { } key ? Tint(key) : null;
        var state = State;
        var unread = state == AvatarState.Unread;
        var diameter = unread ? 25 : 26;
        _disc!.Visibility = unread && tint is not null ? Visibility.Visible : Visibility.Collapsed;
        _gap!.Visibility = _disc.Visibility;
        _ring!.Visibility = !unread && tint is not null ? Visibility.Visible : Visibility.Collapsed;
        _face!.Visibility = tint is not null ? Visibility.Visible : Visibility.Collapsed;
        if (tint is null)
        {
            return;
        }

        _disc.Fill = tint;
        _gap.Fill = Token(GapToken);
        _ring.Stroke = tint;
        _ring.StrokeDashArray = state == AvatarState.Draft ? [2, 2] : null;
        _face.Width = diameter;
        _face.Height = diameter;
        _faceDisc!.Width = diameter;
        _faceDisc.Height = diameter;
        _faceDisc.Fill = Token(GnToken.BgHover);
        var neutral = state == AvatarState.Automatic;
        _faceIcon!.Visibility = neutral ? Visibility.Visible : Visibility.Collapsed;
        _faceIcon.FontSize = diameter * 0.45;
        _faceIcon.Foreground = Token(GnToken.Text3);
        _faceText!.Visibility = neutral ? Visibility.Collapsed : Visibility.Visible;
        _faceText.FontSize = diameter * 0.4;
        _faceText.Foreground = Token(GnToken.Text2);
        _faceText.Text = Initials.Length > 2 ? Initials[..2] : Initials;
    }

    private void Build()
    {
        _disc = new Ellipse { Width = 34, Height = 34 };
        _gap = new Ellipse { Width = 28, Height = 28 };
        _ring = new Ellipse { Width = 33, Height = 33, StrokeThickness = 1.5 };
        _faceDisc = new Ellipse();
        _faceIcon = new FontIcon { Glyph = "\uE774", FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets") };
        _faceText = new TextBlock { FontWeight = FontWeights.SemiBold, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center };
        _face = new Grid();
        _face.Children.Add(_faceDisc);
        _face.Children.Add(_faceIcon);
        _face.Children.Add(_faceText);

        var root = new Grid { Width = GnSize.SenderAvatar, Height = GnSize.SenderAvatar };
        root.Children.Add(_disc);
        root.Children.Add(_gap);
        root.Children.Add(_ring);
        root.Children.Add(_face);
        Content = root;
    }
}
