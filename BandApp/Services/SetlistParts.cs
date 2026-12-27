using BandApp.Models;

namespace BandApp.Services;

/// <summary>Un brano della scaletta con le parti che hanno pagine.</summary>
public sealed record SetlistPiece(int Number, Piece Piece, List<SetlistPart> Parts);

/// <summary>Una singola parte da scaricare: brano + strumento + file. <c>ChoiceId</c> è la voce di «Tutti i brani» a cui appartiene.</summary>
public sealed record SetlistPart(string Key, Guid PieceId, Guid ChoiceId, PartGroup Group);

/// <summary>Uno strumento in tutta la scaletta: le sue parti e i brani in cui manca.</summary>
public sealed record SetlistInstrument(Guid Id, string Name, string Family, string? Icon, List<SetlistPart> Parts, List<SetlistPiece> Missing, List<string> Names)
{
    /// <summary>Un brano può avere la stessa parte in più file: conta una volta.</summary>
    public int PieceCount => Parts.Select(p => p.PieceId).Distinct().Count();
}

/// <summary>Un file dello zip: la cartella del brano, il nome e la parte da cui si ricava.</summary>
public sealed record ZipEntry(SetlistPiece Piece, string Folder, string FileName, SetlistPart Part);

/// <summary>
/// Le parti dei brani di un evento e quelle scelte per lo zip. La selezione è una sola: «Tutti i brani» e
/// «Brano per brano» sono due modi di vederla.
/// </summary>
public sealed class SetlistParts
{
    /// <summary>Nell'ordine della scaletta.</summary>
    public List<SetlistPiece> Pieces { get; }
    /// <summary>Per famiglia e nome. Le percussioni raggruppate sono la sola voce «Percussioni», come per i membri.</summary>
    public List<SetlistInstrument> Instruments { get; }

    private readonly HashSet<string> _selected = new();

    public SetlistParts(InstrumentSet set, IEnumerable<EventPiece> setlist, List<Piece> pieces, List<PiecePart> parts, List<PieceFile> files)
    {
        Pieces = setlist.Select((s, i) => (Number: i + 1, Piece: pieces.FirstOrDefault(p => p.Id == s.PieceId)))
            .Where(x => x.Piece is not null)
            .Select(x => new SetlistPiece(x.Number, x.Piece!,
                set.Merge(PartGroup.Build(parts.Where(p => p.PieceId == x.Piece!.Id), set.All, files.Where(f => f.PieceId == x.Piece!.Id).ToList()))
                   .Where(g => g.HasPages)
                   .Select(g => new SetlistPart($"{x.Piece!.Id}|{g.Key}", x.Piece.Id, set.ChoiceOf(g.Rows[0].InstrumentId), g)).ToList()))
            .ToList();

        Instruments = InstrumentSort.ByFamily(
            Pieces.SelectMany(p => p.Parts).GroupBy(p => p.ChoiceId).Select(g =>
            {
                var i = set.All.FirstOrDefault(x => x.Id == g.Key);
                var inside = set.All.Where(x => set.ChoiceOf(x.Id) == g.Key);
                return new SetlistInstrument(g.Key, i?.Name ?? "Strumento eliminato", i?.Family ?? Families.Other, i?.Icon, g.ToList(),
                    Pieces.Where(p => p.Parts.All(x => x.ChoiceId != g.Key)).ToList(),
                    inside.SelectMany(x => x.Aliases.Prepend(x.Name)).ToList());
            }), i => i.Family, i => i.Name).SelectMany(f => f.Items).ToList();
    }

    // ---------- Selezione ----------

    public bool IsSelected(SetlistPart p) => _selected.Contains(p.Key);
    public int CountSelected(IEnumerable<SetlistPart> parts) => parts.Count(IsSelected);
    public int SelectedCount => _selected.Count;
    public int SelectedPieceCount => Pieces.Count(p => p.Parts.Any(IsSelected));

    /// <summary>Tutte (true), nessuna (false) o solo alcune (null).</summary>
    public bool? State(IReadOnlyCollection<SetlistPart> parts)
    {
        var n = CountSelected(parts);
        return n == 0 ? false : n == parts.Count ? true : null;
    }

    /// <summary>Sceglie tutte le parti indicate; se erano già tutte scelte, le toglie.</summary>
    public void Toggle(IReadOnlyCollection<SetlistPart> parts)
    {
        var on = State(parts) != true;
        foreach (var p in parts) { if (on) _selected.Add(p.Key); else _selected.Remove(p.Key); }
    }

    public void Clear() => _selected.Clear();

    // ---------- Ricerca ----------

    private static bool Has(string? text, string q) => text?.Contains(q, StringComparison.OrdinalIgnoreCase) == true;

    /// <summary>Strumenti trovati per nome o nome alternativo; «timpani» trova anche le percussioni raggruppate.</summary>
    public List<SetlistInstrument> FindInstruments(string search)
    {
        var q = search.Trim();
        return q.Length == 0 ? Instruments : Instruments.Where(i => Has(i.Name, q) || i.Names.Any(n => Has(n, q))).ToList();
    }

    /// <summary>Brani trovati per titolo o compositore, con tutte le parti, oppure con le sole parti dello strumento cercato.</summary>
    public List<SetlistPiece> FindPieces(string search)
    {
        var q = search.Trim();
        if (q.Length == 0) return Pieces;
        return Pieces.Select(p => Has(p.Piece.Title, q) || Has(p.Piece.Composer, q) ? p
                : p with { Parts = p.Parts.Where(x => Has(x.Group.Label, q) || Has(x.Group.Section, q) || x.Group.Instrument?.Aliases.Any(a => Has(a, q)) == true).ToList() })
            .Where(p => p.Parts.Count > 0 || Has(p.Piece.Title, q) || Has(p.Piece.Composer, q)).ToList();
    }

    // ---------- Contenuto dello zip ----------

    /// <summary>I file dello zip nell'ordine della scaletta: una cartella «01 - Titolo» per brano, nomi senza doppioni.</summary>
    public List<ZipEntry> Plan() => Pieces.SelectMany(p =>
    {
        var used = NewNames();
        var folder = PdfTools.SafeName($"{p.Number:00} - {p.Piece.Title}");
        return p.Parts.Where(IsSelected).Select(x => new ZipEntry(p, folder, UniqueName(used, p.Piece.Title, x.Group), x)).ToList();
    }).ToList();

    /// <summary>Gli strumenti scelti che in qualche brano della scaletta non hanno la parte.</summary>
    public List<SetlistInstrument> MissingOfSelected() =>
        Instruments.Where(i => i.Missing.Count > 0 && i.Parts.Any(IsSelected)).ToList();

    public static HashSet<string> NewNames() => new(StringComparer.OrdinalIgnoreCase);

    /// <summary>«Titolo - Strumento.pdf»; se il nome c'è già (strumento in più PDF) aggiunge quello del file, poi un numero.</summary>
    public static string UniqueName(HashSet<string> used, string title, PartGroup g)
    {
        var name = PdfTools.SafeName($"{title} - {g.FileLabel}");
        if (used.Contains(name + ".pdf")) name = PdfTools.SafeName($"{name} ({Path.GetFileNameWithoutExtension(g.File!.Name)})");
        var unique = name;
        for (var n = 2; !used.Add(unique + ".pdf"); n++) unique = $"{name} {n}";
        return unique + ".pdf";
    }
}
