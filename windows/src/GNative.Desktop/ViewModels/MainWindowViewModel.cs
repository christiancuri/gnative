using GNative.Core.Mail;
using GNative.Desktop.Design;
using GNative.Desktop.Mail;
using GNative.Desktop.Navigation;

namespace GNative.Desktop.ViewModels;

/// <summary>
/// State of the main window: the rail, the sidebar, the thread list and the reader header. Selection is by stable id
/// (account id plus mailbox plus thread id) and lives in <see cref="NavigationState"/>.
/// </summary>
public sealed class MainWindowViewModel : ObservableObject
{
    private readonly IMailSource _source;
    private readonly TimeZoneInfo _zone;
    private readonly Func<AccountId, AccountTint> _tintOf;
    private readonly HashSet<AccountId> _expandedAccounts = [];
    private IReadOnlyList<RailAccount> _accountList = [];
    private List<ThreadRow> _rows = [];
    private List<ThreadKey> _displayed = [];
    private bool _rebuilding;
    private ListFilter _filter = ListFilter.All;
    private ListSort _sort = ListSort.Newest;

    private IReadOnlyList<AccountItemViewModel> _accounts = [];
    private AllAccountsItemViewModel? _allAccounts;
    private IReadOnlyList<SidebarItemViewModel> _sidebarItems = [];
    private IReadOnlyList<ThreadListEntry> _entries = [];
    private string _sidebarTitle = string.Empty;
    private string _sidebarSubtitle = string.Empty;
    private string _listTitle = string.Empty;
    private string _listSubtitle = string.Empty;
    private string _footerText = string.Empty;
    private string _searchPlaceholder = string.Empty;
    private string _positionText = string.Empty;
    private ThreadRowViewModel? _selectedThread;
    private AccountScope _shownScope;
    private MailboxSelection? _shownMailbox;
    private ListFilter _shownFilter;

    public MainWindowViewModel(IMailSource source, TimeZoneInfo zone, Func<AccountId, AccountTint> tintOf)
    {
        ArgumentNullException.ThrowIfNull(source);
        ArgumentNullException.ThrowIfNull(zone);
        ArgumentNullException.ThrowIfNull(tintOf);
        _source = source;
        _zone = zone;
        _tintOf = tintOf;
        _accountList = source.Accounts();
        Navigation = new NavigationState(_accountList.Select(account => account.Id));
        Navigation.Changed += (_, _) => OnNavigationChanged();
        Filters = [.. Enum.GetValues<ListFilter>()];
        Rebuild();
    }

    public NavigationState Navigation { get; }

    public IReadOnlyList<ListFilter> Filters { get; }

    public IReadOnlyList<AccountItemViewModel> Accounts
    {
        get => _accounts;
        private set => Set(ref _accounts, value);
    }

    public AllAccountsItemViewModel? AllAccounts
    {
        get => _allAccounts;
        private set => Set(ref _allAccounts, value);
    }

    public bool ShowsAllAccounts => _accountList.Count > 1;

    public IReadOnlyList<SidebarItemViewModel> SidebarItems
    {
        get => _sidebarItems;
        private set => Set(ref _sidebarItems, value);
    }

    public string SidebarTitle
    {
        get => _sidebarTitle;
        private set => Set(ref _sidebarTitle, value);
    }

    public string SidebarSubtitle
    {
        get => _sidebarSubtitle;
        private set => Set(ref _sidebarSubtitle, value);
    }

    public string ListTitle
    {
        get => _listTitle;
        private set => Set(ref _listTitle, value);
    }

    public string ListSubtitle
    {
        get => _listSubtitle;
        private set => Set(ref _listSubtitle, value);
    }

    public string FooterText
    {
        get => _footerText;
        private set => Set(ref _footerText, value);
    }

    public string SearchPlaceholder
    {
        get => _searchPlaceholder;
        private set => Set(ref _searchPlaceholder, value);
    }

    public IReadOnlyList<ThreadListEntry> Entries
    {
        get => _entries;
        private set => Set(ref _entries, value);
    }

    public ListFilter Filter => _filter;

    public string SortText => $"{_sort.Title()} {_sort.Arrow()}";

    /// <summary>The conversation open in the reader, or null.</summary>
    public ThreadRowViewModel? SelectedThread
    {
        get => _selectedThread;
        private set
        {
            if (Set(ref _selectedThread, value))
            {
                Raise(nameof(HasSelection));
                Raise(nameof(ReaderSubject));
                Raise(nameof(ReaderSender));
                Raise(nameof(ReaderMeta));
                Raise(nameof(ReaderAccountName));
                Raise(nameof(ReaderAccountTintKey));
                Raise(nameof(ReaderMailboxChip));
            }
        }
    }

    public bool HasSelection => _selectedThread is not null;

    public bool HasNoSelection => _selectedThread is null;

    public string ReaderSubject => _selectedThread?.Row.Subject ?? string.Empty;

    public string ReaderSender => _selectedThread?.Row.SenderName ?? string.Empty;

    public string ReaderMeta
    {
        get
        {
            if (_selectedThread is not { } thread)
            {
                return string.Empty;
            }

            var count = thread.Row.MessageCount;
            var messages = count == 1 ? "1 message" : $"{count} messages";
            return $"{messages}, latest {ThreadDateFormatter.Text(thread.Row.Date, _source.Now, _zone)}";
        }
    }

    public string ReaderAccountName =>
        _selectedThread is { } thread ? _accountList.FirstOrDefault(a => a.Id == thread.Key.Account)?.Name ?? string.Empty : string.Empty;

    public string ReaderAccountTintKey =>
        _selectedThread is { } thread ? TintKeys.For(_tintOf(thread.Key.Account)) : TintKeys.For(AccountPalette.Entries[0].Tint);

    public string ReaderMailboxChip => Navigation.Mailbox switch
    {
        MailboxSelection.SystemBox box => box.Mailbox.Title(),
        MailboxSelection.LabelBox label => LabelName(label.Account, label.LabelId),
        _ => string.Empty,
    };

    public string PositionText
    {
        get => _positionText;
        private set => Set(ref _positionText, value);
    }

    // Navigation

    public void SelectAllAccounts() => Navigation.SelectScope(AccountScope.All);

    public void SelectAccount(AccountId account) => Navigation.SelectScope(AccountScope.ForAccount(account));

    /// <summary>Ctrl+1 to Ctrl+9 jump to the account at that rail position; Ctrl+0 shows all accounts.</summary>
    public void SelectAccountAtRailIndex(int index)
    {
        if (index == 0)
        {
            SelectAllAccounts();
        }
        else if (index > 0 && index <= _accountList.Count)
        {
            SelectAccount(_accountList[index - 1].Id);
        }
    }

    public void SelectMailbox(MailboxSelection mailbox) => Navigation.SelectMailbox(mailbox);

    public void SelectThread(ThreadKey key)
    {
        if (_rows.Any(row => row.Key == key))
        {
            Navigation.SelectThread(key);
        }
    }

    /// <summary>J and K, and the reader's chevrons: moves the open conversation by <paramref name="offset"/> rows.</summary>
    public void MoveFocus(int offset)
    {
        if (_displayed.Count == 0)
        {
            return;
        }

        // The displayed order: the list groups by day, so a pinned old thread is not at the top.
        var current = Navigation.SelectedThread is { } key ? _displayed.IndexOf(key) : -1;
        var start = current >= 0 ? current : (offset > 0 ? -1 : _displayed.Count);
        var next = Math.Clamp(start + offset, 0, _displayed.Count - 1);
        Navigation.SelectThread(_displayed[next]);
    }

    public void SetFilter(ListFilter filter)
    {
        if (filter == _filter)
        {
            return;
        }

        _filter = filter;
        Raise(nameof(Filter));
        Rebuild();
    }

    public void ToggleAccountGroup(AccountId account)
    {
        if (!_expandedAccounts.Remove(account))
        {
            _expandedAccounts.Add(account);
        }

        BuildSidebar();
    }

    // Building

    /// <summary>
    /// A new conversation in the same list only moves the selection (the list keeps its scroll position and keyboard
    /// focus); a new scope, mailbox or filter rebuilds everything.
    /// </summary>
    private void OnNavigationChanged()
    {
        if (_rebuilding)
        {
            return; // Rebuild is dropping a hidden conversation itself and builds everything right after.
        }

        if (Navigation.Scope == _shownScope && Navigation.Mailbox == _shownMailbox && _filter == _shownFilter)
        {
            ApplySelection();
        }
        else
        {
            Rebuild();
        }
    }

    private void ApplySelection()
    {
        var selected = Navigation.SelectedThread;
        foreach (var thread in _entries.Select(entry => entry.Thread).OfType<ThreadRowViewModel>())
        {
            thread.IsSelected = thread.Key == selected;
        }

        BuildReader();
    }

    private void Rebuild()
    {
        var scope = Navigation.Scope;
        (_shownScope, _shownMailbox, _shownFilter) = (scope, Navigation.Mailbox, _filter);
        _accountList = _source.Accounts();
        _rows = [.. _source.Threads(new ThreadQuery(scope, Navigation.Mailbox, _filter, _sort))];

        // A remembered conversation that is no longer in the list is dropped (the route is saved by the state). The
        // Changed event that raises is ignored: the build below covers it.
        if (Navigation.SelectedThread is { } open && _rows.All(row => row.Key != open))
        {
            _rebuilding = true;
            try
            {
                Navigation.ClearSelection();
            }
            finally
            {
                _rebuilding = false;
            }
        }

        BuildRail();
        BuildSidebar();
        BuildList();
        BuildReader();
    }

    private void BuildRail()
    {
        var scope = Navigation.Scope;
        Accounts = [.. _accountList.Select((account, index) => new AccountItemViewModel(account, _tintOf(account.Id), index + 1)
        {
            IsActive = scope.Account == account.Id,
        })];
        AllAccounts = ShowsAllAccounts
            ? new AllAccountsItemViewModel(
                [.. _accountList.Take(3).Select(account => TintKeys.For(_tintOf(account.Id)))],
                _accountList.Sum(account => account.Unread))
            {
                IsActive = scope.IsAll,
            }
            : null;
        Raise(nameof(ShowsAllAccounts));
    }

    private void BuildSidebar()
    {
        var scope = Navigation.Scope;
        (SidebarTitle, SidebarSubtitle) = scope.Account is { } id && _accountList.FirstOrDefault(a => a.Id == id) is { } current
            ? (current.Name, current.Email)
            : ("All accounts", $"{_accountList.Count} Gmail accounts");

        var items = new List<SidebarItemViewModel>();
        foreach (var item in _source.Mailboxes())
        {
            items.Add(MailboxEntry(item, scope));
        }

        // Favourites, then labels (one account) or labels by account (all accounts).
        var allLabels = _accountList.ToDictionary(a => a.Id, a => _source.Labels(a.Id));
        var favorites = allLabels.Values.SelectMany(labels => labels).Where(label => label.IsFavorite && scope.Includes(label.Account)).ToList();
        var first = true;
        if (favorites.Count > 0)
        {
            items.Add(Title("Favorites", first));
            first = false;
            items.AddRange(favorites.Select(label => LabelItem(label, showsDot: true)));
        }

        if (scope.Account is { } single)
        {
            items.Add(Title("Labels", first));
            items.AddRange(allLabels[single].Select(label => LabelItem(label, showsDot: false)));
        }
        else
        {
            items.Add(Title("Labels by account", first));
            foreach (var account in _accountList)
            {
                var labels = allLabels[account.Id];
                var expanded = _expandedAccounts.Contains(account.Id);
                items.Add(new SidebarItemViewModel
                {
                    Kind = SidebarItemKind.AccountGroup,
                    Title = account.Name,
                    AccountTintKey = TintKeys.For(_tintOf(account.Id)),
                    IsExpanded = expanded,
                    CountText = expanded ? null : $"{labels.Count} labels",
                    Account = account.Id,
                    AutomationName = $"{account.Name} labels, {(expanded ? "expanded" : "collapsed")}",
                });
                if (expanded)
                {
                    items.AddRange(labels.Select(label => LabelItem(label, showsDot: false)));
                }
            }
        }

        SidebarItems = items;
    }

    private static SidebarItemViewModel Title(string text, bool first) => new()
    {
        Kind = SidebarItemKind.SectionTitle,
        Title = text,
        SpaceBefore = !first,
        AutomationName = text,
    };

    private SidebarItemViewModel MailboxEntry(MailboxItem item, AccountScope scope)
    {
        var mailbox = MailboxSelection.System(item.Mailbox);
        string? plain = null;
        IReadOnlyList<TintedCount> tinted = [];
        if (item.Mailbox.ShowsPerAccountCounts() && scope.IsAll)
        {
            tinted =
            [
                .. item.Counts
                    .Where(count => Counts.Capped(count.Count) is not null)
                    .Select(count => new TintedCount(Counts.Capped(count.Count)!, TintKeys.For(_tintOf(count.Account)))),
            ];
        }
        else
        {
            var value = scope.IsAll ? item.Total : item.Counts.Where(count => scope.Includes(count.Account)).Sum(count => count.Count);
            plain = Counts.Capped(value);
        }

        return new SidebarItemViewModel
        {
            Kind = SidebarItemKind.Mailbox,
            Title = item.Mailbox.Title(),
            Glyph = GlyphOf(item.Mailbox),
            IsSelected = Navigation.Mailbox == mailbox,
            CountText = plain,
            TintedCounts = tinted,
            Mailbox = mailbox,
            AutomationName = plain is null && tinted.Count == 0 ? item.Mailbox.Title() : $"{item.Mailbox.Title()}, {plain ?? string.Join(' ', tinted.Select(t => t.Text))}",
        };
    }

    private SidebarItemViewModel LabelItem(SidebarLabel label, bool showsDot)
    {
        var mailbox = MailboxSelection.Label(label.Account, label.Id);
        var count = Counts.Capped(label.Unread);
        return new SidebarItemViewModel
        {
            Kind = SidebarItemKind.Label,
            Title = label.Name,
            Depth = label.Depth,
            ColorHex = label.ColorHex,
            CountText = count,
            AccountTintKey = showsDot ? TintKeys.For(_tintOf(label.Account)) : null,
            IsSelected = Navigation.Mailbox == mailbox,
            Mailbox = mailbox,
            Account = label.Account,
            AutomationName = count is null ? $"Label {label.Name}" : $"Label {label.Name}, {count}",
        };
    }

    private static SidebarGlyph GlyphOf(SystemMailbox mailbox) => mailbox switch
    {
        SystemMailbox.Inbox => SidebarGlyph.Inbox,
        SystemMailbox.Starred => SidebarGlyph.Starred,
        SystemMailbox.Snoozed => SidebarGlyph.Snoozed,
        SystemMailbox.Sent => SidebarGlyph.Sent,
        SystemMailbox.Drafts => SidebarGlyph.Drafts,
        SystemMailbox.AllMail => SidebarGlyph.AllMail,
        SystemMailbox.Spam => SidebarGlyph.Spam,
        SystemMailbox.Trash => SidebarGlyph.Trash,
        _ => SidebarGlyph.None,
    };

    private string LabelName(AccountId account, string labelId) =>
        _source.Labels(account).FirstOrDefault(label => label.Id == labelId)?.Name ?? "Label";

    private void BuildList()
    {
        var scope = Navigation.Scope;
        var selected = Navigation.SelectedThread;
        ListTitle = Navigation.Mailbox switch
        {
            MailboxSelection.SystemBox { Mailbox: SystemMailbox.Inbox } when scope.IsAll => "Unified Inbox",
            MailboxSelection.SystemBox box => box.Mailbox.Title(),
            MailboxSelection.LabelBox label => LabelName(label.Account, label.LabelId),
            _ => string.Empty,
        };
        var unread = _rows.Count(row => row.IsUnread);
        ListSubtitle = unread > 0 ? $"{unread} unread" : string.Empty;
        SearchPlaceholder = scope.Account is { } id
            ? $"Search {_accountList.FirstOrDefault(a => a.Id == id)?.Name ?? "mail"}"
            : "Search all mail";
        FooterText = _rows.Count == 0 ? string.Empty : $"Showing {_rows.Count} threads";

        var entries = new List<ThreadListEntry>();
        foreach (var section in ThreadGrouper.Sections(_rows, _source.Now, _zone, _sort == ListSort.Newest))
        {
            entries.Add(ThreadListEntry.Header(section.Title));
            entries.AddRange(section.Rows.Select(row => ThreadListEntry.ForThread(RowOf(row, selected))));
        }

        Entries = entries;
        _displayed = [.. entries.Select(entry => entry.Thread).OfType<ThreadRowViewModel>().Select(thread => thread.Key)];
        Raise(nameof(Filter));
        Raise(nameof(SortText));
    }

    private ThreadRowViewModel RowOf(ThreadRow row, ThreadKey? selected)
    {
        var (text, icon) = TimeOf(row);
        return new ThreadRowViewModel(row, TintKeys.For(_tintOf(row.Key.Account)), text, icon, row.Key == selected);
    }

    /// <summary>Snoozed rows show when they return (the default 08:00 is left out), scheduled rows when they go out.</summary>
    private (string Text, TimeIcon Icon) TimeOf(ThreadRow row)
    {
        if (row.SnoozedUntil is { } until)
        {
            var text = ThreadDateFormatter.FutureText(until, _source.Now, _zone).Replace(" 08:00", string.Empty, StringComparison.Ordinal);
            return (text, TimeIcon.Snoozed);
        }

        return row.ScheduledAt is { } at
            ? (ThreadDateFormatter.FutureText(at, _source.Now, _zone), TimeIcon.Scheduled)
            : (ThreadDateFormatter.Text(row.Date, _source.Now, _zone), TimeIcon.None);
    }

    private void BuildReader()
    {
        var selected = Navigation.SelectedThread;
        SelectedThread = selected is { } key
            ? _entries.Select(entry => entry.Thread).FirstOrDefault(thread => thread is not null && thread.Key == key)
            : null;
        Raise(nameof(HasNoSelection));
        var index = selected is { } open ? _displayed.IndexOf(open) : -1;
        PositionText = _displayed.Count == 0 ? string.Empty : index >= 0 ? $"{index + 1} of {_displayed.Count}" : $"{_displayed.Count} threads";
    }
}
