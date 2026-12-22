using GNative.Core.Mail;
using GNative.Desktop.Mail;
using GNative.Desktop.ViewModels;

namespace GNative.Desktop.Tests;

public class MainWindowViewModelTests
{
    private static MainWindowViewModel Make() =>
        new(new FixtureMailSource(), TimeZoneInfo.Utc, FixtureMailSource.TintOf);

    private static ThreadKey Key(MainWindowViewModel model, string threadId) =>
        model.Entries.Select(entry => entry.Thread).First(thread => thread is not null && thread.Key.ThreadId == threadId)!.Key;

    [Fact]
    public void OpensOnTheUnifiedInbox()
    {
        var model = Make();
        Assert.Equal("Unified Inbox", model.ListTitle);
        Assert.Equal("6 unread", model.ListSubtitle);
        Assert.Equal("All accounts", model.SidebarTitle);
        Assert.Equal("3 Gmail accounts", model.SidebarSubtitle);
        Assert.Equal("Search all mail", model.SearchPlaceholder);
        Assert.True(model.ShowsAllAccounts);
        Assert.True(model.AllAccounts!.IsActive);
        Assert.False(model.HasSelection);
        Assert.Equal("19 threads", model.PositionText);
        Assert.Equal("Showing 19 threads", model.FooterText);
    }

    [Fact]
    public void RailShowsTheAccountsWithTheirUnreadCounts()
    {
        var model = Make();
        Assert.Equal(["Personal", "Nodo", "Atelier"], model.Accounts.Select(account => account.Name));
        Assert.Equal(["2", "3", "1"], model.Accounts.Select(account => account.UnreadText));
        Assert.Equal("6", model.AllAccounts!.UnreadText);
        Assert.Equal("Personal, 2 unread", model.Accounts[0].AutomationName);
        Assert.Equal("All accounts, 6 unread", model.AllAccounts.AutomationName);
        Assert.Equal(3, model.AllAccounts.TintKeys.Count);
        Assert.Equal(["GN.Tint.Tomato", "GN.Tint.Blue", "GN.Tint.Citron"], model.Accounts.Select(account => account.TintKey));
    }

    [Fact]
    public void ThreadListIsGroupedByDay()
    {
        var model = Make();
        var headers = model.Entries.Where(entry => entry.IsHeader).Select(entry => entry.Title).ToList();
        Assert.Equal(["Today", "Yesterday", "Earlier this week", "Earlier"], headers);
        Assert.Equal(19, model.Entries.Count(entry => entry.IsThread));
        Assert.Equal(60, model.Entries.First(entry => entry.IsThread).Height);
        Assert.Equal(28, model.Entries[0].Height);
    }

    [Fact]
    public void SelectingAnAccountShowsOnlyItsThreads()
    {
        var model = Make();
        model.SelectAccount(FixtureMailSource.Nodo);
        Assert.Equal("Inbox", model.ListTitle);
        Assert.Equal("Nodo", model.SidebarTitle);
        Assert.Equal("lia@nodo.example", model.SidebarSubtitle);
        Assert.Equal("Search Nodo", model.SearchPlaceholder);
        Assert.All(model.Entries.Where(entry => entry.IsThread), entry => Assert.Equal(FixtureMailSource.Nodo, entry.Thread!.Key.Account));
        Assert.True(model.Accounts[1].IsActive);
        Assert.False(model.AllAccounts!.IsActive);
        Assert.False(model.Accounts[0].IsActive);
    }

    [Fact]
    public void SelectingAThreadOpensItInTheReader()
    {
        var model = Make();
        var key = Key(model, "p-viewing");
        model.SelectThread(key);
        Assert.True(model.HasSelection);
        Assert.Equal(key, model.SelectedThread!.Key);
        Assert.Equal("Viewing confirmed: Rua Harmonia 412", model.ReaderSubject);
        Assert.Equal("Marina Sales", model.ReaderSender);
        Assert.Equal("Personal", model.ReaderAccountName);
        Assert.Equal("Inbox", model.ReaderMailboxChip);
        Assert.Equal("3 messages, latest 09:12", model.ReaderMeta);
        Assert.Contains(model.Entries, entry => entry.Thread is { IsSelected: true } thread && thread.Key == key);
        Assert.Single(model.Entries, entry => entry.Thread is { IsSelected: true });
        Assert.EndsWith(" of 19", model.PositionText, StringComparison.Ordinal);
    }

    [Fact]
    public void ThreadsOfOtherAccountsCannotBeSelectedInAnAccountScope()
    {
        var model = Make();
        var foreign = Key(model, "n-roadmap");
        model.SelectAccount(FixtureMailSource.Personal);
        model.SelectThread(foreign);
        Assert.False(model.HasSelection);
    }

    [Fact]
    public void SelectionInOneAccountNeverChangesTheOthers()
    {
        var model = Make();
        model.SelectAccount(FixtureMailSource.Personal);
        var personal = Key(model, "p-dad");
        model.SelectThread(personal);

        model.SelectAccount(FixtureMailSource.Nodo);
        Assert.False(model.HasSelection);
        var nodo = Key(model, "n-pr");
        model.SelectThread(nodo);

        model.SelectAccount(FixtureMailSource.Atelier);
        Assert.False(model.HasSelection);

        model.SelectAccount(FixtureMailSource.Personal);
        Assert.Equal(personal, model.SelectedThread!.Key);
        model.SelectAccount(FixtureMailSource.Nodo);
        Assert.Equal(nodo, model.SelectedThread!.Key);
        Assert.Equal(personal, model.Navigation.RouteOf(AccountScope.ForAccount(FixtureMailSource.Personal)).Thread);
    }

    [Fact]
    public void TheUnifiedInboxRemembersItsOwnThread()
    {
        var model = Make();
        var key = Key(model, "a-logo");
        model.SelectThread(key);
        model.SelectAccount(FixtureMailSource.Personal);
        model.SelectAllAccounts();
        Assert.Equal(key, model.SelectedThread!.Key);
    }

    [Fact]
    public void RailIndexSelectsLikeTheCtrlShortcuts()
    {
        var model = Make();
        model.SelectAccountAtRailIndex(2);
        Assert.Equal(AccountScope.ForAccount(FixtureMailSource.Nodo), model.Navigation.Scope);
        model.SelectAccountAtRailIndex(0);
        Assert.True(model.Navigation.Scope.IsAll);
        model.SelectAccountAtRailIndex(9); // no such account: unchanged
        Assert.True(model.Navigation.Scope.IsAll);
    }

    [Fact]
    public void MailboxCountsShowPerAccountInTheUnifiedScope()
    {
        var model = Make();
        var inbox = model.SidebarItems.First(item => item.IsMailbox && item.Title == "Inbox");
        Assert.True(inbox.IsSelected);
        Assert.Equal(["2", "3", "1"], inbox.TintedCounts.Select(count => count.Text));
        Assert.Equal(["GN.Tint.Tomato", "GN.Tint.Blue", "GN.Tint.Citron"], inbox.TintedCounts.Select(count => count.TintKey));
        Assert.Equal("1", model.SidebarItems.First(item => item.Title == "Starred").CountText);

        model.SelectAccount(FixtureMailSource.Nodo);
        inbox = model.SidebarItems.First(item => item.IsMailbox && item.Title == "Inbox");
        Assert.Empty(inbox.TintedCounts);
        Assert.Equal("3", inbox.CountText);
    }

    [Fact]
    public void SidebarListsLabelsByAccountAndExpandsOnDemand()
    {
        var model = Make();
        Assert.Contains(model.SidebarItems, item => item.IsTitle && item.Title == "Favorites");
        Assert.Contains(model.SidebarItems, item => item.IsTitle && item.Title == "Labels by account");
        var groups = model.SidebarItems.Where(item => item.IsGroup).ToList();
        Assert.Equal(["Personal", "Nodo", "Atelier"], groups.Select(group => group.Title));
        Assert.Equal("9 labels", groups[1].CountText);

        model.ToggleAccountGroup(FixtureMailSource.Nodo);
        Assert.Contains(model.SidebarItems, item => item.IsLabel && item.Title == "Fintrix" && item.Depth == 1);
        model.ToggleAccountGroup(FixtureMailSource.Nodo);
        Assert.DoesNotContain(model.SidebarItems, item => item.IsLabel && item.Title == "Fintrix");
    }

    [Fact]
    public void OpeningALabelListsItsThreads()
    {
        var model = Make();
        model.SelectAccount(FixtureMailSource.Personal);
        var label = model.SidebarItems.First(item => item.IsLabel && item.Title == "Family");
        model.SelectMailbox(label.Mailbox!);
        Assert.Equal("Family", model.ListTitle);
        Assert.Equal(["p-dad", "p-dad2"], model.Entries.Where(entry => entry.IsThread).Select(entry => entry.Thread!.Key.ThreadId).Order(StringComparer.Ordinal));
        Assert.Contains(model.SidebarItems, item => item.IsLabel && item.Title == "Family" && item.IsSelected);
    }

    [Fact]
    public void FiltersApplyToTheList()
    {
        var model = Make();
        model.SetFilter(ListFilter.Unread);
        Assert.Equal(6, model.Entries.Count(entry => entry.IsThread));
        Assert.Equal(ListFilter.Unread, model.Filter);
        model.SetFilter(ListFilter.All);
        Assert.Equal(19, model.Entries.Count(entry => entry.IsThread));
    }

    [Fact]
    public void AnOpenThreadThatTheFilterHidesIsClosed()
    {
        var model = Make();
        model.SelectThread(Key(model, "p-dad")); // read
        Assert.True(model.HasSelection);
        model.SetFilter(ListFilter.Unread);
        Assert.False(model.HasSelection);
        // The list, the footer and the position follow the new rows, not only the selection.
        Assert.Equal(6, model.Entries.Count(entry => entry.IsThread));
        Assert.Equal("Showing 6 threads", model.FooterText);
        Assert.Equal("6 threads", model.PositionText);
        Assert.All(model.Entries.Where(entry => entry.IsThread), entry => Assert.True(entry.Thread!.Row.IsUnread));
    }

    [Fact]
    public void ARestoredThreadThatTheFilterHidesIsClosedOnAScopeChange()
    {
        var model = Make();
        model.SelectAccount(FixtureMailSource.Personal);
        model.SelectThread(Key(model, "p-dad")); // read, remembered by the Personal entry
        model.SelectAllAccounts();
        model.SetFilter(ListFilter.Unread);

        model.SelectAccount(FixtureMailSource.Personal); // restores p-dad, which the filter hides
        Assert.False(model.HasSelection);
        Assert.Equal(2, model.Entries.Count(entry => entry.IsThread));
        Assert.Equal("Showing 2 threads", model.FooterText);
        Assert.Equal("Personal", model.SidebarTitle);
        Assert.True(model.Accounts[0].IsActive);
        Assert.Null(model.Navigation.RouteOf(AccountScope.ForAccount(FixtureMailSource.Personal)).Thread);
    }

    [Fact]
    public void MovingFocusFollowsTheDisplayedOrderAndStopsAtTheEnds()
    {
        var model = Make();
        var displayed = model.Entries.Select(entry => entry.Thread).OfType<ThreadRowViewModel>().Select(row => row.Key).ToList();
        // The pinned incident review is displayed under "Earlier this week", not first (the Swift list groups by date too).
        Assert.NotEqual("n-incident", displayed[0].ThreadId);
        Assert.Equal(19, displayed.Count);

        model.MoveFocus(1);
        Assert.Equal(displayed[0], model.SelectedThread!.Key);
        Assert.Equal("1 of 19", model.PositionText);
        model.MoveFocus(-1);
        Assert.Equal(displayed[0], model.SelectedThread!.Key);
        model.MoveFocus(1);
        Assert.Equal(displayed[1], model.SelectedThread!.Key);
        Assert.Equal("2 of 19", model.PositionText);

        model.SelectThread(displayed[5]);
        Assert.Equal("6 of 19", model.PositionText);
        for (var index = 0; index < 40; index++)
        {
            model.MoveFocus(1);
        }

        Assert.Equal(displayed[^1], model.SelectedThread!.Key);
        Assert.Equal("19 of 19", model.PositionText);
    }

    [Fact]
    public void RowsExposeAccessibleNames()
    {
        var model = Make();
        var row = model.Entries.Select(entry => entry.Thread).First(thread => thread is not null && thread.Key.ThreadId == "n-roadmap")!;
        Assert.Equal("unread, Tom\u00e1s Rey, Q1 roadmap: your cut by Tuesday", row.AutomationName);
        Assert.Equal("Today", model.Entries[0].AutomationName);
        Assert.All(model.SidebarItems, item => Assert.False(string.IsNullOrEmpty(item.AutomationName)));
        Assert.All(model.Accounts, account => Assert.False(string.IsNullOrEmpty(account.AutomationName)));
    }

    [Fact]
    public void SnoozedAndScheduledRowsShowWhenTheyComeBack()
    {
        var model = Make();
        model.SelectMailbox(MailboxSelection.System(SystemMailbox.Snoozed));
        var snoozed = model.Entries.Select(entry => entry.Thread).OfType<ThreadRowViewModel>().Single();
        Assert.Equal(TimeIcon.Snoozed, snoozed.TimeIcon);
        Assert.Equal("Tomorrow", snoozed.TimeText);

        model.SelectMailbox(MailboxSelection.System(SystemMailbox.Sent));
        var scheduled = model.Entries.Select(entry => entry.Thread).OfType<ThreadRowViewModel>().Single(row => row.Key.ThreadId == "a-scheduled");
        Assert.Equal(TimeIcon.Scheduled, scheduled.TimeIcon);
        Assert.Equal("Tomorrow 08:00", scheduled.TimeText);
    }

    [Fact]
    public void ChangingTheOpenConversationKeepsTheListInstance()
    {
        var model = Make();
        var entries = model.Entries;
        var first = model.Entries.Select(entry => entry.Thread).OfType<ThreadRowViewModel>().First();
        model.SelectThread(first.Key);
        // Same list, so the view keeps its scroll position and keyboard focus; only the flag moved.
        Assert.Same(entries, model.Entries);
        Assert.True(first.IsSelected);
        model.MoveFocus(1);
        Assert.False(first.IsSelected);
        model.SetFilter(ListFilter.Unread);
        Assert.NotSame(entries, model.Entries);
    }

    [Fact]
    public void RaisesPropertyChangedWhenTheScopeChanges()
    {
        var model = Make();
        var changed = new List<string?>();
        model.PropertyChanged += (_, e) => changed.Add(e.PropertyName);
        model.SelectAccount(FixtureMailSource.Atelier);
        Assert.Contains(nameof(MainWindowViewModel.Entries), changed);
        Assert.Contains(nameof(MainWindowViewModel.SidebarItems), changed);
        Assert.Contains(nameof(MainWindowViewModel.Accounts), changed);
    }
}
