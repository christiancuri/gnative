using System.ComponentModel;
using GNative.App.Theming;
using GNative.Desktop.Design;
using GNative.Desktop.Diagnostics;
using GNative.Desktop.Launch;
using GNative.Desktop.Mail;
using GNative.Desktop.Updates;
using GNative.Desktop.Views;
using GNative.Desktop.ViewModels;
using GNative.Updates;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;
using Windows.System;

namespace GNative.App;

/// <summary>
/// The main window: account rail, sidebar, thread list and reader header, with the caption buttons over the custom title area.
/// State and behaviour live in <see cref="MainWindowViewModel"/> (GNative.Desktop); this file only wires the view to it.
/// </summary>
[System.Diagnostics.CodeAnalysis.SuppressMessage("Design", "CA1001", Justification = "A Window cannot be disposed; the update service is disposed in the Closed handler.")]
public sealed partial class MainWindow : Window
{
    private const int DefaultWidth = 1280;
    private const int DefaultHeight = 752;

    private readonly LaunchOptions _options;
    private readonly UpdateService _updates;
    private bool _syncingSelection;
#if GN_BENCH
    private readonly Bench.ListBench? _bench;
#endif

    internal MainWindow(LaunchOptions options)
    {
        _options = options;
        Fixture = new FixtureMailSource(options.ThreadCount);
        // The service captures this thread's synchronization context (set in Program), so its events arrive on the UI thread.
        // Nothing is saved: this build holds sample data only, so there is nothing to lose when it restarts.
        _updates = new UpdateService(
            () => Task.FromResult(true),
            () => DispatcherQueue.TryEnqueue(Close),
            options.UpdateFeed ?? UpdateFeed.DefaultUrl,
            UpdateLog.For(AppPaths.ForCurrentUser().Logs));
        var version = typeof(MainWindow).Assembly.GetName().Version is { } v ? $"{v.Major}.{v.Minor}.{v.Build}" : "0.0.0";
        ViewModel = new MainWindowViewModel(Fixture, TimeZoneInfo.Utc, FixtureMailSource.TintOf, new UpdatesModel(_updates, version), new AccountViewStore(AppPaths.ForCurrentUser().Views));
        InitializeComponent();
#if GN_BENCH
        if (Bench.ListBench.PathFromArguments() is { } benchPath)
        {
            _bench = new Bench.ListBench(this, Win32Interop.GetWindowFromWindowId(AppWindow.Id), ThreadList, Root, FilterBar, ViewModel, Fixture, benchPath);
        }
#endif

        if (options.Theme is { } theme)
        {
            Root.RequestedTheme = theme == GnTheme.Dark ? ElementTheme.Dark : ElementTheme.Light;
        }

        SystemBackdrop = new MicaBackdrop();
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(DragRegion);
        ConfigureWindow();
        ClipThreadListToItsCell();
        BuildFilterBar();
        AddAccountShortcuts();
        AddMoveShortcuts();

        Root.ActualThemeChanged += (_, _) => ApplyCaptionColors();
        Root.Loaded += (_, _) =>
        {
            ApplyCaptionColors();
            RenderFilterBar();
            UpdateCaptionInset();
            SyncSelection();
            _updates.Start();
#if GN_BENCH
            _ = _bench?.RunAsync();
#endif
        };
        ViewModel.PropertyChanged += OnViewModelChanged;
        ViewModel.EntriesUpdating += OnEntriesUpdating;
        Closed += (_, _) =>
        {
            ViewModel.PropertyChanged -= OnViewModelChanged;
            // The point of no return: a downloaded update is installed by the updater once this process is gone.
            _ = _updates.ApplyOnExit();
            ViewModel.Updates.Dispose();
            _updates.Dispose();
        };
    }

    public MainWindowViewModel ViewModel { get; }

    internal FixtureMailSource Fixture { get; }

    internal void BringToFront()
    {
        if (AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized } presenter)
        {
            presenter.Restore();
        }

        AppWindow.Show();
        Activate();
        _ = Native.SetForegroundWindow(Win32Interop.GetWindowFromWindowId(AppWindow.Id));
    }

    /// <summary>
    /// Once the scrolled content is taller than about 2^21 px (about 35,000 rows of 60 px) WinUI stops honouring the XAML clip of the
    /// list: rows drew over the footer (seen from 40,000 rows, none at 30,000). A composition inset clip on the list's own visual
    /// follows its size and is honoured at any length.
    /// </summary>
    private void ClipThreadListToItsCell()
    {
        var visual = Microsoft.UI.Xaml.Hosting.ElementCompositionPreview.GetElementVisual(ThreadList);
        visual.Clip = visual.Compositor.CreateInsetClip(0, 0, 0, 0);
    }

    private void ConfigureWindow()
    {
        var (width, height) = _options.WindowSize ?? (DefaultWidth, DefaultHeight);
        AppWindow.Resize(new SizeInt32(width, height));
        if (AppWindow.Presenter is OverlappedPresenter presenter)
        {
            presenter.PreferredMinimumWidth = (int)GnSize.WindowMinWidth;
            presenter.PreferredMinimumHeight = (int)GnSize.WindowMinHeight;
        }

        if (_options.WindowSize is null)
        {
            var area = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
            AppWindow.Move(new PointInt32(
                area.X + Math.Max(0, (area.Width - width) / 2),
                area.Y + Math.Max(0, (area.Height - height) / 2)));
        }
        else
        {
            AppWindow.Move(new PointInt32(0, 0));
        }
    }

    /// <summary>Windows draws the caption buttons; they take the theme's colours and leave the content visible behind them.</summary>
    private void ApplyCaptionColors()
    {
        if (!AppWindowTitleBar.IsCustomizationSupported())
        {
            return;
        }

        var theme = Root.ActualTheme;
        var bar = AppWindow.TitleBar;
        bar.ButtonBackgroundColor = Colors.Transparent;
        bar.ButtonInactiveBackgroundColor = Colors.Transparent;
        bar.ButtonForegroundColor = ThemeResources.Color(GnToken.Text, theme);
        bar.ButtonInactiveForegroundColor = ThemeResources.Color(GnToken.Text3, theme);
        bar.ButtonHoverBackgroundColor = ThemeResources.Color(GnToken.BgHover, theme);
        bar.ButtonHoverForegroundColor = ThemeResources.Color(GnToken.Text, theme);
        bar.ButtonPressedBackgroundColor = ThemeResources.Color(GnToken.Border, theme);
        bar.ButtonPressedForegroundColor = ThemeResources.Color(GnToken.Text, theme);
    }

    /// <summary>The reader header stops before the caption buttons (the system reports their width in pixels).</summary>
    private void UpdateCaptionInset()
    {
        if (Root.XamlRoot is null || !AppWindowTitleBar.IsCustomizationSupported())
        {
            return;
        }

        CaptionInset.Width = new GridLength(AppWindow.TitleBar.RightInset / Root.XamlRoot.RasterizationScale);
    }

    /// <summary>The list is 440 wide when there is room and gives way down to 340 so the reader keeps its 420 (MainWindowView.swift).</summary>
    private void Root_SizeChanged(object sender, SizeChangedEventArgs e)
    {
        var fixedColumns = GnSize.Rail + GnSize.Sidebar + 3;
        var available = e.NewSize.Width - fixedColumns;
        var list = Math.Clamp(GnSize.ListIdealWidth, GnSize.ListMinWidth, Math.Max(GnSize.ListMinWidth, available - GnSize.ReaderMinWidth));
        ListColumn.Width = new GridLength(Math.Min(list, GnSize.ListMaxWidth));
        UpdateCaptionInset();
    }

    // Rail and sidebar

    private void RestartToUpdate_Click(object sender, RoutedEventArgs e) => _ = ViewModel.Updates.RestartAsync();

    private void AllAccounts_Click(object sender, RoutedEventArgs e) => ViewModel.SelectAllAccounts();

    private void View_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext is ViewItemViewModel view)
        {
            ViewModel.SelectView(view.View.Id);
        }
    }

    /// <summary>Right-click on a view circle: Edit view…, Mark all as read, Delete view (no mail is touched, so no confirmation).</summary>
    private void View_ContextRequested(UIElement sender, ContextRequestedEventArgs args)
    {
        if (((FrameworkElement)sender).DataContext is not ViewItemViewModel item)
        {
            return;
        }

        var id = item.View.Id;
        var flyout = new MenuFlyout();
        var icons = new FontFamily((string)Application.Current.Resources["GnIcons"]);
        var edit = new MenuFlyoutItem { Text = "Edit view…", Icon = new FontIcon { Glyph = "\uE70F", FontFamily = icons } };
        edit.Click += (_, _) => _ = ShowViewEditorAsync(ViewModel.EditViewEditor(id));
        var read = new MenuFlyoutItem { Text = "Mark all as read", Icon = new FontIcon { Glyph = "\uE8C3", FontFamily = icons } };
        read.Click += (_, _) => ViewModel.MarkViewRead(id);
        var delete = new MenuFlyoutItem { Text = "Delete view", Icon = new FontIcon { Glyph = "\uE74D", FontFamily = icons } };
        delete.Click += (_, _) => ViewModel.DeleteView(id);
        flyout.Items.Add(edit);
        flyout.Items.Add(read);
        flyout.Items.Add(new MenuFlyoutSeparator());
        flyout.Items.Add(delete);

        if (args.TryGetPosition(sender, out var point))
        {
            flyout.ShowAt(sender, point);
        }
        else
        {
            flyout.ShowAt((FrameworkElement)sender);
        }

        args.Handled = true;
    }

    private void AddFlyout_Opening(object? sender, object e)
    {
        AddViewItem.IsEnabled = ViewModel.CanAddView;
        ToolTipService.SetToolTip(AddViewItem, ViewModel.AddViewDisabledReason);
    }

    private void AddView_Click(object sender, RoutedEventArgs e) => _ = ShowViewEditorAsync(ViewModel.NewViewEditor());

    private bool _editorOpen;

    /// <summary>The sheet for a new or an existing view; Create / Save stays off until there is a name and two accounts.</summary>
    private async Task ShowViewEditorAsync(ViewEditorModel? editor)
    {
        if (editor is null || _editorOpen || Root.XamlRoot is null)
        {
            return;
        }

        _editorOpen = true;
        try
        {
            _ = await new Controls.ViewEditorDialog(editor, Root.XamlRoot, Root.ActualTheme).ShowAsync();
        }
        finally
        {
            _editorOpen = false;
        }
    }

    private void Account_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext is AccountItemViewModel account)
        {
            ViewModel.SelectAccount(account.Account.Id);
        }
    }

    private void Sidebar_Click(object sender, RoutedEventArgs e)
    {
        if (((FrameworkElement)sender).DataContext is not SidebarItemViewModel item)
        {
            return;
        }

        if (item.IsGroup && item.Account is { } account)
        {
            ViewModel.ToggleAccountGroup(account);
        }
        else if (item.Mailbox is { } mailbox)
        {
            ViewModel.SelectMailbox(mailbox);
        }
    }

    /// <summary>Ctrl+1 to Ctrl+9 jump to the account at that rail position; Ctrl+0 shows all accounts.</summary>
    private void AddAccountShortcuts()
    {
        for (var index = 0; index <= 9; index++)
        {
            var number = index;
            var accelerator = new KeyboardAccelerator { Key = VirtualKey.Number0 + number, Modifiers = VirtualKeyModifiers.Control };
            accelerator.Invoked += (_, args) =>
            {
                ViewModel.SelectAccountAtRailIndex(number);
                args.Handled = true;
            };
            Root.KeyboardAccelerators.Add(accelerator);
        }
    }

    // Thread list

    private void BuildFilterBar()
    {
        foreach (var filter in ViewModel.Filters)
        {
            var captured = filter;
            var button = new Button
            {
                Style = (Style)Application.Current.Resources["GnRowButtonStyle"],
                Height = 26,
                Tag = filter,
                HorizontalAlignment = HorizontalAlignment.Left,
                HorizontalContentAlignment = HorizontalAlignment.Stretch,
                VerticalContentAlignment = VerticalAlignment.Stretch,
            };
            AutomationProperties.SetName(button, filter.Title());
            button.Click += (_, _) => ViewModel.SetFilter(captured);
            FilterBar.Children.Add(button);
        }

        RenderFilterBar();
        Root.ActualThemeChanged += (_, _) => RenderFilterBar();
    }

    private void RenderFilterBar()
    {
        foreach (var button in FilterBar.Children.OfType<Button>())
        {
            var filter = (ListFilter)button.Tag;
            var selected = filter == ViewModel.Filter;
            var theme = Root.ActualTheme;
            var text = new TextBlock
            {
                Text = filter.Title(),
                FontSize = 13,
                FontWeight = Microsoft.UI.Text.FontWeights.Medium,
                Foreground = ThemeResources.Brush(selected ? GnToken.Text : GnToken.Text2, theme),
                VerticalAlignment = VerticalAlignment.Center,
            };
            // The pill fills the tab; only the text is inset (padding on the grid would shrink the pill too).
            text.Margin = new Thickness(10, 0, 10, 0);
            var tab = new Grid();
            if (selected)
            {
                tab.Children.Add(new Microsoft.UI.Xaml.Controls.Border
                {
                    CornerRadius = new CornerRadius(7),
                    Background = ThemeResources.Brush(GnToken.BgHover, theme),
                    Margin = new Thickness(0),
                });
            }

            tab.Children.Add(text);
            button.Content = tab;
        }
    }

    private void ThreadList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_syncingSelection)
        {
            return;
        }

        if (e.AddedItems.FirstOrDefault() is ThreadListEntry { Thread: { } thread })
        {
            ViewModel.SelectThread(thread.Key);
        }
    }

    /// <summary>The list item's accessible name is the row's: "unread, Sender, Subject".</summary>
    private void ThreadList_ContainerContentChanging(ListViewBase sender, ContainerContentChangingEventArgs args)
    {
        if (args.Item is ThreadListEntry entry)
        {
            AutomationProperties.SetName(args.ItemContainer, entry.AutomationName);
            args.ItemContainer.Style = (Style)Application.Current.Resources[entry.IsHeader ? "GnThreadHeaderStyle" : "GnThreadItemStyle"];
        }
    }

    /// <summary>J and K move through the list from anywhere in the window, except while typing in a text box.</summary>
    private void AddMoveShortcuts()
    {
        foreach (var (key, offset) in new[] { (VirtualKey.J, 1), (VirtualKey.K, -1) })
        {
            var step = offset;
            var accelerator = new KeyboardAccelerator { Key = key };
            accelerator.Invoked += (_, args) =>
            {
                if (FocusManager.GetFocusedElement(Root.XamlRoot) is TextBox or PasswordBox or RichEditBox)
                {
                    return;
                }

                ViewModel.MoveFocus(step);
                args.Handled = true;
            };
            Root.KeyboardAccelerators.Add(accelerator);
        }
    }

    private void Previous_Click(object sender, RoutedEventArgs e) => ViewModel.MoveFocus(-1);

    private void Next_Click(object sender, RoutedEventArgs e) => ViewModel.MoveFocus(1);

    // View model to view

    private void OnViewModelChanged(object? sender, PropertyChangedEventArgs e)
    {
        switch (e.PropertyName)
        {
            case nameof(MainWindowViewModel.Entries):
            case nameof(MainWindowViewModel.SelectedThread):
                SyncSelection();
                break;
            case nameof(MainWindowViewModel.Filter):
                RenderFilterBar();
                break;
            default:
                break;
        }
    }

    /// <summary>
    /// A refresh edits the list in place. At the top of the list a new conversation pushes the rows down and shows itself; anywhere
    /// else the rows on screen stay where they are (the view keeps them in view whatever is inserted above).
    /// </summary>
    private void OnEntriesUpdating(object? sender, EventArgs e)
    {
        if (ThreadList.ItemsPanelRoot is ItemsStackPanel panel)
        {
            panel.ItemsUpdatingScrollMode = panel.FirstVisibleIndex <= 0 ? ItemsUpdatingScrollMode.KeepScrollOffset : ItemsUpdatingScrollMode.KeepItemsInView;
        }
    }

    /// <summary>Puts the list's selection on the conversation the view model has open (the list was rebuilt, or J and K moved it).</summary>
    private void SyncSelection()
    {
        var wanted = ViewModel.SelectedEntry;
        if (ReferenceEquals(ThreadList.SelectedItem, wanted))
        {
            return;
        }

        _syncingSelection = true;
        try
        {
            ThreadList.SelectedItem = wanted;
            if (wanted is not null)
            {
                ThreadList.ScrollIntoView(wanted);
            }
        }
        finally
        {
            _syncingSelection = false;
        }
    }
}
