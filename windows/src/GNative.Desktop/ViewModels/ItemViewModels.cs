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

/// <summary>A section title or a conversation row of the flat list.</summary>
public sealed class ThreadListEntry
{
    private ThreadListEntry(string? title, ThreadRowViewModel? thread)
    {
        Title = title ?? string.Empty;
        Thread = thread;
    }

    public static ThreadListEntry Header(string title) => new(title, null);

    public static ThreadListEntry ForThread(ThreadRowViewModel thread) => new(null, thread);

    public string Title { get; }

    public ThreadRowViewModel? Thread { get; }

    public bool IsHeader => Thread is null;

    public bool IsThread => Thread is not null;

    public double Height => IsHeader ? GnSize.GroupTitleHeight : GnSize.ThreadRowHeight;

    public string AutomationName => IsHeader ? Title : Thread!.AutomationName;
}
