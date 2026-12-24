using GNative.Core.Mail;

namespace GNative.Desktop.Navigation;

/// <summary>Where the user was in one rail entry: the mailbox and the open conversation.</summary>
public sealed record Route(MailboxSelection Mailbox, ThreadKey? Thread)
{
    public static Route Default { get; } = new(MailboxSelection.Inbox, null);
}

/// <summary>
/// Navigation state of the main window: scope, mailbox and selected thread, all by stable id (account id plus mailbox
/// plus thread id). Each rail entry remembers its own route (MainWindowModel+Routes.swift). Changing something in one
/// account only writes that entry's route, so it never touches another account's remembered selection.
/// </summary>
public sealed class NavigationState
{
    private readonly Dictionary<AccountScope, Route> _routes = [];
    private readonly HashSet<AccountId> _accounts;

    public NavigationState(IEnumerable<AccountId> accounts)
    {
        ArgumentNullException.ThrowIfNull(accounts);
        AccountIds = [.. accounts];
        _accounts = [.. AccountIds];
        Scope = AccountScope.All;
        Mailbox = MailboxSelection.Inbox;
    }

    /// <summary>Raised after the scope, the mailbox or the selected thread changed.</summary>
    public event EventHandler? Changed;

    /// <summary>Every account of the window, in rail order.</summary>
    public IReadOnlyList<AccountId> AccountIds { get; private set; }

    public AccountScope Scope { get; private set; }

    public MailboxSelection Mailbox { get; private set; }

    public ThreadKey? SelectedThread { get; private set; }

    /// <summary>What the given rail entry remembers (the first visit is the inbox with nothing open).</summary>
    public Route RouteOf(AccountScope scope) => _routes.GetValueOrDefault(scope, Route.Default);

    /// <summary>Switches rail entries; returns to the place that entry was left. Returns false when nothing changed.</summary>
    public bool SelectScope(AccountScope scope)
    {
        if (scope == Scope
            || (scope.Account is { } account && !_accounts.Contains(account))
            || (scope.IsView && (scope.Members.Count == 0 || !scope.Members.All(_accounts.Contains))))
        {
            return false;
        }

        Save();
        var route = RouteOf(scope);
        Scope = scope;
        Mailbox = route.Mailbox;
        SelectedThread = route.Thread;
        Changed?.Invoke(this, EventArgs.Empty);
        return true;
    }

    /// <summary>Opens a mailbox of the current scope and clears the open conversation. A label of an account outside the scope is refused.</summary>
    public bool SelectMailbox(MailboxSelection mailbox)
    {
        ArgumentNullException.ThrowIfNull(mailbox);
        if (mailbox is MailboxSelection.LabelBox label && !Scope.Includes(label.Account))
        {
            return false;
        }

        if (mailbox == Mailbox)
        {
            return false;
        }

        Mailbox = mailbox;
        SelectedThread = null;
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
        return true;
    }

    /// <summary>Opens a conversation by key. A thread of an account outside the current scope is refused.</summary>
    public bool SelectThread(ThreadKey key)
    {
        if (!Scope.Includes(key.Account) || SelectedThread == key)
        {
            return false;
        }

        SelectedThread = key;
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
        return true;
    }

    public void ClearSelection()
    {
        if (SelectedThread is null)
        {
            return;
        }

        SelectedThread = null;
        Save();
        Changed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>The account was removed: forget its route; if it was on screen, go back to all accounts.</summary>
    public void RemoveAccount(AccountId account)
    {
        _accounts.Remove(account);
        AccountIds = [.. AccountIds.Where(id => id != account)];
        _routes.Remove(AccountScope.ForAccount(account));
        if (Scope.Account == account)
        {
            var route = RouteOf(AccountScope.All);
            Scope = AccountScope.All;
            Mailbox = route.Mailbox;
            SelectedThread = route.Thread;
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }

    /// <summary>
    /// A view was edited: when it is on screen it takes its new members (same id, same remembered route). The caller refreshes the
    /// list. A scope with other members than the stored one is the same rail entry.
    /// </summary>
    public void RefreshView(AccountView view)
    {
        ArgumentNullException.ThrowIfNull(view);
        if (Scope.View == view.Id)
        {
            Scope = AccountScope.ForView(view);
        }
    }

    /// <summary>The view was deleted: forget its route; if it was on screen, go to the single remaining account or to all accounts.</summary>
    public void RemoveView(AccountViewId view)
    {
        foreach (var key in _routes.Keys.Where(scope => scope.View == view).ToList())
        {
            _routes.Remove(key);
        }

        if (Scope.View == view)
        {
            var scope = AccountViewRules.FallbackScope(AccountIds);
            var route = RouteOf(scope);
            Scope = scope;
            Mailbox = route.Mailbox;
            SelectedThread = route.Thread;
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }

    private void Save() => _routes[Scope] = new Route(Mailbox, SelectedThread);
}
