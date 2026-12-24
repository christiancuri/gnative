using GNative.Core.Mail;
using GNative.Desktop.Mail;
using GNative.Desktop.ViewModels;
using GNative.Desktop.Views;

namespace GNative.Desktop.Tests;

public sealed class AccountViewsTests : IDisposable
{
    private static readonly AccountId Personal = FixtureMailSource.Personal;
    private static readonly AccountId Nodo = FixtureMailSource.Nodo;
    private static readonly AccountId Atelier = FixtureMailSource.Atelier;
    private static readonly AccountId[] Rail = [Personal, Nodo, Atelier];

    private readonly string _folder = Path.Combine(Path.GetTempPath(), "gnative-views-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_folder))
        {
            Directory.Delete(_folder, recursive: true);
        }
    }

    private string File_ => Path.Combine(_folder, "gnative Data", "views.json");

    private static MainWindowViewModel Make(AccountViewStore? store = null, IMailSource? source = null) =>
        new(source ?? new FixtureMailSource(), TimeZoneInfo.Utc, FixtureMailSource.TintOf, views: store);

    // Store

    [Fact]
    public void ViewsPersistAcrossARelaunch()
    {
        var first = new AccountViewStore(File_);
        var work = first.Create("  Work ", [Nodo, Personal], Rail);
        Assert.Equal("Work", work.Name);
        Assert.Equal([Personal, Nodo], work.AccountIds);
        first.Create("Studio", [Nodo, Atelier], Rail);

        var second = new AccountViewStore(File_);
        Assert.Equal(first.Views, second.Views);
        Assert.False(second.IsPersistenceBlocked);
        Assert.False(File.Exists(File_ + ".tmp"));
    }

    [Fact]
    public void EditingAndDeletingAreSaved()
    {
        var store = new AccountViewStore(File_);
        var view = store.Create("Work", [Personal, Nodo], Rail);
        store.Update(view.Id, "Team", [Nodo, Atelier], Rail);
        Assert.Equal("Team", new AccountViewStore(File_).Views.Single().Name);
        Assert.Equal([Nodo, Atelier], new AccountViewStore(File_).Views.Single().AccountIds);
        Assert.True(store.Delete(view.Id));
        Assert.Empty(new AccountViewStore(File_).Views);
        Assert.False(store.Delete(view.Id));
        Assert.Equal(AccountViewError.UnknownView, Assert.Throws<AccountViewException>(() => store.Update(view.Id, "x", [Nodo, Atelier], Rail)).Error);
    }

    [Fact]
    public void ACorruptFileReadsAsNoViewsAndIsNeverOverwritten()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(File_)!);
        const string broken = "{ this is not a list of views";
        File.WriteAllText(File_, broken);
        var store = new AccountViewStore(File_);
        Assert.Empty(store.Views);
        Assert.True(store.IsPersistenceBlocked);

        _ = store.Create("Work", [Personal, Nodo], Rail);
        Assert.Single(store.Views); // still works in memory for this session
        Assert.False(store.LastSaveSucceeded);
        Assert.Equal(broken, File.ReadAllText(File_));
    }

    [Fact]
    public void ARejectedEditChangesNothing()
    {
        var store = new AccountViewStore(File_);
        Assert.Throws<AccountViewException>(() => store.Create("", [Personal, Nodo], Rail));
        Assert.Throws<AccountViewException>(() => store.Create("Work", [Personal], Rail));
        Assert.Empty(store.Views);
        Assert.False(File.Exists(File_));
    }

    // View model

    [Fact]
    public void ACreatedViewGetsACircleAndIsOpened()
    {
        var model = Make();
        Assert.Empty(model.Views);
        Assert.False(model.HasViews);
        var view = model.CreateView("Work", [Nodo, Personal]);
        var item = Assert.Single(model.Views);
        Assert.Equal("Work", item.Name);
        Assert.Equal("W", item.Initial);
        Assert.True(item.IsActive);
        Assert.Equal(["GN.Tint.Tomato", "GN.Tint.Blue"], item.TintKeys);
        Assert.Equal(AccountScope.ForView(view), model.Navigation.Scope);
        Assert.False(model.AllAccounts!.IsActive);
        Assert.All(model.Accounts, account => Assert.False(account.IsActive));
    }

    [Fact]
    public void AViewListsOnlyItsMembersAndTheirCounts()
    {
        var model = Make();
        var all = model.Entries.Count(entry => entry.IsThread);
        var view = model.CreateView("Work", [Personal, Nodo]);
        var rows = model.Entries.Where(entry => entry.IsThread).Select(entry => entry.Key!.Value).ToList();
        Assert.NotEmpty(rows);
        Assert.True(rows.Count < all);
        Assert.All(rows, key => Assert.Contains(key.Account, view.AccountIds));
        var fromSource = new FixtureMailSource().Threads(new ThreadQuery(AccountScope.ForView(view), MailboxSelection.Inbox));
        Assert.Equal(fromSource.Count, rows.Count);
        Assert.Equal(new FixtureMailSource().Threads(new ThreadQuery(AccountScope.ForAccount(Personal), MailboxSelection.Inbox)).Count
            + new FixtureMailSource().Threads(new ThreadQuery(AccountScope.ForAccount(Nodo), MailboxSelection.Inbox)).Count, rows.Count);

        // Inbox counts per account are the members' only.
        var inbox = model.SidebarItems.First(item => item.IsMailbox && item.Title == "Inbox");
        Assert.Equal(["2", "3"], inbox.TintedCounts.Select(count => count.Text));
        Assert.Equal(["GN.Tint.Tomato", "GN.Tint.Blue"], inbox.TintedCounts.Select(count => count.TintKey));

        // Other mailboxes count the members' total.
        var other = new FixtureMailSource().Mailboxes().First(item => item.Mailbox == SystemMailbox.Starred);
        var starred = model.SidebarItems.First(item => item.IsMailbox && item.Title == "Starred");
        Assert.Equal(Counts.Capped(other.Counts.Where(count => view.Contains(count.Account)).Sum(count => count.Count)), starred.CountText);
    }

    [Fact]
    public void TheBadgeIsTheSumOfTheMembersInboxUnread()
    {
        var model = Make();
        model.CreateView("Work", [Personal, Nodo]);
        Assert.Equal("5", model.Views[0].UnreadText);
        Assert.Equal("View Work, 5 unread", model.Views[0].AutomationName);
        Assert.Equal("Work: Personal, Nodo", model.Views[0].ToolTip);
        model.CreateView("Everything", [Personal, Nodo, Atelier]);
        Assert.Equal("6", model.Views[1].UnreadText);
        model.CreateView("Quiet", [Atelier, Personal]);
        Assert.Equal("3", model.Views[2].UnreadText);
    }

    [Fact]
    public void TitlesPlaceholderAndLabelsFollowTheView()
    {
        var model = Make();
        model.CreateView("Studio", [Nodo, Atelier]);
        Assert.Equal("Studio", model.SidebarTitle);
        Assert.Equal("2 accounts", model.SidebarSubtitle);
        Assert.Equal("Studio", model.ListTitle);
        Assert.Equal("Search Studio", model.SearchPlaceholder);
        var groups = model.SidebarItems.Where(item => item.IsGroup).Select(item => item.Title).ToList();
        Assert.Equal(["Nodo", "Atelier"], groups);
        Assert.Contains(model.SidebarItems, item => item is { IsTitle: true, Title: "Labels by account" });

        // Other mailboxes keep their own titles; All keeps "Unified Inbox".
        model.SelectMailbox(MailboxSelection.System(SystemMailbox.Sent));
        Assert.Equal("Sent", model.ListTitle);
        model.SelectAllAccounts();
        Assert.Equal("Unified Inbox", model.ListTitle);
        Assert.Equal("Search all mail", model.SearchPlaceholder);
    }

    [Fact]
    public void ALabelOfANonMemberCannotBeOpenedInAView()
    {
        var model = Make();
        model.CreateView("Studio", [Nodo, Atelier]);
        model.SelectMailbox(MailboxSelection.Label(Personal, "anything"));
        Assert.Equal(MailboxSelection.Inbox, model.Navigation.Mailbox);
        var thread = new FixtureMailSource().Threads(new ThreadQuery(AccountScope.ForAccount(Personal), MailboxSelection.Inbox))[0].Key;
        Assert.False(model.Navigation.SelectThread(thread));
    }

    [Fact]
    public void EachViewRemembersItsOwnRoute()
    {
        var model = Make();
        var first = model.CreateView("Work", [Personal, Nodo]);
        var thread = model.Entries.First(entry => entry.IsThread).Key!.Value;
        model.SelectThread(thread);
        model.SelectMailbox(MailboxSelection.System(SystemMailbox.Starred));
        var second = model.CreateView("Studio", [Nodo, Atelier]);
        Assert.Equal(MailboxSelection.Inbox, model.Navigation.Mailbox);
        Assert.Null(model.Navigation.SelectedThread);
        model.SelectView(first.Id);
        Assert.Equal(MailboxSelection.System(SystemMailbox.Starred), model.Navigation.Mailbox);
        model.SelectView(second.Id);
        Assert.Equal(AccountScope.ForView(second), model.Navigation.Scope);
        Assert.NotNull(model.Navigation.RouteOf(AccountScope.ForView(first)));

        // Editing the members of the open view keeps its route.
        model.SelectView(first.Id);
        _ = model.UpdateView(first.Id, "Work 2", [Personal, Nodo, Atelier]);
        Assert.Equal(MailboxSelection.System(SystemMailbox.Starred), model.Navigation.Mailbox);
        Assert.True(model.Navigation.Scope.Includes(Atelier));
        Assert.Equal("Work 2", model.SidebarTitle);
        Assert.Equal("3 accounts", model.SidebarSubtitle);
    }

    [Fact]
    public void DeletingTheOpenViewGoesBackToAllAccountsAndForgetsItsRoute()
    {
        var model = Make();
        var view = model.CreateView("Work", [Personal, Nodo]);
        model.SelectMailbox(MailboxSelection.System(SystemMailbox.Sent));
        model.DeleteView(view.Id);
        Assert.Empty(model.Views);
        Assert.True(model.Navigation.Scope.IsAll);
        Assert.True(model.AllAccounts!.IsActive);
        Assert.Equal(MailboxSelection.Inbox, model.Navigation.RouteOf(AccountScope.ForView(view)).Mailbox);
        Assert.Equal("Unified Inbox", model.ListTitle);
    }

    [Fact]
    public void DeletingAnotherViewKeepsTheOpenOne()
    {
        var model = Make();
        var work = model.CreateView("Work", [Personal, Nodo]);
        var studio = model.CreateView("Studio", [Nodo, Atelier]);
        model.DeleteView(work.Id);
        Assert.Equal(AccountScope.ForView(studio), model.Navigation.Scope);
        Assert.Equal(["Studio"], model.Views.Select(item => item.Name));
    }

    [Fact]
    public void MarkAllAsReadClearsTheMembersInboxesOnly()
    {
        var model = Make();
        var view = model.CreateView("Work", [Personal, Nodo]);
        model.SelectAllAccounts();
        Assert.Equal("6", model.AllAccounts!.UnreadText);
        model.MarkViewRead(view.Id);
        Assert.Null(model.Views[0].UnreadText);
        Assert.Equal([null, null, "1"], model.Accounts.Select(account => account.UnreadText));
        Assert.Equal("1", model.AllAccounts.UnreadText);
    }

    [Fact]
    public void RemovingAnAccountPrunesViewsAndFallsBack()
    {
        var source = new DroppableSource(new FixtureMailSource());
        var store = new AccountViewStore(File_);
        var model = Make(store, source);
        var work = model.CreateView("Work", [Personal, Nodo]);
        var all = model.CreateView("Everything", [Personal, Nodo, Atelier]);
        model.SelectView(work.Id);

        source.Drop(Nodo);
        model.RemoveAccount(Nodo);

        Assert.Equal(["Everything"], model.Views.Select(item => item.Name));
        Assert.Equal([Personal, Atelier], store.Views.Single().AccountIds);
        Assert.Equal([Personal, Atelier], new AccountViewStore(File_).Views.Single().AccountIds);
        Assert.True(model.Navigation.Scope.IsAll);
        Assert.True(model.AllAccounts!.IsActive);
        Assert.Equal(["Personal", "Atelier"], model.Accounts.Select(account => account.Name));

        // The view that is open keeps working with its remaining members.
        model.SelectView(all.Id);
        source.Drop(Atelier);
        model.RemoveAccount(Atelier);
        Assert.Empty(model.Views);
        Assert.Empty(new AccountViewStore(File_).Views);
        Assert.Equal(AccountScope.ForAccount(Personal), model.Navigation.Scope);
        Assert.False(model.CanAddView);
        Assert.Equal("Add a second account first", model.AddViewDisabledReason);
    }

    [Fact]
    public void ViewsOfAccountsThatAreGoneAreDroppedWhenTheWindowOpens()
    {
        var store = new AccountViewStore(File_);
        _ = store.Create("Old", [Personal, new AccountId("ghost")], [Personal, new AccountId("ghost")]);
        _ = store.Create("Work", [Personal, Nodo], Rail);
        var model = Make(store);
        Assert.Equal(["Work"], model.Views.Select(item => item.Name));
        Assert.Equal(["Work"], new AccountViewStore(File_).Views.Select(view => view.Name));
    }

    // Sheet

    [Fact]
    public void TheSheetNeedsANameAndTwoAccounts()
    {
        var model = Make();
        Assert.True(model.CanAddView);
        var editor = model.NewViewEditor();
        Assert.Equal("New view", editor.Title);
        Assert.Equal("Create", editor.PrimaryText);
        Assert.Equal(3, editor.Accounts.Count);
        Assert.False(editor.CanSave);
        editor.Name = "Work";
        Assert.False(editor.CanSave);
        editor.Accounts[0].IsChosen = true;
        Assert.False(editor.CanSave);
        editor.Accounts[2].IsChosen = true;
        Assert.True(editor.CanSave);
        editor.Name = "   ";
        Assert.False(editor.CanSave);
        editor.Name = new string('w', 41);
        Assert.True(editor.CanSave);
        Assert.False(editor.TrySave());
        Assert.NotNull(editor.Error);
        Assert.Empty(model.Views);
        editor.Name = "Work";
        Assert.Null(editor.Error);
        Assert.True(editor.TrySave());
        Assert.Equal([Personal, Atelier], model.Views.Single().View.AccountIds);
    }

    [Fact]
    public void EditingStartsFromTheSavedView()
    {
        var model = Make();
        var view = model.CreateView("Work", [Personal, Nodo]);
        var editor = model.EditViewEditor(view.Id)!;
        Assert.Equal("Edit view", editor.Title);
        Assert.Equal("Save", editor.PrimaryText);
        Assert.Equal("Work", editor.Name);
        Assert.Equal([true, true, false], editor.Accounts.Select(account => account.IsChosen));
        Assert.True(editor.CanSave);
        editor.Accounts[1].IsChosen = false;
        Assert.False(editor.CanSave);
        editor.Accounts[2].IsChosen = true;
        editor.Name = "Team";
        Assert.True(editor.TrySave());
        Assert.Equal("Team", model.SidebarTitle);
        Assert.Equal([Personal, Atelier], model.Views.Single().View.AccountIds);
        Assert.Null(model.EditViewEditor(new AccountViewId("missing")));
    }

    /// <summary>A source that can stop listing an account (what removing one does once the data phase exists).</summary>
    private sealed class DroppableSource(FixtureMailSource inner) : IMailSource
    {
        private readonly HashSet<AccountId> _dropped = [];

        public DateTimeOffset Now => inner.Now;

        public void Drop(AccountId account) => _dropped.Add(account);

        public IReadOnlyList<RailAccount> Accounts() => [.. inner.Accounts().Where(account => !_dropped.Contains(account.Id))];

        public IReadOnlyList<MailboxItem> Mailboxes() =>
            [.. inner.Mailboxes().Select(item => item with { Counts = [.. item.Counts.Where(count => !_dropped.Contains(count.Account))] })];

        public IReadOnlyList<SidebarLabel> Labels(AccountId account) => _dropped.Contains(account) ? [] : inner.Labels(account);

        public IReadOnlyList<ThreadRow> Threads(ThreadQuery query) => [.. inner.Threads(query).Where(row => !_dropped.Contains(row.Key.Account))];

        public void MarkInboxRead(IReadOnlyList<AccountId> accounts) => inner.MarkInboxRead(accounts);
    }
}
