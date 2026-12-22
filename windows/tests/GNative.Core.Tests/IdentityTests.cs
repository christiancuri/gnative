using GNative.Core.Mail;

namespace GNative.Core.Tests;

public class IdentityTests
{
    private static readonly AccountId A = new("a");
    private static readonly AccountId B = new("b");

    [Fact]
    public void ThreadKeysCompareByAccountAndThreadId()
    {
        Assert.Equal(new ThreadKey(A, "t1"), new ThreadKey(new AccountId("a"), "t1"));
        Assert.NotEqual(new ThreadKey(A, "t1"), new ThreadKey(B, "t1"));
        Assert.NotEqual(new ThreadKey(A, "t1"), new ThreadKey(A, "t2"));
    }

    [Fact]
    public void AllScopeIncludesEveryAccount()
    {
        Assert.True(AccountScope.All.IsAll);
        Assert.True(AccountScope.All.Includes(A));
        Assert.True(AccountScope.All.Includes(B));
    }

    [Fact]
    public void SingleScopeIncludesOnlyItsAccount()
    {
        var scope = AccountScope.ForAccount(A);
        Assert.False(scope.IsAll);
        Assert.True(scope.Includes(A));
        Assert.False(scope.Includes(B));
        Assert.NotEqual(AccountScope.All, scope);
    }

    [Fact]
    public void MailboxSelectionsAreValueEqual()
    {
        Assert.Equal(MailboxSelection.Inbox, MailboxSelection.System(SystemMailbox.Inbox));
        Assert.Equal(MailboxSelection.Label(A, "x"), MailboxSelection.Label(A, "x"));
        Assert.NotEqual(MailboxSelection.Label(A, "x"), MailboxSelection.Label(B, "x"));
        Assert.NotEqual(MailboxSelection.Inbox, MailboxSelection.Label(A, "x"));
    }

    [Fact]
    public void SystemMailboxesKeepTheSidebarOrderAndTitles()
    {
        Assert.Equal(
            ["Inbox", "Starred", "Snoozed", "Sent", "Drafts", "All Mail", "Spam", "Trash"],
            SystemMailboxInfo.All.Select(box => box.Title()));
        Assert.True(SystemMailbox.Inbox.ShowsPerAccountCounts());
        Assert.True(SystemMailbox.Drafts.ShowsPerAccountCounts());
        Assert.False(SystemMailbox.Spam.ShowsPerAccountCounts());
    }
}
