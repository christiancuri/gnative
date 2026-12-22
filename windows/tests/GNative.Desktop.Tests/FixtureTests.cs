using GNative.Core.Mail;
using GNative.Desktop.Design;
using GNative.Desktop.Mail;

namespace GNative.Desktop.Tests;

public class FixtureTests
{
    private static readonly FixtureMailSource Source = new();

    private static IReadOnlyList<ThreadRow> Query(AccountScope scope, MailboxSelection mailbox, ListFilter filter = ListFilter.All) =>
        Source.Threads(new ThreadQuery(scope, mailbox, filter));

    [Fact]
    public void ThreeFictitiousAccounts()
    {
        var accounts = Source.Accounts();
        Assert.Equal(["Personal", "Nodo", "Atelier"], accounts.Select(account => account.Name));
        Assert.All(accounts, account => Assert.EndsWith(".example", account.Email, StringComparison.Ordinal));
        Assert.Equal([2, 3, 1], accounts.Select(account => account.Unread));
    }

    [Fact]
    public void EveryAccountHasADistinctPaletteTint()
    {
        var tints = Source.Accounts().Select(account => FixtureMailSource.TintOf(account.Id)).ToList();
        Assert.Equal(3, tints.Distinct().Count());
        Assert.All(tints, tint => Assert.NotNull(AccountPalette.NameOf(tint)));
    }

    [Fact]
    public void UnifiedInboxMergesTheThreeAccountsNewestFirst()
    {
        var rows = Query(AccountScope.All, MailboxSelection.Inbox);
        Assert.Equal(19, rows.Count);
        Assert.Equal(3, rows.Select(row => row.Key.Account).Distinct().Count());
        // The pinned incident review leads; the rest is newest first.
        Assert.Equal("n-incident", rows[0].Key.ThreadId);
        var rest = rows.Skip(1).ToList();
        Assert.Equal(rest.Select(row => row.Date), rest.Select(row => row.Date).OrderByDescending(date => date));
    }

    [Fact]
    public void AnAccountScopeOnlyShowsItsOwnThreads()
    {
        foreach (var account in Source.Accounts())
        {
            var rows = Query(AccountScope.ForAccount(account.Id), MailboxSelection.Inbox);
            Assert.NotEmpty(rows);
            Assert.All(rows, row => Assert.Equal(account.Id, row.Key.Account));
        }
    }

    [Fact]
    public void FiltersNarrowTheList()
    {
        var all = Query(AccountScope.All, MailboxSelection.Inbox);
        var unread = Query(AccountScope.All, MailboxSelection.Inbox, ListFilter.Unread);
        Assert.Equal(6, unread.Count);
        Assert.All(unread, row => Assert.True(row.IsUnread));
        Assert.All(Query(AccountScope.All, MailboxSelection.Inbox, ListFilter.HasFiles), row => Assert.True(row.HasAttachment));
        Assert.All(Query(AccountScope.All, MailboxSelection.Inbox, ListFilter.Starred), row => Assert.True(row.IsStarred));
        Assert.True(unread.Count < all.Count);
    }

    [Fact]
    public void SystemMailboxesHoldTheirThreads()
    {
        Assert.Equal(["n-incident"], Query(AccountScope.All, MailboxSelection.System(SystemMailbox.Starred)).Select(row => row.Key.ThreadId));
        Assert.Equal(["p-docs"], Query(AccountScope.All, MailboxSelection.System(SystemMailbox.Snoozed)).Select(row => row.Key.ThreadId));
        Assert.Equal(["a-draft"], Query(AccountScope.All, MailboxSelection.System(SystemMailbox.Drafts)).Select(row => row.Key.ThreadId));
        Assert.Equal(2, Query(AccountScope.All, MailboxSelection.System(SystemMailbox.Spam)).Count);
    }

    [Fact]
    public void AllMailLeavesOutSpamAndTrash()
    {
        var rows = Query(AccountScope.All, MailboxSelection.System(SystemMailbox.AllMail));
        Assert.DoesNotContain(rows, row => row.Key.ThreadId.EndsWith("spam", StringComparison.Ordinal));
    }

    [Fact]
    public void LabelsBelongToTheirAccount()
    {
        var rows = Query(AccountScope.All, MailboxSelection.Label(FixtureMailSource.Nodo, "clients"));
        Assert.Equal(["n-contract"], rows.Select(row => row.Key.ThreadId));
        // The same label id on another account is another label.
        Assert.Empty(Query(AccountScope.All, MailboxSelection.Label(FixtureMailSource.Atelier, "clients")));
        Assert.Equal(3, Query(AccountScope.All, MailboxSelection.Label(FixtureMailSource.Atelier, "invoices")).Count);
    }

    [Fact]
    public void MailboxCountsArePerAccount()
    {
        var inbox = Source.Mailboxes().First(item => item.Mailbox == SystemMailbox.Inbox);
        Assert.Equal(6, inbox.Total);
        Assert.Equal([2, 3, 1], inbox.Counts.Select(count => count.Count));
        Assert.Equal(1, Source.Mailboxes().First(item => item.Mailbox == SystemMailbox.Starred).Total);
    }

    [Fact]
    public void LabelsCarryUnreadCounts()
    {
        var labels = Source.Labels(FixtureMailSource.Personal);
        Assert.Equal(["Apartment hunt", "Family", "Receipts", "Travel"], labels.Select(label => label.Name));
        Assert.Equal(1, labels.First(label => label.Id == "receipts").Unread);
        Assert.True(labels.First(label => label.Id == "apt").IsFavorite);
        Assert.Equal(1, Source.Labels(FixtureMailSource.Nodo).First(label => label.Id == "fintrix").Depth);
    }

    [Fact]
    public void ThreadIdsAreUniquePerAccount()
    {
        var keys = Query(AccountScope.All, MailboxSelection.System(SystemMailbox.AllMail)).Select(row => row.Key).ToList();
        Assert.Equal(keys.Count, keys.Distinct().Count());
    }
}
