using System.Globalization;

namespace BandApp.Services;

/// <summary>Date e tempi scritti in italiano, uguali in tutte le pagine.</summary>
public static class Dates
{
    public static readonly CultureInfo It = new("it-IT");

    /// <summary>"Gio 23 dic"</summary>
    public static string Short(DateTime d) => Cap(d.ToString("ddd d MMM", It));

    /// <summary>"Giovedì 23 dicembre"</summary>
    public static string Long(DateTime d) => Cap(d.ToString("dddd d MMMM", It));

    /// <summary>"tra 4 giorni", "oggi", "domani", "in corso".</summary>
    public static string Until(DateTime start, DateTime end, DateTime now)
    {
        if (start <= now && now < end) return "in corso";
        var days = (start.Date - now.Date).Days;
        return days switch { < 0 => "concluso", 0 => "oggi", 1 => "domani", < 14 => $"tra {days} giorni", < 60 => $"tra {days / 7} settimane", _ => $"tra {days / 30} mesi" };
    }

    /// <summary>"ora", "10 min", "2 h", "ieri", "3 gg", "12 dic".</summary>
    public static string Ago(DateTimeOffset when)
    {
        var t = DateTimeOffset.UtcNow - when;
        if (t.TotalMinutes < 1) return "ora";
        if (t.TotalMinutes < 60) return $"{(int)t.TotalMinutes} min";
        if (t.TotalHours < 24) return $"{(int)t.TotalHours} h";
        if (t.TotalHours < 48) return "ieri";
        return t.TotalDays < 8 ? $"{(int)t.TotalDays} gg" : when.UtcDateTime.ToString("d MMM", It);
    }

    /// <summary>Come <see cref="Ago"/> dentro una frase: "10 min fa", "ieri", "il 12 dic".</summary>
    public static string AgoLong(DateTimeOffset when) =>
        Ago(when) is var t && t is "ora" or "ieri" ? Ago(when) : (DateTimeOffset.UtcNow - when).TotalDays < 8 ? t + " fa" : "il " + t;

    private static string Cap(string s) => s.Length == 0 ? s : char.ToUpper(s[0], It) + s[1..];
}
