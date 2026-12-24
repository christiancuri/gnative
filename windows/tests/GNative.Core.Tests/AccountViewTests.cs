using GNative.Core.Mail;

namespace GNative.Core.Tests;

public class AccountViewTests
{
    private static readonly AccountId A = new("a");
    private static readonly AccountId B = new("b");
    private static readonly AccountId C = new("c");
    private static readonly AccountId[] Rail = [A, B, C];

    private static AccountView View(string id, string name, params AccountId[] members) => new(new AccountViewId(id), name, members);

    [Fact]
    public void JsonRoundTrips()
    {
        IReadOnlyList<AccountView> views = [View("v1", "Work", A, B), View("v2", "Family \u00e9", B, C)];
        var decoded = AccountViewRules.Decode(AccountViewRules.Encode(views));
        Assert.NotNull(decoded);
        Assert.Equal(views, decoded);
        Assert.Equal([], AccountViewRules.Decode("[]"));
    }

    [Theory]
    [InlineData("")]
    [InlineData("   ")]
    [InlineData("not json")]
    [InlineData("{}")]
    [InlineData("[{\"id\":\"v\",\"name\":\"Work\"}]")]
    [InlineData("[{\"id\":\"v\",\"name\":\"Work\",\"accountIds\":[\"a\"]}]")]
    [InlineData("[{\"id\":\"v\",\"name\":\" Work\",\"accountIds\":[\"a\",\"b\"]}]")]
    [InlineData("[{\"id\":\"v\",\"name\":\"Work\",\"accountIds\":[\"a\",\"a\"]}]")]
    [InlineData("[{\"id\":\"v\",\"name\":\"Work\",\"accountIds\":[\"a\",null]}]")]
    [InlineData("[null]")]
    public void CorruptDataReadsAsNothing(string json) => Assert.Null(AccountViewRules.Decode(json));

    [Fact]
    public void OneBadViewDiscardsTheWholeFile()
    {
        const string json = "[{\"id\":\"v1\",\"name\":\"Work\",\"accountIds\":[\"a\",\"b\"]},{\"id\":\"v2\",\"name\":\"\",\"accountIds\":[\"a\",\"b\"]}]";
        Assert.Null(AccountViewRules.Decode(json));
        const string repeated = "[{\"id\":\"v\",\"name\":\"A\",\"accountIds\":[\"a\",\"b\"]},{\"id\":\"v\",\"name\":\"B\",\"accountIds\":[\"a\",\"b\"]}]";
        Assert.Null(AccountViewRules.Decode(repeated));
    }

    [Fact]
    public void NamesAreTrimmedAndBounded()
    {
        Assert.Equal("Work", AccountViewRules.ValidatedName("  Work \n"));
        Assert.Equal(AccountViewError.EmptyName, Assert.Throws<AccountViewException>(() => AccountViewRules.ValidatedName("  ")).Error);
        Assert.Equal(AccountViewError.EmptyName, Assert.Throws<AccountViewException>(() => AccountViewRules.ValidatedName(null)).Error);
        Assert.Equal(40, AccountViewRules.ValidatedName(new string('x', 40)).Length);
        Assert.Equal(AccountViewError.NameTooLong, Assert.Throws<AccountViewException>(() => AccountViewRules.ValidatedName(new string('x', 41))).Error);
    }

    [Fact]
    public void MembersAreValidatedAndPutInRailOrder()
    {
        Assert.Equal([A, C], AccountViewRules.NormalizedMembers([C, A], Rail));
        Assert.Equal(AccountViewError.TooFewAccounts, Assert.Throws<AccountViewException>(() => AccountViewRules.NormalizedMembers([A], Rail)).Error);
        Assert.Equal(AccountViewError.DuplicateAccounts, Assert.Throws<AccountViewException>(() => AccountViewRules.NormalizedMembers([A, A], Rail)).Error);
        Assert.Equal(AccountViewError.UnknownAccount, Assert.Throws<AccountViewException>(() => AccountViewRules.NormalizedMembers([A, new AccountId("ghost")], Rail)).Error);
    }

    [Fact]
    public void RemovingAnAccountPrunesEveryView()
    {
        var views = new[] { View("v1", "Work", A, B), View("v2", "All three", A, B, C), View("v3", "Other", B, C) };
        var result = AccountViewRules.Prune(views, [A, C]);
        Assert.True(result.Changed);
        Assert.Equal([new AccountViewId("v1"), new AccountViewId("v3")], result.Deleted);
        Assert.Equal([View("v2", "All three", A, C)], result.Views);
        Assert.False(AccountViewRules.Prune(views, Rail).Changed);
    }

    [Fact]
    public void FallbackIsTheSingleRemainingAccountOrAll()
    {
        Assert.Equal(AccountScope.ForAccount(A), AccountViewRules.FallbackScope([A]));
        Assert.True(AccountViewRules.FallbackScope([A, B]).IsAll);
        Assert.True(AccountViewRules.FallbackScope([]).IsAll);
    }

    [Fact]
    public void TheBadgeIsTheSumOfTheMembersUnreadCounts()
    {
        var view = View("v", "Work", A, C);
        Assert.Equal(7, AccountViewRules.Unread(view, [(A, 2), (B, 100), (C, 5)]));
        Assert.Equal(0, AccountViewRules.Unread(view, [(B, 4)]));
    }

    [Fact]
    public void AViewScopeIncludesOnlyItsMembersAndIsKeyedByTheViewId()
    {
        var scope = AccountScope.ForView(View("v", "Work", A, B));
        Assert.True(scope.IsView);
        Assert.False(scope.IsAll);
        Assert.Null(scope.Account);
        Assert.True(scope.Includes(A));
        Assert.True(scope.Includes(B));
        Assert.False(scope.Includes(C));
        var edited = AccountScope.ForView(View("v", "Renamed", B, C));
        Assert.Equal(scope, edited);
        Assert.Equal(scope.GetHashCode(), edited.GetHashCode());
        Assert.NotEqual(scope, AccountScope.ForView(View("other", "Work", A, B)));
        Assert.NotEqual(AccountScope.All, scope);
        Assert.NotEqual(AccountScope.ForAccount(A), scope);
        Assert.True(AccountScope.All.Includes(C));
    }
}
