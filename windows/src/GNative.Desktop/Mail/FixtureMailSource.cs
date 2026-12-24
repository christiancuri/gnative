using GNative.Core.Mail;
using GNative.Desktop.Design;

namespace GNative.Desktop.Mail;

/// <summary>
/// In-memory fictional mailbox (ported from FixtureData.swift and FixtureDataSource.swift). People, companies and
/// addresses are made up; <c>.example</c> is a reserved domain.
/// </summary>
public sealed class FixtureMailSource : IMailSource
{
    public static readonly AccountId Personal = new("fixture-personal");
    public static readonly AccountId Nodo = new("fixture-nodo");
    public static readonly AccountId Atelier = new("fixture-atelier");

    /// <summary>Fixed "now" (Friday, Dec 18 2026, 10:00 UTC) so every capture looks the same.</summary>
    public static readonly DateTimeOffset FixedNow = DateTimeOffset.FromUnixTimeSeconds(1_797_588_000);

    private readonly List<Record> _records;
    private readonly List<Record> _newestFirst;
    private Tally? _tally;
    private readonly List<RailAccount> _accounts;
    private readonly Dictionary<AccountId, List<SidebarLabel>> _labels;

    private int _incoming;

    /// <summary>The hand-written mailbox of the screenshots.</summary>
    public FixtureMailSource()
        : this(null)
    {
    }

    /// <summary>
    /// With <paramref name="generatedThreads"/> the mailbox holds that many deterministic, generated conversations instead
    /// of the hand-written ones (list stress runs, <c>--threads N</c>).
    /// </summary>
    public FixtureMailSource(int? generatedThreads)
    {
        _records = generatedThreads is { } count
            ? Generate(count)
            : [.. PersonalItems().Concat(NodoItems()).Concat(AtelierItems())];
        _accounts =
        [
            new(Personal, "Personal", "lia@personal.example"),
            new(Nodo, "Nodo", "lia@nodo.example"),
            new(Atelier, "Atelier", "lia@atelier.example"),
        ];
        _labels = BuildLabels();
        _newestFirst = [.. _records];
        _newestFirst.Sort(NewestFirst);
    }

    public DateTimeOffset Now => FixedNow;

    /// <summary>The palette colour each fixture account wears in the design.</summary>
    public static AccountTint TintOf(AccountId account) => account.Value switch
    {
        "fixture-personal" => AccountPalette.Named("Tomato"),
        "fixture-nodo" => AccountPalette.Named("Blue"),
        _ => AccountPalette.Named("Citron"),
    };

    /// <summary>
    /// Test and measurement hook: a new unread conversation arrives in the inbox of <paramref name="account"/>, newer than
    /// every other one. The caller tells the view model to refresh. Returns its key.
    /// </summary>
    public ThreadKey AddIncoming(AccountId account)
    {
        _incoming++;
        var key = new ThreadKey(account, $"incoming-{_incoming}");
        var row = new ThreadRow(key, "Newsroom Desk", $"Incoming conversation {_incoming}", "Just arrived", FixedNow.AddMinutes(_incoming)) { IsUnread = true };
        var record = new Record(row, [SystemMailbox.Inbox]);
        _records.Add(record);
        var index = _newestFirst.BinarySearch(record, Comparer<Record>.Create(NewestFirst));
        _newestFirst.Insert(index < 0 ? ~index : index, record);
        _tally = null;
        return key;
    }

    public IReadOnlyList<RailAccount> Accounts()
    {
        var counts = Counts();
        return [.. _accounts.Select(account => account with { Unread = counts.UnreadInbox.GetValueOrDefault(account.Id) })];
    }

    public IReadOnlyList<MailboxItem> Mailboxes()
    {
        var counts = Counts();
        return
        [
            .. SystemMailboxInfo.All.Select(box =>
                new MailboxItem(box, [.. _accounts.Select(account => new AccountCount(account.Id, counts.Box.GetValueOrDefault((box, account.Id))))])),
        ];
    }

    public IReadOnlyList<SidebarLabel> Labels(AccountId account)
    {
        if (!_labels.TryGetValue(account, out var labels))
        {
            return [];
        }

        var counts = Counts();
        return [.. labels.Select(label => label with { Unread = counts.LabelUnread.GetValueOrDefault((account, label.Id)) })];
    }

    public void MarkInboxRead(IReadOnlyList<AccountId> accounts)
    {
        ArgumentNullException.ThrowIfNull(accounts);
        foreach (var record in _records)
        {
            if (record.Row.IsUnread && record.Boxes.Contains(SystemMailbox.Inbox) && accounts.Contains(record.Row.Key.Account))
            {
                record.Row = record.Row with { IsUnread = false };
            }
        }

        _tally = null;
    }

    public IReadOnlyList<ThreadRow> Threads(ThreadQuery query)
    {
        ArgumentNullException.ThrowIfNull(query);
        var rows = new List<ThreadRow>();
        // The master list is kept in "newest first" order, so the common query needs no sort (a store answers from its index).
        foreach (var record in _newestFirst)
        {
            if (!query.Scope.Includes(record.Row.Key.Account) || !Belongs(record, query.Mailbox))
            {
                continue;
            }

            var row = record.Row;
            var keep = query.Filter switch
            {
                ListFilter.Unread => row.IsUnread,
                ListFilter.Starred => row.IsStarred,
                ListFilter.HasFiles => row.HasAttachment,
                _ => true,
            };
            if (keep)
            {
                rows.Add(row);
            }
        }

        if (query.Sort == ListSort.Oldest)
        {
            rows.Sort((left, right) => ThreadRow.ListOrder(left, right, oldestFirst: true));
        }

        return rows;
    }

    private static int NewestFirst(Record left, Record right) => ThreadRow.ListOrder(left.Row, right.Row);

    /// <summary>Counters of the sidebar and the rail, computed in one pass and kept until a conversation arrives.</summary>
    private Tally Counts()
    {
        if (_tally is { } cached)
        {
            return cached;
        }

        var tally = new Tally();
        foreach (var record in _records)
        {
            var account = record.Row.Key.Account;
            var unread = record.Row.IsUnread;
            foreach (var box in record.Boxes)
            {
                var add = box switch
                {
                    SystemMailbox.Inbox => unread ? 1 : 0,
                    SystemMailbox.Spam or SystemMailbox.Starred or SystemMailbox.Snoozed or SystemMailbox.Drafts => 1,
                    _ => 0,
                };
                tally.Box[(box, account)] = tally.Box.GetValueOrDefault((box, account)) + add;
                if (box == SystemMailbox.Inbox && unread)
                {
                    tally.UnreadInbox[account] = tally.UnreadInbox.GetValueOrDefault(account) + 1;
                }
            }

            if (unread)
            {
                foreach (var label in record.LabelIds)
                {
                    tally.LabelUnread[(account, label)] = tally.LabelUnread.GetValueOrDefault((account, label)) + 1;
                }
            }
        }

        _tally = tally;
        return tally;
    }

    private sealed class Tally
    {
        public Dictionary<(SystemMailbox Box, AccountId Account), int> Box { get; } = [];

        public Dictionary<AccountId, int> UnreadInbox { get; } = [];

        public Dictionary<(AccountId Account, string Label), int> LabelUnread { get; } = [];
    }

    private static bool Belongs(Record record, MailboxSelection mailbox) => mailbox switch
    {
        MailboxSelection.SystemBox { Mailbox: SystemMailbox.AllMail } =>
            !record.Boxes.Contains(SystemMailbox.Spam) && !record.Boxes.Contains(SystemMailbox.Trash),
        MailboxSelection.SystemBox box => record.Boxes.Contains(box.Mailbox),
        MailboxSelection.LabelBox label => record.Row.Key.Account == label.Account && record.LabelIds.Contains(label.LabelId),
        _ => false,
    };

    // Content

    private static readonly string[] FirstNames = ["Ada", "Bruno", "Carla", "Davi", "Elisa", "Fabio", "Gina", "Hugo", "Iris", "Jonas", "Kira", "Luca"];
    private static readonly string[] LastNames = ["Marlow", "Okafor", "Pereira", "Quintela", "Rosas", "Silvano", "Tavares", "Ueda", "Valente", "Wexler"];
    private static readonly string[] Services = ["Pixwave", "Linearly", "Notebook", "Deploybot", "Statuspage"];
    private static readonly string[] Topics = ["roadmap", "invoice", "contract", "launch plan", "design review", "travel", "budget", "hiring", "incident", "offsite"];

    /// <summary>
    /// N deterministic conversations across the three accounts, all in the inbox, one every three minutes going back from
    /// <see cref="FixedNow"/>. Every row state of the design shows up at a fixed rhythm (unread, attachment, starred, pinned,
    /// sign-in code, several messages, automatic sender, snoozed, scheduled, draft). Names are made up.
    /// </summary>
    private static List<Record> Generate(int count)
    {
        var records = new List<Record>(count);
        string[] prefixes = ["p-g", "n-g", "a-g"];
        AccountId[] accounts = [Personal, Nodo, Atelier];
        string[][] labelIds = [["apt", "family", "receipts", "travel"], ["clients", "hiring", "incidents", "invoices"], ["logos", "moodboards", "invoices", "prospects"]];
        for (var i = 0; i < count; i++)
        {
            var slot = i % 3;
            var automatic = i % 7 == 0;
            var sender = automatic ? Services[(i / 7) % Services.Length] : $"{FirstNames[i % FirstNames.Length]} {LastNames[(i / FirstNames.Length) % LastNames.Length]}";
            var topic = Topics[(i / 3) % Topics.Length];
            var row = new ThreadRow(
                new ThreadKey(accounts[slot], $"{prefixes[slot]}{i}"),
                sender,
                $"{char.ToUpperInvariant(topic[0])}{topic[1..]} update {i}",
                i % 5 == 0 ? string.Empty : $"Notes for item {i}, please have a look",
                FixedNow.AddMinutes(-3 * i))
            {
                MessageCount = i % 6 == 1 ? 2 + (i % 5) : 1,
                IsUnread = i % 4 == 0,
                HasAttachment = i % 9 == 0,
                IsStarred = i % 11 == 0,
                IsPinned = i % 997 == 0,
                IsAutomatic = automatic,
                Code = i % 101 == 0 ? (100_000 + (i % 900_000)).ToString(System.Globalization.CultureInfo.InvariantCulture) : null,
                SnoozedUntil = i % 211 == 0 ? At(-1, 8, 0) : null,
                ScheduledAt = i % 307 == 0 ? At(-1, 9, 30) : null,
                IsDraft = i % 401 == 0,
            };
            var boxes = new HashSet<SystemMailbox> { SystemMailbox.Inbox };
            if (row.IsStarred)
            {
                boxes.Add(SystemMailbox.Starred);
            }

            records.Add(new Record(row, boxes) { LabelIds = [labelIds[slot][(i / 3) % labelIds[slot].Length]] });
        }

        return records;
    }

    private static DateTimeOffset At(int daysAgo, int hour, int minute) =>
        new(FixedNow.UtcDateTime.Date.AddDays(-daysAgo).AddHours(hour).AddMinutes(minute), TimeSpan.Zero);

    private static Dictionary<AccountId, List<SidebarLabel>> BuildLabels() => new()
    {
        [Personal] =
        [
            new(Personal, "apt", "Apartment hunt", "#FF6A4D", IsFavorite: true),
            new(Personal, "family", "Family", "#FF9447"),
            new(Personal, "receipts", "Receipts", "#A58BFF"),
            new(Personal, "travel", "Travel", "#3CC8C8"),
        ],
        [Nodo] =
        [
            new(Nodo, "clients", "Clients", "#5AA2FF"),
            new(Nodo, "fintrix", "Fintrix", "#4FD17A", Depth: 1),
            new(Nodo, "lumen", "Lumen", "#A58BFF", Depth: 1),
            new(Nodo, "hiring", "Hiring", "#F5B83D"),
            new(Nodo, "incidents", "Incidents", "#FF6A4D"),
            new(Nodo, "invoices", "Invoices", "#3CC8C8"),
            new(Nodo, "oncall", "On-call", "#F27CB1"),
            new(Nodo, "releases", "Releases", "#A3B1C6"),
            new(Nodo, "newsletters", "Newsletters", "#7C8CFF"),
        ],
        [Atelier] =
        [
            new(Atelier, "logos", "Logos", "#E8CF3A"),
            new(Atelier, "moodboards", "Moodboards", "#C77DFF"),
            new(Atelier, "invoices", "Invoices", "#4FD1A1"),
            new(Atelier, "prospects", "Prospects", "#FF6F91"),
            new(Atelier, "archive", "Past clients", "#A3B1C6"),
        ],
    };

    private static Item Make(string id, string sender, string subject, string snippet, DateTimeOffset at)
    {
        var account = id[..2] switch
        {
            "p-" => Personal,
            "n-" => Nodo,
            _ => Atelier,
        };
        return new Item(new Record(new ThreadRow(new ThreadKey(account, id), sender, subject, snippet, at), [SystemMailbox.Inbox]));
    }

    private static IEnumerable<Record> PersonalItems() => new[]
    {
        Make("p-viewing", "Marina Sales", "Viewing confirmed: Rua Harmonia 412", "Saturday 10:30", At(0, 9, 12)).Count(3).Attach().Labels("apt"),
        Make("p-code", "Pixwave", "Your sign-in code", string.Empty, At(0, 8, 20)).Code("482 913").Auto(),
        Make("p-bank", "Nubank", "Your December statement is ready", "Due Dec 28", At(1, 18, 2)).Unread().Auto().Labels("receipts"),
        Make("p-dad", "Dad", "Christmas lunch", "Bring the pudim. Aunt C\u00e9lia confirmed.", At(1, 11, 15)).Count(2).Labels("family"),
        Make("p-flight", "LATAM Airlines", "Check-in open: GRU \u2192 FLN", "LA3314, Dec 23 at 07:40", At(2, 14, 5)).Unread().Auto().Labels("travel"),
        Make("p-docs", "Marina Sales", "Rua Harmonia 412: documents checklist", string.Empty, At(5, 10, 30))
            .Boxes(SystemMailbox.Snoozed).Labels("apt").Snoozed(At(-1, 8, 0)),
        Make("p-docs2", "Marina Sales", "Rua Harmonia 412: documents checklist", "Bring an ID and pay stubs", At(6, 16, 2))
            .Boxes(SystemMailbox.AllMail).Labels("apt"),
        Make("p-sent", "To Marina Sales", "Re: Pinheiros options, Harmonia first", string.Empty, At(6, 9, 5)).Count(2).Boxes(SystemMailbox.Sent),
        Make("p-dad2", "Dad", "Re: the Harmonia place", string.Empty, At(9, 20, 0)).Count(4).Boxes(SystemMailbox.AllMail).Labels("family"),
        Make("p-spam", "Prize Desk", "You may already have won", string.Empty, At(1, 3, 3)).Boxes(SystemMailbox.Spam).Auto(),
    }.Select(item => item.Record);

    private static IEnumerable<Record> NodoItems() => new[]
    {
        Make("n-roadmap", "Tom\u00e1s Rey", "Q1 roadmap: your cut by Tuesday", "Two items unowned", At(0, 8, 47)).Unread().Important(),
        Make("n-pr", "GitHub", "[nodo/api] Fix token refresh race", "ana-b approved", At(0, 8, 20)).Count(4).Unread().Auto(),
        Make("n-linear", "Linear", "5 issues assigned to you", "API-412, API-409, API-398", At(1, 14, 30)).Unread().Auto(),
        Make("n-vercel", "Vercel", "Deploy failed: nodo-dashboard", "Build exited with code 1", At(1, 10, 12)).Auto().Labels("releases"),
        Make("n-incident", "Ana Bessa", "Incident review: webhook delays", "Timeline attached", At(2, 11, 34))
            .Count(6).Attach().Star().Pin().Labels("incidents").Important(),
        Make("n-cal", "Google Calendar", "Invitation: Q1 planning, Mon 10:00", "Tom\u00e1s Rey invited you", At(2, 9, 0)).Auto(),
        Make("n-contract", "Rui Lobo", "Re: Contract renewal, Fintrix", "Legal is fine with clause 7", At(3, 18, 20))
            .Count(3).Attach().Labels("clients", "fintrix"),
        Make("n-sentry", "Sentry", "12 new errors in nodo-api", "TokenExpiredError in refresh.ts", At(3, 7, 40)).Auto().Labels("oncall"),
        Make("n-offsite", "Tom\u00e1s Rey", "Offsite dates", "Feb 9 to 11 works for most", At(4, 15, 12)).Count(2),
        Make("n-notion", "Notion", "Weekly digest: 14 pages updated", "API guidelines, On-call", At(4, 8, 0)).Auto().Labels("newsletters"),
        Make("n-hiring", "Clara Mota", "Hiring: backend candidate debrief", "Strong on systems", At(5, 12, 5)).Attach().Labels("hiring"),
    }.Select(item => item.Record);

    private static IEnumerable<Record> AtelierItems() => new[]
    {
        Make("a-logo", "Joana Prado", "Re: Logo round 2", "Option B, can the mark sit tighter?", At(0, 7, 58)).Count(2).Unread().Attach().Labels("logos"),
        Make("a-spam", "Prize Desk", "You may already have won", string.Empty, At(1, 3, 3)).Boxes(SystemMailbox.Spam).Labels("SPAM").Auto(),
        Make("a-stripe", "Stripe", "Payout of R$ 6.400,00 is on its way", "Arrives Dec 22", At(1, 9, 40)).Auto().Labels("invoices"),
        Make("a-invoice", "Joana Prado", "Invoice #031 paid", "Sent via Pix this morning, thanks!", At(2, 16, 30)).Labels("invoices"),
        Make("a-scheduled", "To Joana Prado", "Invoice #032", string.Empty, At(0, 6, 0)).Boxes(SystemMailbox.Sent).Labels("invoices").Scheduled(At(-1, 8, 0)),
        Make("a-draft", "To Joana Prado", "Logo round 3: tighter mark", string.Empty, At(0, 9, 55)).Boxes(SystemMailbox.Drafts).Labels("logos").Draft(),
        Make("a-mood", "Joana Prado", "Mood board: Harmonia palette", string.Empty, At(20, 13, 0)).Boxes(SystemMailbox.AllMail).Labels("moodboards"),
    }.Select(item => item.Record);

    private sealed class Record(ThreadRow row, HashSet<SystemMailbox> boxes)
    {
        public ThreadRow Row { get; set; } = row;

        public HashSet<SystemMailbox> Boxes { get; } = boxes;

        public HashSet<string> LabelIds { get; set; } = [];

        public bool IsImportant { get; set; }
    }

    /// <summary>Chained builder for one fictional conversation.</summary>
    private sealed class Item(Record record)
    {
        public Record Record { get; } = record;

        public Item Count(int value) => Change(row => row with { MessageCount = value });

        public Item Unread() => Change(row => row with { IsUnread = true });

        public Item Attach() => Change(row => row with { HasAttachment = true });

        public Item Star()
        {
            Record.Boxes.Add(SystemMailbox.Starred);
            return Change(row => row with { IsStarred = true });
        }

        public Item Pin() => Change(row => row with { IsPinned = true });

        public Item Auto() => Change(row => row with { IsAutomatic = true });

        public Item Code(string value) => Change(row => row with { Code = value });

        public Item Draft() => Change(row => row with { IsDraft = true });

        public Item Snoozed(DateTimeOffset until) => Change(row => row with { SnoozedUntil = until });

        public Item Scheduled(DateTimeOffset at) => Change(row => row with { ScheduledAt = at });

        public Item Important()
        {
            Record.IsImportant = true;
            return this;
        }

        public Item Labels(params string[] ids)
        {
            Record.LabelIds = [.. ids];
            return this;
        }

        public Item Boxes(params SystemMailbox[] values)
        {
            Record.Boxes.Clear();
            Record.Boxes.UnionWith(values);
            return this;
        }

        private Item Change(Func<ThreadRow, ThreadRow> change)
        {
            Record.Row = change(Record.Row);
            return this;
        }
    }
}
