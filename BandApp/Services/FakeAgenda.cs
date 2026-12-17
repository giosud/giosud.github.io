using BandApp.Models;

namespace BandApp.Services;

/// <summary>Evento dell'agenda.</summary>
public record AgendaEvent(Guid BandId, string BandName, string Kind, string Title, DateTime Start, DateTime End, string Place, int Going, int Total);

/// <summary>
/// DATI DI ESEMPIO: l'agenda vera (eventi, presenze) non è ancora implementata.
/// Per ogni banda genera due eventi futuri, calcolati a partire da oggi.
/// </summary>
public static class FakeAgenda
{
    public static List<AgendaEvent> For(IEnumerable<MyBand> bands)
    {
        var today = DateTime.Today;
        var list = new List<AgendaEvent>();
        var n = 0;
        foreach (var b in bands)
        {
            var friday = NextDay(today, DayOfWeek.Friday, 1);
            var saturday = NextDay(today, DayOfWeek.Saturday, 2);
            list.Add(new(b.Id, b.Name, AgendaKinds.Rehearsal, "Prova settimanale", friday.AddHours(21), friday.AddHours(23), "Sala prove", 12, 19));
            list.Add(new(b.Id, b.Name, AgendaKinds.Performance, "Concerto in piazza", saturday.AddHours(18), saturday.AddHours(20), "Piazza del Comune", 15, 19));
            n++;
        }
        return list.OrderBy(e => e.Start).ToList();
    }

    /// <summary>Primo giorno della settimana richiesto da domani in poi, almeno dopo "dopoGiorni" giorni.</summary>
    private static DateTime NextDay(DateTime from, DayOfWeek day, int dopoGiorni)
    {
        var d = from.AddDays(Math.Min(dopoGiorni, 8));
        while (d.DayOfWeek != day) d = d.AddDays(1);
        return d;
    }
}

public static class AgendaKinds
{
    public const string Performance = "Esibizione";
    public const string Rehearsal = "Prova";
    public const string Other = "Altro";
}
