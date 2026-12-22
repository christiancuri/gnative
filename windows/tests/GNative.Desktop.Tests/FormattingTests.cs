using GNative.Core.Mail;
using GNative.Desktop.Mail;

namespace GNative.Desktop.Tests;

public class FormattingTests
{
    private static readonly TimeZoneInfo Utc = TimeZoneInfo.Utc;

    // Friday, Dec 18 2026, 10:00 UTC: the week started on Monday Dec 14.
    private static readonly DateTimeOffset Now = FixtureMailSource.FixedNow;

    private static DateTimeOffset Day(int month, int day, int hour = 12, int minute = 0) =>
        new(2026, month, day, hour, minute, 0, TimeSpan.Zero);

    [Fact]
    public void FixedNowIsFridayDecember18()
    {
        Assert.Equal(new DateTime(2026, 12, 18, 10, 0, 0, DateTimeKind.Utc), Now.UtcDateTime);
        Assert.Equal(DayOfWeek.Friday, Now.DayOfWeek);
    }

    [Theory]
    [InlineData(18, 0, "Today")]
    [InlineData(17, 23, "Yesterday")]
    [InlineData(15, 9, "Earlier this week")]
    [InlineData(14, 0, "Earlier this week")]
    [InlineData(13, 23, "Earlier")]
    public void GroupsByDay(int day, int hour, string title) =>
        Assert.Equal(title, ThreadGrouper.Title(Day(12, day, hour), Now, Utc));

    [Fact]
    public void YesterdayWinsOverEarlierThisWeekOnAMonday()
    {
        var monday = Day(12, 14, 9);
        Assert.Equal("Yesterday", ThreadGrouper.Title(Day(12, 13, 20), monday, Utc));
        Assert.Equal("Earlier", ThreadGrouper.Title(Day(12, 12, 20), monday, Utc));
    }

    [Fact]
    public void SectionsFollowAFixedOrderWhateverTheFirstRowIs()
    {
        var old = Row("old", Day(11, 1));
        var today = Row("today", Day(12, 18, 8));
        var yesterday = Row("yesterday", Day(12, 17));

        var newest = ThreadGrouper.Sections([old, yesterday, today], Now, Utc, newestFirst: true);
        Assert.Equal(["Today", "Yesterday", "Earlier"], newest.Select(section => section.Title));

        var oldest = ThreadGrouper.Sections([today, old], Now, Utc, newestFirst: false);
        Assert.Equal(["Earlier", "Today"], oldest.Select(section => section.Title));
    }

    [Theory]
    [InlineData(18, 9, 12, "09:12")]
    [InlineData(17, 18, 2, "Thu")]
    [InlineData(14, 8, 0, "Mon")]
    [InlineData(13, 8, 0, "Dec 13")]
    public void ShortTextOfARow(int day, int hour, int minute, string expected) =>
        Assert.Equal(expected, ThreadDateFormatter.Text(Day(12, day, hour, minute), Now, Utc));

    [Fact]
    public void FutureTextNamesTodayAndTomorrow()
    {
        Assert.Equal("Today 15:30", ThreadDateFormatter.FutureText(Day(12, 18, 15, 30), Now, Utc));
        Assert.Equal("Tomorrow 08:00", ThreadDateFormatter.FutureText(Day(12, 19, 8), Now, Utc));
        Assert.Equal("Dec 22 08:00", ThreadDateFormatter.FutureText(Day(12, 22, 8), Now, Utc));
    }

    [Fact]
    public void LocalTimeZoneMovesTheDayBoundary()
    {
        var zone = TimeZoneInfo.CreateCustomTimeZone("test", TimeSpan.FromHours(-8), "test", "test");
        // 03:00 UTC on Dec 18 is still Dec 17 in UTC-8.
        Assert.Equal("Yesterday", ThreadGrouper.Title(Day(12, 18, 3), Now, zone));
    }

    [Theory]
    [InlineData(0, null)]
    [InlineData(-3, null)]
    [InlineData(1, "1")]
    [InlineData(99, "99")]
    [InlineData(100, "99+")]
    public void CountsAreCappedAtNinetyNine(int count, string? expected) =>
        Assert.Equal(expected, Counts.Capped(count));

    [Fact]
    public void InitialsAreUpToTwoLettersOfTheSender()
    {
        Assert.Equal("MS", Row("a", Now, "Marina Sales").Initials);
        Assert.Equal("D", Row("a", Now, "Dad").Initials);
        Assert.Equal("TR", Row("a", Now, "Tom\u00e1s Rey").Initials);
        Assert.Equal("TM", Row("a", Now, "To Marina Sales").Initials);
        Assert.Equal(string.Empty, Row("a", Now, "42").Initials);
    }

    [Fact]
    public void ListOrderPutsPinnedFirstThenNewestWithAStableTieBreak()
    {
        var account = new AccountId("x");
        ThreadRow Make(string id, DateTimeOffset date, bool pinned = false) =>
            new(new ThreadKey(account, id), "s", "subject", string.Empty, date) { IsPinned = pinned };
        var rows = new List<ThreadRow>
        {
            Make("b", Day(12, 17)),
            Make("a", Day(12, 17)),
            Make("pinned-old", Day(11, 1), pinned: true),
            Make("new", Day(12, 18)),
        };
        rows.Sort((l, r) => ThreadRow.ListOrder(l, r));
        Assert.Equal(["pinned-old", "new", "a", "b"], rows.Select(row => row.Key.ThreadId));
        rows.Sort((l, r) => ThreadRow.ListOrder(l, r, oldestFirst: true));
        Assert.Equal(["pinned-old", "a", "b", "new"], rows.Select(row => row.Key.ThreadId));
    }

    private static ThreadRow Row(string id, DateTimeOffset date, string sender = "Sender") =>
        new(new ThreadKey(new AccountId("x"), id), sender, "Subject", string.Empty, date);
}
