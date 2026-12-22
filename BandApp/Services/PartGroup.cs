using BandApp.Models;

namespace BandApp.Services;

/// <summary>Le pagine di uno strumento in un file PDF del brano (un brano può avere più file).</summary>
public sealed record PartGroup(string Key, Instrument? Instrument, PieceFile? File, List<PiecePart> Rows, List<int> Pages)
{
    /// <summary>Nome della parte: lo strumento, o più percussioni con le stesse pagine.</summary>
    public string Label { get; init; } = Instrument?.Name ?? "Strumento eliminato";

    /// <summary>"Percussioni" se la parte appartiene alle percussioni raggruppate.</summary>
    public string? Section { get; init; }

    /// <summary>Per i nomi dei file: "Percussioni - Timpani".</summary>
    public string FileLabel => Section is null || Label.StartsWith(Section, StringComparison.OrdinalIgnoreCase) ? Label : $"{Section} - {Label}";

    public bool HasPages => File is not null && Pages.Count > 0;

    /// <summary>Pagine scritte a gruppi: "1-2, 5".</summary>
    public string Ranges
    {
        get
        {
            var runs = new List<string>();
            for (var i = 0; i < Pages.Count;)
            {
                var j = i;
                while (j + 1 < Pages.Count && Pages[j + 1] == Pages[j] + 1) j++;
                runs.Add(i == j ? Pages[i].ToString() : $"{Pages[i]}-{Pages[j]}");
                i = j + 1;
            }
            return string.Join(", ", runs);
        }
    }

    /// <summary>Un gruppo per ogni strumento e file: prima la partitura del direttore, poi per famiglia e nome.</summary>
    public static List<PartGroup> Build(IEnumerable<PiecePart> parts, List<Instrument> instruments, List<PieceFile> files) =>
        Sort(parts.GroupBy(p => (p.InstrumentId, p.FileId)).Select(g =>
        {
            var pages = g.Where(p => p.PageFrom is not null)
                         .SelectMany(p => Enumerable.Range(p.PageFrom!.Value, (p.PageTo ?? p.PageFrom.Value) - p.PageFrom.Value + 1))
                         .Distinct().OrderBy(x => x).ToList();
            return new PartGroup(g.Key.InstrumentId + "|" + g.Key.FileId, instruments.FirstOrDefault(i => i.Id == g.Key.InstrumentId),
                                 files.FirstOrDefault(f => f.Id == g.Key.FileId), g.ToList(), pages);
        }));

    public static List<PartGroup> Sort(IEnumerable<PartGroup> groups) =>
        groups.OrderBy(g => g.Instrument?.Name.Contains("diretto", StringComparison.OrdinalIgnoreCase) == true ? 0 : 1)
              .ThenBy(g => g.Instrument is { } i ? Families.Order(i.Family) : 99)
              .ThenBy(g => g.Instrument?.Name ?? "", Comparer<string>.Create(InstrumentSort.Compare))
              .ThenBy(g => g.File?.Name ?? "").ToList();
}
