using GNative.Core.Mail;
using GNative.Desktop.Mail;

namespace GNative.Desktop.ViewModels;

/// <summary>One line of the account checklist of the view sheet.</summary>
public sealed class ViewEditorAccount : ObservableObject
{
    private bool _isChosen;

    public ViewEditorAccount(RailAccount account, string tintKey, bool isChosen)
    {
        Account = account;
        TintKey = tintKey;
        _isChosen = isChosen;
    }

    public RailAccount Account { get; }

    public string TintKey { get; }

    public string Initial => Account.Initial;

    public string Name => Account.Name;

    public string Email => Account.Email;

    public bool IsChosen
    {
        get => _isChosen;
        set => Set(ref _isChosen, value);
    }
}

/// <summary>
/// The view sheet (create and edit): a name and a checklist of the accounts. Save stays off until there is a name and at least two
/// accounts. No XAML types here; the dialog binds to it.
/// </summary>
public sealed class ViewEditorModel : ObservableObject
{
    private readonly MainWindowViewModel _owner;
    private string _name;
    private string? _error;

    internal ViewEditorModel(MainWindowViewModel owner, AccountView? editing, IReadOnlyList<RailAccount> accounts, Func<AccountId, string> tintKeyOf)
    {
        _owner = owner;
        Editing = editing;
        _name = editing?.Name ?? string.Empty;
        Accounts = [.. accounts.Select(account => new ViewEditorAccount(account, tintKeyOf(account.Id), editing?.Contains(account.Id) == true))];
        foreach (var account in Accounts)
        {
            account.PropertyChanged += (_, _) =>
            {
                Error = null;
                Raise(nameof(CanSave));
                Raise(nameof(ChosenText));
            };
        }
    }

    public AccountView? Editing { get; }

    public string Title => Editing is null ? "New view" : "Edit view";

    public string PrimaryText => Editing is null ? "Create" : "Save";

    public IReadOnlyList<ViewEditorAccount> Accounts { get; }

    public string Name
    {
        get => _name;
        set
        {
            if (Set(ref _name, value))
            {
                Error = null;
                Raise(nameof(CanSave));
            }
        }
    }

    public string? Error
    {
        get => _error;
        private set => Set(ref _error, value);
    }

    public string ChosenText => $"Accounts (at least {AccountView.MinMembers}): {Accounts.Count(account => account.IsChosen)} chosen";

    public bool CanSave => _name.Trim().Length > 0 && Accounts.Count(account => account.IsChosen) >= AccountView.MinMembers;

    /// <summary>Creates or saves the view. False (with <see cref="Error"/> set) when a rule fails; the sheet stays open.</summary>
    public bool TrySave()
    {
        if (!CanSave)
        {
            return false;
        }

        var chosen = Accounts.Where(account => account.IsChosen).Select(account => account.Account.Id).ToList();
        try
        {
            if (Editing is { } existing)
            {
                _owner.UpdateView(existing.Id, _name, chosen);
            }
            else
            {
                _owner.CreateView(_name, chosen);
            }

            return true;
        }
        catch (AccountViewException ex)
        {
            Error = ex.Error switch
            {
                AccountViewError.NameTooLong => $"Use at most {AccountView.MaxNameLength} characters.",
                AccountViewError.EmptyName => "Give the view a name.",
                _ => "Choose at least two accounts.",
            };
            return false;
        }
    }
}
