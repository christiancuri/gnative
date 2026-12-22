namespace GNative.Core.Mail;

/// <summary>Stable id of an account (never its position in the rail, never its email address).</summary>
public readonly record struct AccountId(string Value)
{
    public override string ToString() => Value;
}

/// <summary>A conversation, by stable id: the account plus the thread id (HANDOFF: selection is never by position).</summary>
public readonly record struct ThreadKey(AccountId Account, string ThreadId);
