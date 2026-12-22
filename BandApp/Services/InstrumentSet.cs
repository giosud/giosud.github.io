using BandApp.Models;

namespace BandApp.Services;

/// <summary>
/// Gli strumenti di una banda con o senza le percussioni raggruppate. Le pagine dei brani sono sempre associate
/// agli strumenti veri; il raggruppamento cambia solo ciò che i membri scelgono e come si mostrano le parti.
/// </summary>
public sealed class InstrumentSet
{
    /// <summary>Tutte le righe, compresa la voce unica "Percussioni" (serve per i nomi).</summary>
    public List<Instrument> All { get; }
    /// <summary>Gli strumenti veri: quelli a cui si associano le pagine.</summary>
    public List<Instrument> Real { get; }
    /// <summary>La voce unica "Percussioni"; null se le percussioni non sono raggruppate.</summary>
    public Instrument? Group { get; }
    /// <summary>Gli strumenti tra cui scelgono i membri.</summary>
    public List<Instrument> Choices { get; }

    private readonly HashSet<Guid> _percussion;

    public InstrumentSet(List<Instrument> all, bool grouped)
    {
        All = all;
        Real = all.Where(i => !i.IsGroup).ToList();
        Group = grouped ? all.FirstOrDefault(i => i.IsGroup) : null;
        _percussion = all.Where(i => i.Family == Families.Percussion).Select(i => i.Id).ToHashSet();
        Choices = Group is null ? Real : Real.Where(i => !_percussion.Contains(i.Id)).Append(Group).ToList();
    }

    /// <summary>La voce che il membro vede per uno strumento: "Percussioni" per tutte le percussioni raggruppate.</summary>
    public Guid ChoiceOf(Guid instrumentId) => Group is { } g && _percussion.Contains(instrumentId) ? g.Id : instrumentId;

    public bool InGroup(Instrument? i) => Group is not null && i is not null && _percussion.Contains(i.Id);

    public string? NameOf(Guid id) => All.FirstOrDefault(i => i.Id == ChoiceOf(id))?.Name;

    /// <summary>Le scelte registrate di un membro come le vede lui: le singole percussioni diventano una voce sola.</summary>
    public (Dictionary<Guid, int?> Selected, Guid? Primary) ToChoices(IEnumerable<MemberInstrument> mine)
    {
        var rows = mine.ToList();
        var primary = rows.FirstOrDefault(x => x.IsPrimary)?.InstrumentId;
        return (rows.GroupBy(x => ChoiceOf(x.InstrumentId)).ToDictionary(g => g.Key, g => g.First().Part), primary is { } p ? ChoiceOf(p) : null);
    }

    /// <summary>
    /// Con le percussioni raggruppate, quelle con le stesse pagine dello stesso file ("Snare Drum &amp; Bass Drum")
    /// sono una parte sola, con i nomi di tutte.
    /// </summary>
    public List<PartGroup> Merge(IEnumerable<PartGroup> groups) =>
        groups.GroupBy(g => InGroup(g.Instrument) && g.HasPages ? $"{g.File!.Id}|{string.Join(",", g.Pages)}" : g.Key)
              .Select(g => g.First() with
              {
                  Rows = g.SelectMany(x => x.Rows).ToList(),
                  Label = Join(g.Select(x => x.Instrument?.Name ?? "Strumento eliminato").ToList()),
                  Section = InGroup(g.First().Instrument) && g.First().Instrument!.Id != Group!.Id ? Group.Name : null,
              }).ToList();

    private static string Join(List<string> names) =>
        names.Count == 1 ? names[0] : string.Join(", ", names.Take(names.Count - 1)) + " e " + names[^1];
}
