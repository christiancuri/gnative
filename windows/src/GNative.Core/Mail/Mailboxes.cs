namespace GNative.Core.Mail;

/// <summary>The Gmail system mailboxes the sidebar lists, in sidebar order.</summary>
public enum SystemMailbox
{
    Inbox,
    Starred,
    Snoozed,
    Sent,
    Drafts,
    AllMail,
    Spam,
    Trash,
}

public static class SystemMailboxInfo
{
    public static IReadOnlyList<SystemMailbox> All { get; } = Enum.GetValues<SystemMailbox>();

    public static string Title(this SystemMailbox mailbox) => mailbox switch
    {
        SystemMailbox.Inbox => "Inbox",
        SystemMailbox.Starred => "Starred",
        SystemMailbox.Snoozed => "Snoozed",
        SystemMailbox.Sent => "Sent",
        SystemMailbox.Drafts => "Drafts",
        SystemMailbox.AllMail => "All Mail",
        SystemMailbox.Spam => "Spam",
        SystemMailbox.Trash => "Trash",
        _ => throw new ArgumentOutOfRangeException(nameof(mailbox)),
    };

    /// <summary>Mailboxes whose counts show per account, in the account colour, in the "all accounts" scope.</summary>
    public static bool ShowsPerAccountCounts(this SystemMailbox mailbox) =>
        mailbox is SystemMailbox.Inbox or SystemMailbox.Drafts;
}

/// <summary>A system mailbox or one account's label.</summary>
public abstract record MailboxSelection
{
    private MailboxSelection()
    {
    }

    public static MailboxSelection Inbox { get; } = new SystemBox(SystemMailbox.Inbox);

    public static MailboxSelection System(SystemMailbox mailbox) => new SystemBox(mailbox);

    public static MailboxSelection Label(AccountId account, string labelId) => new LabelBox(account, labelId);

    public sealed record SystemBox(SystemMailbox Mailbox) : MailboxSelection;

    public sealed record LabelBox(AccountId Account, string LabelId) : MailboxSelection;
}

/// <summary>
/// Which accounts the main window shows: all of them, one, or the members of a saved view. A view scope is identified by the
/// view's id (so its remembered route survives an edit of its members); the members it carries answer <see cref="Includes"/>.
/// </summary>
public readonly record struct AccountScope
{
    private readonly AccountId[]? _members;

    private AccountScope(AccountId? account, AccountViewId? view, AccountId[]? members)
    {
        Account = account;
        View = view;
        _members = members;
    }

    public static AccountScope All { get; } = new(null, null, null);

    public AccountId? Account { get; }

    /// <summary>The view on screen, or null.</summary>
    public AccountViewId? View { get; }

    /// <summary>The members of the view; empty for "all accounts" and for one account.</summary>
    public IReadOnlyList<AccountId> Members => _members ?? [];

    public bool IsAll => Account is null && View is null;

    public bool IsView => View is not null;

    public static AccountScope ForAccount(AccountId account) => new(account, null, null);

    public static AccountScope ForView(AccountView view)
    {
        ArgumentNullException.ThrowIfNull(view);
        return new(null, view.Id, [.. view.AccountIds]);
    }

    public bool Includes(AccountId account) =>
        View is not null ? Members.Contains(account) : Account is not { } selected || selected == account;

    /// <summary>Two scopes are the same entry of the rail when they name the same account or the same view (not the same members).</summary>
    public bool Equals(AccountScope other) => Account == other.Account && View == other.View;

    public override int GetHashCode() => HashCode.Combine(Account, View);
}
