using GNative.Core.Mail;
using GNative.Desktop.Navigation;

namespace GNative.Desktop.Tests;

public class NavigationTests
{
    private static readonly AccountId A = new("a");
    private static readonly AccountId B = new("b");
    private static readonly AccountId C = new("c");

    private static NavigationState Make() => new([A, B, C]);

    [Fact]
    public void StartsOnTheUnifiedInboxWithNothingOpen()
    {
        var state = Make();
        Assert.True(state.Scope.IsAll);
        Assert.Equal(MailboxSelection.Inbox, state.Mailbox);
        Assert.Null(state.SelectedThread);
    }

    [Fact]
    public void SelectingAThreadOfAnotherAccountIsRefused()
    {
        var state = Make();
        state.SelectScope(AccountScope.ForAccount(A));
        Assert.False(state.SelectThread(new ThreadKey(B, "t")));
        Assert.Null(state.SelectedThread);
        Assert.True(state.SelectThread(new ThreadKey(A, "t")));
        Assert.Equal(new ThreadKey(A, "t"), state.SelectedThread);
    }

    [Fact]
    public void EachRailEntryRemembersItsOwnSelection()
    {
        var state = Make();
        var a1 = new ThreadKey(A, "a1");
        var b1 = new ThreadKey(B, "b1");
        var b2 = new ThreadKey(B, "b2");

        state.SelectScope(AccountScope.ForAccount(A));
        state.SelectThread(a1);
        state.SelectScope(AccountScope.ForAccount(B));
        Assert.Null(state.SelectedThread); // first visit: nothing open
        state.SelectThread(b1);
        state.SelectThread(b2);

        // Working in B never touched A's remembered selection.
        Assert.Equal(a1, state.RouteOf(AccountScope.ForAccount(A)).Thread);
        state.SelectScope(AccountScope.ForAccount(A));
        Assert.Equal(a1, state.SelectedThread);
        state.SelectScope(AccountScope.ForAccount(B));
        Assert.Equal(b2, state.SelectedThread);
    }

    [Fact]
    public void EachRailEntryRemembersItsOwnMailbox()
    {
        var state = Make();
        state.SelectScope(AccountScope.ForAccount(A));
        state.SelectMailbox(MailboxSelection.System(SystemMailbox.Sent));
        state.SelectScope(AccountScope.ForAccount(B));
        Assert.Equal(MailboxSelection.Inbox, state.Mailbox);
        state.SelectMailbox(MailboxSelection.Label(B, "x"));
        state.SelectScope(AccountScope.ForAccount(A));
        Assert.Equal(MailboxSelection.System(SystemMailbox.Sent), state.Mailbox);
        state.SelectScope(AccountScope.All);
        Assert.Equal(MailboxSelection.Inbox, state.Mailbox);
    }

    [Fact]
    public void ChangingTheMailboxClosesTheConversation()
    {
        var state = Make();
        state.SelectThread(new ThreadKey(A, "t"));
        state.SelectMailbox(MailboxSelection.System(SystemMailbox.Starred));
        Assert.Null(state.SelectedThread);
        Assert.Null(state.RouteOf(AccountScope.All).Thread);
    }

    [Fact]
    public void ALabelOfAnotherAccountCannotBeOpened()
    {
        var state = Make();
        state.SelectScope(AccountScope.ForAccount(A));
        Assert.False(state.SelectMailbox(MailboxSelection.Label(B, "x")));
        Assert.Equal(MailboxSelection.Inbox, state.Mailbox);
        // In the unified scope every account's labels are reachable.
        state.SelectScope(AccountScope.All);
        Assert.True(state.SelectMailbox(MailboxSelection.Label(B, "x")));
    }

    [Fact]
    public void UnknownAccountsAreNotSelectable()
    {
        var state = Make();
        Assert.False(state.SelectScope(AccountScope.ForAccount(new AccountId("ghost"))));
        Assert.True(state.Scope.IsAll);
    }

    [Fact]
    public void ReselectingTheSameThingDoesNotRaiseChanged()
    {
        var state = Make();
        var raised = 0;
        state.Changed += (_, _) => raised++;
        Assert.False(state.SelectScope(AccountScope.All));
        Assert.False(state.SelectMailbox(MailboxSelection.Inbox));
        state.SelectThread(new ThreadKey(A, "t"));
        Assert.False(state.SelectThread(new ThreadKey(A, "t")));
        Assert.Equal(1, raised);
    }

    [Fact]
    public void RemovingTheAccountOnScreenFallsBackToAllAccounts()
    {
        var state = Make();
        state.SelectThread(new ThreadKey(C, "c1"));
        state.SelectScope(AccountScope.ForAccount(B));
        state.SelectThread(new ThreadKey(B, "b1"));
        state.RemoveAccount(B);
        Assert.True(state.Scope.IsAll);
        Assert.Equal(new ThreadKey(C, "c1"), state.SelectedThread);
        Assert.Equal([A, C], state.AccountIds);
        Assert.False(state.SelectScope(AccountScope.ForAccount(B)));
    }

    [Fact]
    public void ClearingTheSelectionIsRemembered()
    {
        var state = Make();
        state.SelectScope(AccountScope.ForAccount(A));
        state.SelectThread(new ThreadKey(A, "t"));
        state.ClearSelection();
        state.SelectScope(AccountScope.All);
        state.SelectScope(AccountScope.ForAccount(A));
        Assert.Null(state.SelectedThread);
    }
}
