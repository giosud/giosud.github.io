using BandApp.Models;
using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Report della scuola in Excel, usati dalle pagine Presenze, Andamento e Nuovo anno.</summary>
public static class SchoolExcel
{
    /// <summary>Andamento: una riga per allievo e classe, tutti i voti per data e, se le classi sono più di una, il riepilogo. Mai le note private.</summary>
    public static Task TrendAsync(IJSRuntime js, List<SchoolTrend> rows, SchoolSettings limits, string what, DateOnly today)
    {
        static object Avg(decimal? a) => a is { } x ? Math.Floor(x * 10) / 10 : "";
        var trend = new List<object[]> { new object[] { "Allievo", "Classe", "Insegnante", "Voti", "Media", "Giudizio", "Ultimo voto", "Tendenza", "Assenze %", "Segnalazioni" } };
        trend.AddRange(rows.OrderBy(r => r.Student).ThenBy(r => r.ClassLabel).Select(r => new object[]
        {
            r.Student, r.ClassLabel, r.Teacher ?? "", r.Grades.Count, Avg(r.Average), r.Average is { } a ? Judgements.Of(a) : "", r.Grades.LastOrDefault()?.Value ?? (object)"",
            r.Tendency(limits), r.AbsencePercent ?? (object)"", string.Join(", ", r.Alerts(limits).Select(x => x.Title)),
        }));
        var grades = new List<object[]> { new object[] { "Data", "Allievo", "Classe", "Voto", "Giudizio", "Prova", "Commento", "Visibile all'allievo" } };
        grades.AddRange(rows.SelectMany(r => r.Grades.Select(g => (r, g))).OrderBy(x => x.g.Date).ThenBy(x => x.r.Student).Select(x => new object[]
        {
            x.g.Date.ToString("dd/MM/yyyy"), x.r.Student, x.r.ClassLabel, x.g.Value, Judgements.Of(x.g.Value), Judgements.Kind(x.g.Kind), x.g.Comment ?? "", x.g.Visible ? "sì" : "no",
        }));
        var sheets = new List<object> { new { name = "Andamento", rows = trend }, new { name = "Voti", rows = grades } };
        if (rows.Select(r => r.ClassId).Distinct().Count() > 1)
        {
            var perClass = new List<object[]> { new object[] { "Classe", "Insegnante", "Allievi", "Voti", "Media", "Da seguire" } };
            perClass.AddRange(rows.GroupBy(r => r.ClassId).OrderBy(g => g.First().ClassLabel).Select(g =>
            {
                var all = g.SelectMany(r => r.Grades).ToList();
                return new object[] { g.First().ClassLabel, g.First().Teacher ?? "", g.Count(), all.Count, Avg(all.Count == 0 ? null : all.Average(x => (decimal)x.Value)), g.Count(r => r.Alerts(limits).Count > 0) };
            }));
            sheets.Insert(0, new { name = "Per classe", rows = perClass });
        }
        return SaveAsync(js, $"andamento scuola {what} {today:yyyy-MM-dd}", sheets);
    }

    private static (int Held, int Present, int Late, int Justified, int Unjustified, int Percent) Count(IEnumerable<SchoolReportRow> r) => Attendances.Count(r.Select(x => (x.Status, x.Justified)));

    /// <summary>Presenze: riepilogo per allievo e lezione per lezione; con perClass anche una riga per classe.</summary>
    public static Task AttendanceAsync(IJSRuntime js, List<SchoolReportRow> rows, string what, DateOnly from, DateOnly to, bool perClass)
    {
        var summary = new List<object[]> { new object[] { "Allievo", "Classe", "Lezioni", "Presenze", "Di cui in ritardo", "Assenze giustificate", "Assenze da giustificare", "Frequenza %" } };
        summary.AddRange(rows.GroupBy(r => (r.StudentId, r.Student, Class: $"{r.Course} {r.Class}")).OrderBy(g => g.Key.Student).ThenBy(g => g.Key.Class).Select(g =>
        {
            var c = Count(g);
            return new object[] { g.Key.Student, g.Key.Class, c.Held, c.Present, c.Late, c.Justified, c.Unjustified, c.Percent };
        }));
        var detail = new List<object[]> { new object[] { "Data", "Dalle", "Alle", "Corso", "Classe", "Tipo", "Insegnante", "Allievo", "Presenza", "Motivo" } };
        detail.AddRange(rows.Select(r => new object[]
        {
            r.Date.ToString("dd/MM/yyyy"), r.Start, r.End, r.Course, r.Class, r.Individual ? "Individuale" : "Gruppo", r.Teacher ?? "", r.Student, Attendances.Label(r.Status, r.Justified), r.Reason ?? "",
        }));
        var sheets = new List<object> { new { name = "Riepilogo", rows = summary }, new { name = "Lezioni", rows = detail } };
        if (perClass)
        {
            var classes = new List<object[]> { new object[] { "Classe", "Insegnante", "Allievi", "Lezioni", "Assenze giustificate", "Assenze da giustificare", "Frequenza %" } };
            classes.AddRange(rows.GroupBy(r => (r.ClassId, Label: $"{r.Course} {r.Class}")).OrderBy(g => g.Key.Label).Select(g =>
            {
                var c = Count(g);
                return new object[] { g.Key.Label, g.First().Teacher ?? "", g.Select(r => r.StudentId).Distinct().Count(), g.Select(r => r.LessonId).Distinct().Count(), c.Justified, c.Unjustified, c.Percent };
            }));
            sheets.Insert(0, new { name = "Per classe", rows = classes });
        }
        return SaveAsync(js, $"presenze scuola {what} {from:yyyy-MM-dd} {to:yyyy-MM-dd}", sheets);
    }

    private static async Task SaveAsync(IJSRuntime js, string name, List<object> sheets)
    {
        name = string.Join('-', string.Concat(name.Where(ch => char.IsLetterOrDigit(ch) || ch is ' ' or '-')).Split(' ', StringSplitOptions.RemoveEmptyEntries));
        await using var module = await js.InvokeAsync<IJSObjectReference>("import", "./js/excel.js");
        await module.InvokeVoidAsync("downloadXlsxSheets", name + ".xlsx", sheets);
    }
}
