using GNative.App.Theming;
using GNative.Desktop.Design;
using GNative.Desktop.ViewModels;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace GNative.App.Controls;

/// <summary>
/// The sheet of New view and Edit view (SW-81): a name and a checklist of the accounts. The primary button stays off until there
/// is a name and at least two accounts. Esc cancels, Enter confirms when the form is valid. State lives in <see cref="ViewEditorModel"/>.
/// </summary>
public sealed class ViewEditorDialog : ContentDialog
{
    private readonly ViewEditorModel _editor;
    private readonly ElementTheme _theme;
    private readonly TextBlock _hint = new() { FontSize = 12 };
    private readonly TextBlock _error = new() { FontSize = 12, TextWrapping = TextWrapping.Wrap, Visibility = Visibility.Collapsed };

    public ViewEditorDialog(ViewEditorModel editor, XamlRoot root, ElementTheme theme)
    {
        _editor = editor;
        _theme = theme;
        XamlRoot = root;
        RequestedTheme = theme;
        Title = editor.Title;
        PrimaryButtonText = editor.PrimaryText;
        CloseButtonText = "Cancel";
        DefaultButton = ContentDialogButton.Primary;
        Background = ThemeResources.Brush(GnToken.BgRaised, theme);
        Foreground = ThemeResources.Brush(GnToken.Text, theme);
        Content = BuildContent();
        PrimaryButtonClick += OnPrimary;
        _editor.PropertyChanged += (_, _) => Sync();
        Sync();
    }

    private StackPanel BuildContent()
    {
        var name = new TextBox
        {
            Text = _editor.Name,
            PlaceholderText = "Work, Family…",
            Header = "Name",
            Background = ThemeResources.Brush(GnToken.BgInset, _theme),
        };
        AutomationProperties.SetName(name, "View name");
        name.TextChanged += (_, _) => _editor.Name = name.Text;
        Opened += (_, _) => name.Focus(FocusState.Programmatic);

        _hint.Foreground = ThemeResources.Brush(GnToken.Text2, _theme);
        _error.Foreground = ThemeResources.Brush(GnToken.Danger, _theme);

        var list = new StackPanel { Spacing = 2 };
        foreach (var account in _editor.Accounts)
        {
            list.Children.Add(AccountRow(account));
        }

        return new StackPanel
        {
            Width = 360,
            Spacing = 14,
            Children = { name, new StackPanel { Spacing = 6, Children = { _hint, list } }, _error },
        };
    }

    private CheckBox AccountRow(ViewEditorAccount account)
    {
        var disc = new Grid { Width = 24, Height = 24 };
        disc.Children.Add(new Ellipse { Width = 24, Height = 24, Fill = ThemeResources.Brush(account.TintKey, _theme) });
        disc.Children.Add(new TextBlock
        {
            Text = account.Initial,
            FontSize = 12,
            FontWeight = FontWeights.Bold,
            Foreground = ThemeResources.Brush(GnToken.OnAcc, _theme),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
        });
        var texts = new StackPanel
        {
            VerticalAlignment = VerticalAlignment.Center,
            Children =
            {
                new TextBlock { Text = account.Name, FontSize = 13, FontWeight = FontWeights.Medium, Foreground = ThemeResources.Brush(GnToken.Text, _theme) },
                new TextBlock { Text = account.Email, FontSize = 12, Foreground = ThemeResources.Brush(GnToken.Text2, _theme) },
            },
        };
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 10, Children = { disc, texts } };
        var box = new CheckBox { Content = row, IsChecked = account.IsChosen, MinWidth = 0 };
        AutomationProperties.SetName(box, $"{account.Name}, {account.Email}");
        box.Checked += (_, _) => account.IsChosen = true;
        box.Unchecked += (_, _) => account.IsChosen = false;
        return box;
    }

    private void Sync()
    {
        _hint.Text = _editor.ChosenText;
        IsPrimaryButtonEnabled = _editor.CanSave;
        _error.Text = _editor.Error ?? string.Empty;
        _error.Visibility = _editor.Error is null ? Visibility.Collapsed : Visibility.Visible;
    }

    private void OnPrimary(ContentDialog sender, ContentDialogButtonClickEventArgs args)
    {
        // A rule that fails keeps the sheet open with the reason.
        args.Cancel = !_editor.TrySave();
    }
}
