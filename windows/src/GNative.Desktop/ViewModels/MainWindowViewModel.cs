using GNative.Core.Mail;
using GNative.Desktop.Design;
using GNative.Desktop.Mail;
using GNative.Desktop.Navigation;
using GNative.Desktop.Updates;
using GNative.Desktop.Views;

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
    private readonly AccountViewStore _viewStore;
    private IReadOnlyList<ViewItemViewModel> _views = [];
    private IReadOnlyList<RailAccount> _accountList = [];
    private List<ThreadRow> _rows = [];
    private ThreadListEntry? _selectedEntry;
    private int _selectedPosition = -1;
    private bool _rebuilding;
    private ListFilter _filter = ListFilter.All;
    private ListSort _sort = ListSort.Newest;

    private IReadOnlyList<AccountItemViewModel> _accounts = [];
    private AllAccountsItemViewModel? _allAccounts;
    private IReadOnlyList<SidebarItemViewModel> _sidebarItems = [];
    private EntryList _entries = new();
    private readonly Func<ThreadRow, ThreadRowViewModel> _makeRow;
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

    public MainWindowViewModel(IMailSource source, TimeZoneInfo zone, Func<AccountId, AccountTint> tintOf, UpdatesModel? updates = null, AccountViewStore? views = null)
    {
        ArgumentNullException.ThrowIfNull(source);
        ArgumentNullException.ThrowIfNull(zone);
        ArgumentNullException.ThrowIfNull(tintOf);
        _source = source;
        _zone = zone;
        _tintOf = tintOf;
        Updates = updates ?? new UpdatesModel(new NoUpdates(), "0.0.0");
        _makeRow = RowOf;
        _accountList = source.Accounts();
        Navigation = new NavigationState(_accountList.Select(account => account.Id));
        _viewStore = views ?? new AccountViewStore();
        _ = _viewStore.Prune([.. _accountList.Select(account => account.Id)]);
        Navigation.Changed += (_, _) => OnNavigationChanged();
        Filters = [.. Enum.GetValues<ListFilter>()];
        Rebuild();
    }

    public NavigationState Navigation { get; }

    /// <summary>The "Restart to update" item and the preview label.</summary>
    public UpdatesModel Updates { get; }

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

    /// <summary>The saved views, in rail order (their circles sit under "all accounts").</summary>
    public IReadOnlyList<ViewItemViewModel> Views
    {
        get => _views;
        private set => Set(ref _views, value);
    }

    public bool HasViews => _views.Count > 0;

    /// <summary>A view needs two accounts to group.</summary>
    public bool CanAddView => _accountList.Count >= AccountView.MinMembers;

    public string? AddViewDisabledReason => CanAddView ? null : "Add a second account first";

    /// <summary>The views file could not be read, so this session's views are not saved (the unreadable file is left as it is).</summary>
    public bool ViewsAreNotSaved => _viewStore.IsPersistenceBlocked;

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

    /// <summary>
    /// The flat list: day titles and conversations. A full rebuild swaps the instance; a refresh edits it in place
    /// (see <see cref="Refresh"/>), so the view keeps its scroll position and the rows that did not change.
    /// </summary>
    public IReadOnlyList<ThreadListEntry> Entries => _entries;

    /// <summary>The list entry of the open conversation, or null.</summary>
    public ThreadListEntry? SelectedEntry => _selectedEntry;

    /// <summary>Raised just before a refresh edits the list in place (the view picks how the scroll position reacts).</summary>
    public event EventHandler? EntriesUpdating;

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

    public void SelectView(AccountViewId id)
    {
        if (_viewStore.Views.FirstOrDefault(view => view.Id == id) is { } view)
        {
            Navigation.SelectScope(AccountScope.ForView(view));
        }
    }

    // Views

    public ViewEditorModel NewViewEditor() => new(this, null, _accountList, account => TintKeys.For(_tintOf(account)));

    public ViewEditorModel? EditViewEditor(AccountViewId id) =>
        _viewStore.Views.FirstOrDefault(view => view.Id == id) is { } view
            ? new ViewEditorModel(this, view, _accountList, account => TintKeys.For(_tintOf(account)))
            : null;

    /// <summary>Saves a new view and opens it. Throws <see cref="AccountViewException"/> when a rule fails (nothing is changed).</summary>
    public AccountView CreateView(string name, IReadOnlyList<AccountId> members)
    {
        var view = _viewStore.Create(name, members, RailOrder());
        Navigation.SelectScope(AccountScope.ForView(view));
        Refresh();
        return view;
    }

    public AccountView UpdateView(AccountViewId id, string name, IReadOnlyList<AccountId> members)
    {
        var view = _viewStore.Update(id, name, members, RailOrder());
        Navigation.RefreshView(view);
        Refresh();
        return view;
    }

    /// <summary>Deletes the view (no mail is touched). When it was on screen the window goes to all accounts.</summary>
    public void DeleteView(AccountViewId id)
    {
        if (_viewStore.Delete(id))
        {
            Navigation.RemoveView(id);
            Refresh();
        }
    }

    /// <summary>"Mark all as read" of a view: every unread conversation in its members' inboxes.</summary>
    public void MarkViewRead(AccountViewId id)
    {
        if (_viewStore.Views.FirstOrDefault(view => view.Id == id) is { } view)
        {
            _source.MarkInboxRead(view.AccountIds);
            Refresh();
        }
    }

    /// <summary>
    /// An account was removed (the future sign-out flow calls this once the source stopped listing it): it leaves every view, a view
    /// left with fewer than two accounts is deleted, and a window that showed it falls back to all accounts.
    /// </summary>
    public void RemoveAccount(AccountId account)
    {
        Navigation.RemoveAccount(account);
        var result = _viewStore.Prune(Navigation.AccountIds);
        foreach (var gone in result.Deleted)
        {
            Navigation.RemoveView(gone);
        }

        foreach (var view in result.Views)
        {
            Navigation.RefreshView(view);
        }

        Refresh();
    }

    private IReadOnlyList<AccountId> RailOrder() => [.. _accountList.Select(account => account.Id)];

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
        if (PositionOf(key) >= 0)
        {
            Navigation.SelectThread(key);
        }
    }

    /// <summary>J and K, and the reader's chevrons: moves the open conversation by <paramref name="offset"/> rows.</summary>
    public void MoveFocus(int offset)
    {
        if (_entries.Count == 0 || offset == 0)
        {
            return;
        }

        // The displayed order: the list groups by day, so a pinned old thread is not at the top. Titles are skipped.
        var step = Math.Sign(offset);
        var position = Navigation.SelectedThread is { } key ? PositionOf(key) : -1;
        if (position < 0)
        {
            position = step > 0 ? -1 : _entries.Count;
        }

        for (var moved = 0; moved < Math.Abs(offset); moved++)
        {
            var next = position + step;
            while (next >= 0 && next < _entries.Count && _entries[next].IsHeader)
            {
                next += step;
            }

            if (next < 0 || next >= _entries.Count)
            {
                if (position < 0 || position >= _entries.Count)
                {
                    position = Math.Clamp(position, 0, _entries.Count - 1);
                    while (_entries[position].IsHeader)
                    {
                        position -= step;
                    }
                }

                break;
            }

            position = next;
        }

        if (_entries[position].Key is { } target)
        {
            Navigation.SelectThread(target);
        }
    }

    /// <summary>
    /// The source has new data (a conversation arrived): shows it. The list is edited in place by stable id: rows that did not
    /// change keep their entry and view model, the open conversation stays open and the view keeps its scroll position.
    /// </summary>
    public void Refresh()
    {
        LoadRows();
        DropMissingSelection();
        BuildRail();
        BuildSidebar();
        BuildList(incremental: true);
        BuildReader();
    }

    public void SetFilter(ListFilter filter)
    {
        if (filter == _filter)
        {
            return;
        }

        _filter = filter;
        Raise(nameof(Filter));
        _shownFilter = filter;
        LoadRows();
        DropMissingSelection();
        BuildList(incremental: false);
        BuildReader();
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
    /// focus); a new scope or mailbox rebuilds everything.
    /// </summary>
    private void OnNavigationChanged()
    {
        if (_rebuilding)
        {
            return; // Rebuild is dropping a hidden conversation itself and builds everything right after.
        }

        if (Navigation.Scope == _shownScope && Navigation.Mailbox == _shownMailbox && _filter == _shownFilter)
        {
            BuildReader();
        }
        else
        {
            Rebuild();
        }
    }

    private void Rebuild()
    {
        (_shownScope, _shownMailbox, _shownFilter) = (Navigation.Scope, Navigation.Mailbox, _filter);
        LoadRows();
        DropMissingSelection();
        BuildRail();
        BuildSidebar();
        BuildList(incremental: false);
        BuildReader();
    }

    private void LoadRows()
    {
        _accountList = _source.Accounts();
        _rows = [.. _source.Threads(new ThreadQuery(Navigation.Scope, Navigation.Mailbox, _filter, _sort))];
    }

    /// <summary>
    /// A remembered conversation that is no longer in the list is dropped (the route is saved by the state). The Changed event
    /// that raises is ignored: the build that follows covers it.
    /// </summary>
    private void DropMissingSelection()
    {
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
    }

    private int PositionOf(ThreadKey key)
    {
        var count = _entries.Count;
        if (count == 0)
        {
            return -1;
        }

        // Selection moves one row at a time, so the last position found is almost always next to the next one.
        var hint = Math.Clamp(_selectedPosition, 0, count - 1);
        for (var distance = 0; distance < count; distance++)
        {
            var after = hint + distance;
            if (after < count && _entries[after].Key == key)
            {
                return _selectedPosition = after;
            }

            var before = hint - distance;
            if (distance > 0 && before >= 0 && _entries[before].Key == key)
            {
                return _selectedPosition = before;
            }

            if (after >= count && before < 0)
            {
                break;
            }
        }

        return -1;
    }

    /// <summary>Marks the entry of the open conversation (and unmarks the previous one) without touching any other row.</summary>
    private void SyncSelectedEntry()
    {
        var position = Navigation.SelectedThread is { } key ? PositionOf(key) : -1;
        var next = position >= 0 ? _entries[position] : null;
        if (ReferenceEquals(next, _selectedEntry))
        {
            return;
        }

        if (_selectedEntry is { HasViewModel: true } old)
        {
            old.Thread!.IsSelected = false;
        }

        _selectedEntry = next;
        if (next is not null)
        {
            next.Thread!.IsSelected = true;
        }
    }

    private void BuildRail()
    {
        var scope = Navigation.Scope;
        Accounts = [.. _accountList.Select((account, index) => new AccountItemViewModel(account, _tintOf(account.Id), index + 1)
        {
            IsActive = scope.Account == account.Id,
        })];
        var byId = _accountList.ToDictionary(account => account.Id);
        Views =
        [
            .. _viewStore.Views.Select(view =>
            {
                var members = view.AccountIds.Where(byId.ContainsKey).ToList();
                return new ViewItemViewModel(
                    view,
                    [.. members.Select(id => byId[id].Name)],
                    [.. members.Select(id => TintKeys.For(_tintOf(id)))],
                    AccountViewRules.Unread(view, _accountList.Select(account => (account.Id, account.Unread))))
                {
                    IsActive = scope.View == view.Id,
                };
            }),
        ];
        Raise(nameof(HasViews));
        Raise(nameof(CanAddView));
        Raise(nameof(AddViewDisabledReason));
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
            : scope.IsView
                ? (ViewName(scope), $"{_accountList.Count(account => scope.Includes(account.Id))} accounts")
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
            foreach (var account in _accountList.Where(account => scope.Includes(account.Id)))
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
        if (item.Mailbox.ShowsPerAccountCounts() && scope.Account is null)
        {
            tinted =
            [
                .. item.Counts
                    .Where(count => scope.Includes(count.Account) && Counts.Capped(count.Count) is not null)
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

    private string ViewName(AccountScope scope) => _viewStore.Views.FirstOrDefault(view => view.Id == scope.View)?.Name ?? "View";

    private string LabelName(AccountId account, string labelId) =>
        _source.Labels(account).FirstOrDefault(label => label.Id == labelId)?.Name ?? "Label";

    private void BuildList(bool incremental)
    {
        var scope = Navigation.Scope;
        ListTitle = Navigation.Mailbox switch
        {
            MailboxSelection.SystemBox { Mailbox: SystemMailbox.Inbox } when scope.IsAll => "Unified Inbox",
            MailboxSelection.SystemBox { Mailbox: SystemMailbox.Inbox } when scope.IsView => ViewName(scope),
            MailboxSelection.SystemBox box => box.Mailbox.Title(),
            MailboxSelection.LabelBox label => LabelName(label.Account, label.LabelId),
            _ => string.Empty,
        };
        var unread = _rows.Count(row => row.IsUnread);
        ListSubtitle = unread > 0 ? $"{unread} unread" : string.Empty;
        SearchPlaceholder = scope.Account is { } id
            ? $"Search {_accountList.FirstOrDefault(a => a.Id == id)?.Name ?? "mail"}"
            : scope.IsView ? $"Search {ViewName(scope)}" : "Search all mail";
        FooterText = _rows.Count == 0 ? string.Empty : $"Showing {_rows.Count} threads";

        var fresh = BuildEntries(incremental);
        if (incremental && _entries.Count > 0)
        {
            EntriesUpdating?.Invoke(this, EventArgs.Empty);
            ApplyDifference(fresh);
        }
        else
        {
            _entries = new EntryList(fresh);
            _selectedEntry = null;
            _selectedPosition = -1;
        }

        Raise(nameof(Entries));
        Raise(nameof(Filter));
        Raise(nameof(SortText));
    }

    private List<ThreadListEntry> BuildEntries(bool reuse)
    {
        Dictionary<ThreadKey, ThreadListEntry>? known = null;
        Dictionary<string, ThreadListEntry>? knownTitles = null;
        if (reuse)
        {
            known = new Dictionary<ThreadKey, ThreadListEntry>(_entries.Count);
            knownTitles = [];
            foreach (var entry in _entries)
            {
                if (entry.Key is { } key)
                {
                    known[key] = entry;
                }
                else
                {
                    knownTitles[entry.Title] = entry;
                }
            }
        }

        var entries = new List<ThreadListEntry>(_rows.Count + 4);
        foreach (var section in ThreadGrouper.Sections(_rows, _source.Now, _zone, _sort == ListSort.Newest))
        {
            entries.Add(knownTitles is not null && knownTitles.TryGetValue(section.Title, out var header) ? header : ThreadListEntry.Header(section.Title));
            foreach (var row in section.Rows)
            {
                entries.Add(known is not null && known.TryGetValue(row.Key, out var old) && (ReferenceEquals(old.Row, row) || old.Row == row)
                    ? old
                    : ThreadListEntry.ForRow(row, _makeRow));
            }
        }

        return entries;
    }

    /// <summary>
    /// Edits the list into <paramref name="fresh"/> with the fewest insertions and removals (entries are compared by instance:
    /// unchanged rows were reused). A change that touches too many rows is a reset instead.
    /// </summary>
    private void ApplyDifference(List<ThreadListEntry> fresh)
    {
        const int MaxEdits = 400;
        var current = _entries.ToArray();
        var oldSet = new HashSet<ThreadListEntry>(current, ReferenceEqualityComparer.Instance);
        var newSet = new HashSet<ThreadListEntry>(fresh, ReferenceEqualityComparer.Instance);
        var placed = new HashSet<ThreadListEntry>(ReferenceEqualityComparer.Instance);
        var edits = new List<(bool Insert, int Index, ThreadListEntry Entry)>();
        int i = 0, j = 0;
        while (j < fresh.Count && edits.Count <= MaxEdits)
        {
            var wanted = fresh[j];
            if (i < current.Length)
            {
                var existing = current[i];
                if (ReferenceEquals(existing, wanted))
                {
                    i++;
                    j++;
                    continue;
                }

                if (!newSet.Contains(existing) || placed.Contains(existing))
                {
                    edits.Add((false, j, existing));
                    i++;
                    continue;
                }
            }

            if (oldSet.Contains(wanted))
            {
                placed.Add(wanted);
            }

            edits.Add((true, j, wanted));
            j++;
        }

        for (var tail = current.Length - i; j >= fresh.Count && tail > 0 && edits.Count <= MaxEdits; tail--)
        {
            edits.Add((false, fresh.Count, current[i++]));
        }

        if (edits.Count > MaxEdits)
        {
            _entries.ReplaceAll(fresh);
            return;
        }

        foreach (var (insert, index, entry) in edits)
        {
            if (insert)
            {
                _entries.Insert(index, entry);
            }
            else
            {
                _entries.RemoveAt(index);
            }
        }
    }

    private ThreadRowViewModel RowOf(ThreadRow row)
    {
        var (text, icon) = TimeOf(row);
        return new ThreadRowViewModel(row, TintKeys.For(_tintOf(row.Key.Account)), text, icon, row.Key == Navigation.SelectedThread);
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
        SyncSelectedEntry();
        SelectedThread = _selectedEntry?.Thread;
        Raise(nameof(HasNoSelection));
        var total = _rows.Count;
        var position = _selectedEntry is not null ? _selectedPosition : -1;
        var index = -1;
        if (position >= 0)
        {
            var titles = 0;
            for (var at = 0; at < position; at++)
            {
                if (_entries[at].IsHeader)
                {
                    titles++;
                }
            }

            index = position - titles;
        }

        PositionText = total == 0 ? string.Empty : index >= 0 ? $"{index + 1} of {total}" : $"{total} threads";
    }
}
