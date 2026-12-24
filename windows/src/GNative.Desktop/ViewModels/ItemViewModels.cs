using GNative.Core.Mail;
using GNative.Desktop.Design;
using GNative.Desktop.Mail;

namespace GNative.Desktop.ViewModels;

/// <summary>Resource keys of the account colours (<c>GN.Tint.Tomato</c>): the app registers one brush per palette colour and theme.</summary>
public static class TintKeys
{
    public const string Prefix = "GN.Tint.";

    public static string For(AccountTint tint) => Prefix + (AccountPalette.NameOf(tint) ?? AccountPalette.Entries[0].Name);
}

/// <summary>One account of the rail.</summary>
public sealed class AccountItemViewModel : ObservableObject
{
    private bool _isActive;

    public AccountItemViewModel(RailAccount account, AccountTint tint, int index)
    {
        Account = account;
        Tint = tint;
        TintKey = TintKeys.For(tint);
        Index = index;
    }

    public RailAccount Account { get; }

    public AccountTint Tint { get; }

    public string TintKey { get; }

    /// <summary>Position in the rail, 1 based (the Ctrl+number shortcut).</summary>
    public int Index { get; }

    public string Name => Account.Name;

    public string Email => Account.Email;

    public string Initial => Account.Initial;

    public string? UnreadText => Counts.Capped(Account.Unread);

    public bool IsActive
    {
        get => _isActive;
        set => Set(ref _isActive, value);
    }

    public string AutomationName =>
        UnreadText is { } text ? $"{Account.Name}, {text} unread" : Account.Name;

    public string ToolTip => Index < 10 ? $"{Account.Name} ({Account.Email}), Ctrl+{Index}" : $"{Account.Name} ({Account.Email})";
}

/// <summary>One saved view of the rail: the view's letter inside a ring cut into one arc per member.</summary>
public sealed class ViewItemViewModel : ObservableObject
{
    private bool _isActive;

    public ViewItemViewModel(AccountView view, IReadOnlyList<string> memberNames, IReadOnlyList<string> tintKeys, int unread)
    {
        View = view;
        MemberNames = memberNames;
        TintKeys = tintKeys;
        UnreadText = Counts.Capped(unread);
    }

    public AccountView View { get; }

    public string Name => View.Name;

    public string Initial => View.Initial;

    public IReadOnlyList<string> MemberNames { get; }

    /// <summary>Tints of the members, in rail order (one arc each).</summary>
    public IReadOnlyList<string> TintKeys { get; }

    /// <summary>The sum of the members' inbox unread counts, the number their own circles show.</summary>
    public string? UnreadText { get; }

    public bool IsActive
    {
        get => _isActive;
        set => Set(ref _isActive, value);
    }

    public string AutomationName => UnreadText is { } text ? $"View {View.Name}, {text} unread" : $"View {View.Name}";

    public string ToolTip => $"{View.Name}: {string.Join(", ", MemberNames)}";
}

/// <summary>The "all accounts" entry pinned on top of the rail.</summary>
public sealed class AllAccountsItemViewModel : ObservableObject
{
    private bool _isActive;

    public AllAccountsItemViewModel(IReadOnlyList<string> tintKeys, int unread)
    {
        TintKeys = tintKeys;
        UnreadText = Counts.Capped(unread);
    }

    /// <summary>Tints of the first three accounts (the three interlaced rings).</summary>
    public IReadOnlyList<string> TintKeys { get; }

    public string? UnreadText { get; }

    public bool IsActive
    {
        get => _isActive;
        set => Set(ref _isActive, value);
    }

    public string AutomationName => UnreadText is { } text ? $"All accounts, {text} unread" : "All accounts";
}

public enum SidebarItemKind
{
    SectionTitle,
    Mailbox,
    Label,
    AccountGroup,
}

/// <summary>Which glyph a system mailbox wears.</summary>
public enum SidebarGlyph
{
    None,
    Inbox,
    Starred,
    Snoozed,
    Sent,
    Drafts,
    AllMail,
    Spam,
    Trash,
}

public sealed record TintedCount(string Text, string TintKey);

/// <summary>One line of the sidebar: a section title, a mailbox, a label or an account group.</summary>
public sealed class SidebarItemViewModel
{
    public SidebarItemKind Kind { get; init; }

    public string Title { get; init; } = string.Empty;

    public SidebarGlyph Glyph { get; init; }

    public bool IsSelected { get; init; }

    /// <summary>A section title that starts a new block (extra space above).</summary>
    public bool SpaceBefore { get; init; }

    /// <summary>Indent step of a nested label.</summary>
    public int Depth { get; init; }

    public string? ColorHex { get; init; }

    /// <summary>Plain count in text-3, or null.</summary>
    public string? CountText { get; init; }

    /// <summary>Per-account counts in each account's colour (the "all accounts" scope).</summary>
    public IReadOnlyList<TintedCount> TintedCounts { get; init; } = [];

    /// <summary>Colour dot of the account (favourites and account groups).</summary>
    public string? AccountTintKey { get; init; }

    public bool? IsExpanded { get; init; }

    public MailboxSelection? Mailbox { get; init; }

    public AccountId? Account { get; init; }

    public string AutomationName { get; init; } = string.Empty;

    public bool IsTitle => Kind == SidebarItemKind.SectionTitle;

    public bool IsMailbox => Kind == SidebarItemKind.Mailbox;

    public bool IsLabel => Kind == SidebarItemKind.Label;

    public bool IsGroup => Kind == SidebarItemKind.AccountGroup;

    public bool IsClickable => !IsTitle;

    public bool HasTintedCounts => TintedCounts.Count > 0;

    public bool HasCount => CountText is not null;

    public bool HasAccountDot => AccountTintKey is not null && !IsGroup;

    public bool IsExpandedGroup => IsExpanded == true;

    public bool IsCollapsedGroup => IsGroup && IsExpanded == false;

    /// <summary>Left padding of the row: labels sit under their account, nested labels one step further in.</summary>
    public double IndentLeft => IsLabel ? (Depth * 16) + 20 : 10;
}

/// <summary>The small icon in front of a row's time.</summary>
public enum TimeIcon
{
    None,
    Snoozed,
    Scheduled,
}

/// <summary>One conversation row.</summary>
public sealed class ThreadRowViewModel : ObservableObject
{
    private bool _isSelected;

    public ThreadRowViewModel(ThreadRow row, string tintKey, string timeText, TimeIcon timeIcon, bool isSelected)
    {
        Row = row;
        TintKey = tintKey;
        TimeText = timeText;
        TimeIcon = timeIcon;
        _isSelected = isSelected;
    }

    public TimeIcon TimeIcon { get; }

    public ThreadRow Row { get; }

    public ThreadKey Key => Row.Key;

    public string TintKey { get; }

    public string TimeText { get; }

    public bool IsSelected
    {
        get => _isSelected;
        set => Set(ref _isSelected, value);
    }

    public string AutomationName
    {
        get
        {
            var state = Row.IsUnread ? "unread, " : string.Empty;
            return $"{state}{Row.SenderName}, {Row.Subject}";
        }
    }
}

/// <summary>
/// A section title or a conversation row of the flat list. A row's view model is created the first time something asks for it
/// (the list realizes a few dozen rows, not all of them), so a 50,000-row list costs 50,000 small entries and no more.
/// </summary>
public sealed class ThreadListEntry
{
    private readonly string _title;
    private readonly ThreadRow? _row;
    private Func<ThreadRow, ThreadRowViewModel>? _factory;
    private ThreadRowViewModel? _thread;

    private ThreadListEntry(string title, ThreadRow? row, Func<ThreadRow, ThreadRowViewModel>? factory, ThreadRowViewModel? thread)
    {
        _title = title;
        _row = row;
        _factory = factory;
        _thread = thread;
    }

    public static ThreadListEntry Header(string title) => new(title, null, null, null);

    public static ThreadListEntry ForThread(ThreadRowViewModel thread)
    {
        ArgumentNullException.ThrowIfNull(thread);
        return new(string.Empty, thread.Row, null, thread);
    }

    /// <summary>A row whose view model is made by <paramref name="factory"/> on first use.</summary>
    public static ThreadListEntry ForRow(ThreadRow row, Func<ThreadRow, ThreadRowViewModel> factory) => new(string.Empty, row, factory, null);

    public string Title => _title;

    /// <summary>The conversation's data, without creating its view model.</summary>
    public ThreadRow? Row => _row;

    /// <summary>Stable id of the conversation, or null for a title.</summary>
    public ThreadKey? Key => _row?.Key;

    public ThreadRowViewModel? Thread
    {
        get
        {
            if (_thread is null && _row is not null && _factory is not null)
            {
                _thread = _factory(_row);
                _factory = null;
            }

            return _thread;
        }
    }

    /// <summary>True once something asked for the view model (a realized row, a selection).</summary>
    public bool HasViewModel => _thread is not null;

    public bool IsHeader => _row is null;

    public bool IsThread => _row is not null;

    public double Height => IsHeader ? GnSize.GroupTitleHeight : GnSize.ThreadRowHeight;

    public string AutomationName => IsHeader ? Title : Thread!.AutomationName;
}
