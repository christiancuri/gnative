using GNative.Core.Mail;

namespace GNative.Desktop.Views;

/// <summary>
/// The saved views, kept in <c>views.json</c> (null path: in memory only). Writes are atomic: a temporary file next to the
/// target replaces it, with a few short retries when something (an antivirus scan, an indexer) holds the file. Data that cannot be
/// read reads as no views and is never overwritten: the store stays in memory for the session and
/// <see cref="IsPersistenceBlocked"/> says so.
/// </summary>
public sealed class AccountViewStore
{
    private const int Attempts = 4;
    private static readonly TimeSpan RetryDelay = TimeSpan.FromMilliseconds(40);

    private readonly string? _path;
    private List<AccountView> _views = [];

    public AccountViewStore(string? path = null)
    {
        _path = path;
        if (path is not null)
        {
            Load(path);
        }
    }

    /// <summary>The views in rail order.</summary>
    public IReadOnlyList<AccountView> Views => _views;

    /// <summary>The file existed but could not be read: nothing is written over it.</summary>
    public bool IsPersistenceBlocked { get; private set; }

    /// <summary>The last write reached the disk (always true without a path).</summary>
    public bool LastSaveSucceeded { get; private set; } = true;

    public AccountView Create(string name, IReadOnlyList<AccountId> accountIds, IReadOnlyList<AccountId> railOrder)
    {
        var view = new AccountView(AccountViewId.Generate(), AccountViewRules.ValidatedName(name), AccountViewRules.NormalizedMembers(accountIds, railOrder));
        _views.Add(view);
        Save();
        return view;
    }

    public AccountView Update(AccountViewId id, string name, IReadOnlyList<AccountId> accountIds, IReadOnlyList<AccountId> railOrder)
    {
        var index = _views.FindIndex(view => view.Id == id);
        if (index < 0)
        {
            throw new AccountViewException(AccountViewError.UnknownView);
        }

        var updated = _views[index] with { Name = AccountViewRules.ValidatedName(name), AccountIds = AccountViewRules.NormalizedMembers(accountIds, railOrder) };
        _views[index] = updated;
        Save();
        return updated;
    }

    public bool Delete(AccountViewId id)
    {
        if (_views.RemoveAll(view => view.Id == id) == 0)
        {
            return false;
        }

        Save();
        return true;
    }

    /// <summary>Removes accounts that no longer exist from every view and deletes the views left with fewer than two.</summary>
    public AccountViewRules.PruneResult Prune(IReadOnlyList<AccountId> accounts)
    {
        var result = AccountViewRules.Prune(_views, accounts);
        if (result.Changed)
        {
            _views = [.. result.Views];
            Save();
        }

        return result;
    }

    private void Load(string path)
    {
        string text;
        try
        {
            if (!File.Exists(path))
            {
                return;
            }

            text = File.ReadAllText(path);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            IsPersistenceBlocked = true;
            return;
        }

        if (AccountViewRules.Decode(text) is { } views)
        {
            _views = [.. views];
        }
        else
        {
            IsPersistenceBlocked = true;
        }
    }

    private void Save()
    {
        if (_path is null)
        {
            return;
        }

        if (IsPersistenceBlocked)
        {
            LastSaveSucceeded = false;
            return;
        }

        var json = AccountViewRules.Encode(_views);
        for (var attempt = 1; attempt <= Attempts; attempt++)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(_path))!);
                var temp = _path + ".tmp";
                File.WriteAllText(temp, json);
                if (File.Exists(_path))
                {
                    File.Replace(temp, _path, destinationBackupFileName: null);
                }
                else
                {
                    File.Move(temp, _path);
                }

                LastSaveSucceeded = true;
                return;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                if (attempt < Attempts)
                {
                    Thread.Sleep(RetryDelay);
                }
            }
        }

        LastSaveSucceeded = false;
    }
}
