using System.Text.Json;
using System.Text.Json.Serialization;

namespace GNative.Core.Mail;

/// <summary>Stable id of a saved view (a GUID string, never derived from the name).</summary>
public readonly record struct AccountViewId(string Value)
{
    public static AccountViewId Generate() => new(Guid.NewGuid().ToString("D").ToUpperInvariant());

    public override string ToString() => Value;
}

/// <summary>A named group of two or more accounts that gets its own circle in the rail and shows a unified mailbox of its members.</summary>
public sealed record AccountView
{
    public const int MaxNameLength = 40;
    public const int MinMembers = 2;

    public AccountView(AccountViewId id, string name, IReadOnlyList<AccountId> accountIds)
    {
        Id = id;
        Name = name;
        AccountIds = accountIds;
    }

    public AccountViewId Id { get; init; }

    public string Name { get; init; }

    /// <summary>The members, in rail order.</summary>
    public IReadOnlyList<AccountId> AccountIds { get; init; }

    /// <summary>First letter of the name, upper case (the circle's letter).</summary>
    public string Initial => Name.Length == 0 ? string.Empty : Name[..1].ToUpperInvariant();

    public bool Contains(AccountId account) => AccountIds.Contains(account);

    public bool Equals(AccountView? other) =>
        other is not null && Id == other.Id && Name == other.Name && AccountIds.SequenceEqual(other.AccountIds);

    public override int GetHashCode() => HashCode.Combine(Id, Name, AccountIds.Count);
}

public enum AccountViewError
{
    EmptyName,
    NameTooLong,
    TooFewAccounts,
    DuplicateAccounts,

    /// <summary>A member is not one of the accounts of the window.</summary>
    UnknownAccount,
    UnknownView,
}

public sealed class AccountViewException(AccountViewError error) : Exception($"Invalid view: {error}.")
{
    public AccountViewError Error { get; } = error;
}

/// <summary>Pure rules for views: validation, pruning, fallback and the JSON the data file holds.</summary>
public static class AccountViewRules
{
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = false };

    /// <summary>The name without surrounding whitespace, 1 to 40 characters.</summary>
    public static string ValidatedName(string? name)
    {
        var trimmed = (name ?? string.Empty).Trim();
        return trimmed.Length == 0
            ? throw new AccountViewException(AccountViewError.EmptyName)
            : trimmed.Length > AccountView.MaxNameLength
                ? throw new AccountViewException(AccountViewError.NameTooLong)
                : trimmed;
    }

    /// <summary>
    /// <paramref name="ids"/> in the order of <paramref name="railOrder"/>. Throws for duplicates, accounts the rail does not
    /// know, and fewer than two members.
    /// </summary>
    public static IReadOnlyList<AccountId> NormalizedMembers(IReadOnlyList<AccountId> ids, IReadOnlyList<AccountId> railOrder)
    {
        ArgumentNullException.ThrowIfNull(ids);
        ArgumentNullException.ThrowIfNull(railOrder);
        if (ids.Distinct().Count() != ids.Count)
        {
            throw new AccountViewException(AccountViewError.DuplicateAccounts);
        }

        var known = railOrder.ToHashSet();
        if (!ids.All(known.Contains))
        {
            throw new AccountViewException(AccountViewError.UnknownAccount);
        }

        if (ids.Count < AccountView.MinMembers)
        {
            throw new AccountViewException(AccountViewError.TooFewAccounts);
        }

        var own = ids.ToHashSet();
        return [.. railOrder.Where(own.Contains)];
    }

    /// <summary>Whether a stored view obeys every rule (used when reading, where there is no rail order to check against).</summary>
    public static bool IsValid(AccountView view)
    {
        ArgumentNullException.ThrowIfNull(view);
        try
        {
            return ValidatedName(view.Name) == view.Name
                && view.Id.Value.Length > 0
                && view.AccountIds.Distinct().Count() == view.AccountIds.Count
                && view.AccountIds.Count >= AccountView.MinMembers;
        }
        catch (AccountViewException)
        {
            return false;
        }
    }

    public sealed record PruneResult(IReadOnlyList<AccountView> Views, IReadOnlyList<AccountViewId> Deleted, bool MembersDropped)
    {
        public bool Changed => Deleted.Count > 0 || MembersDropped;
    }

    /// <summary>Removes from every view the accounts that are not in <paramref name="accounts"/>; a view left with fewer than two is deleted.</summary>
    public static PruneResult Prune(IReadOnlyList<AccountView> views, IReadOnlyList<AccountId> accounts)
    {
        ArgumentNullException.ThrowIfNull(views);
        ArgumentNullException.ThrowIfNull(accounts);
        var live = accounts.ToHashSet();
        var kept = new List<AccountView>();
        var deleted = new List<AccountViewId>();
        var dropped = false;
        foreach (var view in views)
        {
            var members = view.AccountIds.Where(live.Contains).ToList();
            dropped |= members.Count != view.AccountIds.Count;
            if (members.Count >= AccountView.MinMembers)
            {
                kept.Add(view with { AccountIds = members });
            }
            else
            {
                deleted.Add(view.Id);
            }
        }

        return new PruneResult(kept, deleted, dropped);
    }

    /// <summary>Where the window goes when its view is gone: the single remaining account, or "all accounts".</summary>
    public static AccountScope FallbackScope(IReadOnlyList<AccountId> accountIds)
    {
        ArgumentNullException.ThrowIfNull(accountIds);
        return accountIds.Count == 1 ? AccountScope.ForAccount(accountIds[0]) : AccountScope.All;
    }

    /// <summary>The badge of the view circle: the sum of the members' inbox unread counts (the number their own circles show).</summary>
    public static int Unread(AccountView view, IEnumerable<(AccountId Account, int Unread)> accounts)
    {
        ArgumentNullException.ThrowIfNull(view);
        ArgumentNullException.ThrowIfNull(accounts);
        return accounts.Where(item => view.Contains(item.Account)).Sum(item => item.Unread);
    }

    /// <summary>
    /// The saved views. Anything unreadable (not JSON, wrong shape, a rule broken by any view, a repeated id) reads as <c>null</c>:
    /// it is all or nothing, a view never survives partly. An empty array is a valid, empty list.
    /// </summary>
    public static IReadOnlyList<AccountView>? Decode(string? json)
    {
        if (string.IsNullOrWhiteSpace(json))
        {
            return null;
        }

        try
        {
            var stored = JsonSerializer.Deserialize<List<StoredView>>(json, Json);
            if (stored is null || stored.Any(item => item?.Id is null || item.Name is null || item.AccountIds is null || item.AccountIds.Any(id => id is null)))
            {
                return null;
            }

            var views = stored
                .Select(item => new AccountView(new AccountViewId(item.Id!), item.Name!, [.. item.AccountIds!.Select(id => new AccountId(id!))]))
                .ToList();
            return views.All(IsValid) && views.Select(view => view.Id).Distinct().Count() == views.Count ? views : null;
        }
        catch (JsonException)
        {
            return null;
        }
    }

    public static string Encode(IReadOnlyList<AccountView> views)
    {
        ArgumentNullException.ThrowIfNull(views);
        var stored = views.Select(view => new StoredView
        {
            Id = view.Id.Value,
            Name = view.Name,
            AccountIds = [.. view.AccountIds.Select(id => id.Value)],
        });
        return JsonSerializer.Serialize(stored, Json);
    }

    private sealed class StoredView
    {
        [JsonPropertyName("id")]
        public string? Id { get; set; }

        [JsonPropertyName("name")]
        public string? Name { get; set; }

        [JsonPropertyName("accountIds")]
        public List<string?>? AccountIds { get; set; }
    }
}
