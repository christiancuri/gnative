using GNative.Core.Mail;
using GNative.Desktop.Mail;
using GNative.Desktop.ViewModels;

namespace GNative.Desktop.Tests;

/// <summary>The <c>--threads N</c> mailbox used for the 50,000-row list runs (WIN-03).</summary>
public class GeneratedFixtureTests
{
    private static IReadOnlyList<ThreadRow> Inbox(FixtureMailSource source, ListFilter filter = ListFilter.All) =>
        source.Threads(new ThreadQuery(AccountScope.All, MailboxSelection.Inbox, filter));

    [Fact]
    public void WithoutACountNothingChanges()
    {
        var source = new FixtureMailSource();
        Assert.Equal(19, Inbox(source).Count);
        Assert.Equal(19, Inbox(new FixtureMailSource(null)).Count);
    }

    [Theory]
    [InlineData(1)]
    [InlineData(5000)]
    public void HoldsExactlyTheRequestedConversationsInTheInbox(int count)
    {
        var rows = Inbox(new FixtureMailSource(count));
        Assert.Equal(count, rows.Count);
        Assert.Equal(count, rows.Select(row => row.Key).Distinct().Count());
    }

    [Fact]
    public void IsDeterministic()
    {
        var first = Inbox(new FixtureMailSource(2000));
        var second = Inbox(new FixtureMailSource(2000));
        Assert.Equal(first, second);
    }

    [Fact]
    public void SpreadsOverTheThreeAccountsAndKeepsEveryRowState()
    {
        var rows = Inbox(new FixtureMailSource(5000));
        Assert.Equal(3, rows.Select(row => row.Key.Account).Distinct().Count());
        Assert.All(new[] { FixtureMailSource.Personal, FixtureMailSource.Nodo, FixtureMailSource.Atelier }, account => Assert.True(rows.Count(row => row.Key.Account == account) > 1500));
        Assert.Contains(rows, row => row.IsUnread);
        Assert.Contains(rows, row => !row.IsUnread);
        Assert.Contains(rows, row => row.IsStarred);
        Assert.Contains(rows, row => row.IsPinned);
        Assert.Contains(rows, row => row.HasAttachment);
        Assert.Contains(rows, row => row.Code is not null);
        Assert.Contains(rows, row => row.MessageCount > 1);
        Assert.Contains(rows, row => row.IsAutomatic);
        Assert.Contains(rows, row => row.IsDraft);
        Assert.Contains(rows, row => row.SnoozedUntil is not null);
        Assert.Contains(rows, row => row.ScheduledAt is not null);
        Assert.Contains(rows, row => row.Snippet.Length == 0);
        Assert.NotEmpty(Inbox(new FixtureMailSource(5000), ListFilter.Starred));
    }

    [Fact]
    public void NamesAndAddressesAreFictitious()
    {
        var source = new FixtureMailSource(300);
        Assert.All(source.Accounts(), account => Assert.EndsWith(".example", account.Email, StringComparison.Ordinal));
        Assert.All(Inbox(source), row => Assert.DoesNotContain('@', row.SenderName + row.Subject + row.Snippet));
    }

    [Fact]
    public void GroupsIntoTheFourDayTitles()
    {
        var model = new MainWindowViewModel(new FixtureMailSource(5000), TimeZoneInfo.Utc, FixtureMailSource.TintOf);
        Assert.Equal(5000, model.Entries.Count(entry => entry.IsThread));
        Assert.Equal(["Today", "Yesterday", "Earlier this week", "Earlier"], model.Entries.Where(entry => entry.IsHeader).Select(entry => entry.Title));
        Assert.Equal("Showing 5000 threads", model.FooterText);
    }

    [Fact]
    public void AnIncomingConversationIsTheNewestOfItsAccount()
    {
        var source = new FixtureMailSource(100);
        var key = source.AddIncoming(FixtureMailSource.Nodo);
        var rows = source.Threads(new ThreadQuery(AccountScope.ForAccount(FixtureMailSource.Nodo), MailboxSelection.Inbox));
        Assert.Equal(key, rows.First(row => !row.IsPinned).Key);
        Assert.True(rows.First(row => row.Key == key).IsUnread);
        Assert.Equal(101, Inbox(source).Count);
    }

    private static (FixtureMailSource Source, MainWindowViewModel Model) Big(int count = 3000)
    {
        var source = new FixtureMailSource(count);
        return (source, new MainWindowViewModel(source, TimeZoneInfo.Utc, FixtureMailSource.TintOf));
    }

    [Fact]
    public void RowViewModelsAreMadeOnlyWhenAskedFor()
    {
        var (_, model) = Big();
        Assert.Equal(0, model.Entries.Count(entry => entry.HasViewModel));
        model.SelectThread(model.Entries.First(entry => entry.IsThread).Key!.Value);
        Assert.Equal(1, model.Entries.Count(entry => entry.HasViewModel));
        Assert.True(model.SelectedThread!.IsSelected);
    }

    [Fact]
    public void RefreshInsertsTheNewConversationAndKeepsEveryOtherEntry()
    {
        var (source, model) = Big();
        var open = model.Entries.Where(entry => entry.IsThread).ElementAt(1200).Key!.Value;
        model.SelectThread(open);
        var before = model.Entries.ToList();
        var changes = new List<System.Collections.Specialized.NotifyCollectionChangedEventArgs>();
        ((System.Collections.Specialized.INotifyCollectionChanged)model.Entries).CollectionChanged += (_, e) => changes.Add(e);

        var added = source.AddIncoming(FixtureMailSource.Nodo);
        model.Refresh();

        var single = Assert.Single(changes);
        Assert.Equal(System.Collections.Specialized.NotifyCollectionChangedAction.Add, single.Action);
        Assert.Equal(before.Count + 1, model.Entries.Count);
        Assert.Equal(added, model.Entries[single.NewStartingIndex].Key);
        // Every earlier entry is the same instance, so no row was rebuilt.
        Assert.All(before, entry => Assert.Contains(model.Entries, other => ReferenceEquals(other, entry)));
        Assert.Equal(open, model.Navigation.SelectedThread);
        Assert.Equal(open, model.SelectedThread!.Key);
        Assert.True(model.SelectedThread.IsSelected);
        Assert.Equal(1, model.Entries.Count(entry => entry.HasViewModel && entry.Thread!.IsSelected));
        Assert.Equal("Showing 3001 threads", model.FooterText);
    }

    [Fact]
    public void RefreshRaisesTheUpdatingEventBeforeTheEdit()
    {
        var (source, model) = Big(200);
        var order = new List<string>();
        model.EntriesUpdating += (_, _) => order.Add("updating");
        ((System.Collections.Specialized.INotifyCollectionChanged)model.Entries).CollectionChanged += (_, _) => order.Add("changed");
        source.AddIncoming(FixtureMailSource.Personal);
        model.Refresh();
        Assert.Equal(["updating", "changed"], order);
    }

    [Fact]
    public void RefreshWithoutNewDataChangesNothing()
    {
        var (_, model) = Big(500);
        var changes = 0;
        ((System.Collections.Specialized.INotifyCollectionChanged)model.Entries).CollectionChanged += (_, _) => changes++;
        var before = model.Entries.ToList();
        model.Refresh();
        Assert.Equal(0, changes);
        Assert.True(before.SequenceEqual(model.Entries, ReferenceEqualityComparer.Instance as IEqualityComparer<ThreadListEntry>));
    }

    [Fact]
    public void JAndKStillMoveInDisplayedOrderOnALongList()
    {
        var (_, model) = Big();
        var order = model.Entries.Where(entry => entry.IsThread).Select(entry => entry.Key!.Value).ToList();
        model.MoveFocus(1);
        Assert.Equal(order[0], model.Navigation.SelectedThread);
        model.MoveFocus(1);
        model.MoveFocus(1);
        Assert.Equal(order[2], model.Navigation.SelectedThread);
        model.MoveFocus(-1);
        Assert.Equal(order[1], model.Navigation.SelectedThread);
        model.SelectThread(order[^1]);
        model.MoveFocus(1);
        Assert.Equal(order[^1], model.Navigation.SelectedThread);
        Assert.Equal("3000 of 3000", model.PositionText);
    }

    [Fact]
    public void ChangingTheFilterKeepsTheSidebarAndTheOpenConversationWhenItStillMatches()
    {
        var (_, model) = Big();
        var unread = model.Entries.Where(entry => entry.IsThread && entry.Row!.IsUnread).First().Key!.Value;
        model.SelectThread(unread);
        var sidebar = model.SidebarItems;
        model.SetFilter(ListFilter.Unread);
        Assert.Same(sidebar, model.SidebarItems);
        Assert.Equal(unread, model.SelectedThread!.Key);
        Assert.All(model.Entries.Where(entry => entry.IsThread), entry => Assert.True(entry.Row!.IsUnread));
        model.SetFilter(ListFilter.All);
        Assert.Equal(3000, model.Entries.Count(entry => entry.IsThread));
        Assert.Equal(unread, model.SelectedThread!.Key);
    }
}
