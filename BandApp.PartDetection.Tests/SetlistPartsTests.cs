using BandApp.Models;
using BandApp.Services;
using Xunit;

namespace BandApp.PartDetection.Tests;

/// <summary>Scelta delle parti di un evento e contenuto dello zip.</summary>
public class SetlistPartsTests
{
    private static Instrument I(string name, string family, params string[] aliases) => new() { Id = Guid.NewGuid(), Name = name, Family = family, Aliases = aliases.ToList() };

    private readonly Instrument fl = I("Flauto", Families.Woodwinds, "Flute"), cl = I("Clarinetto 1", Families.Woodwinds), tr = I("Tromba", Families.Brass, "Trumpet");
    private readonly Instrument timp = I("Timpani", Families.Percussion), rull = I("Rullante", Families.Percussion), cassa = I("Grancassa", Families.Percussion);
    private readonly Instrument group = new() { Id = Guid.NewGuid(), Name = "Percussioni", Family = Families.Percussion, IsGroup = true };
    private readonly List<Piece> pieces = new();
    private readonly List<EventPiece> setlist = new();
    private readonly List<PieceFile> files = new();
    private readonly List<PiecePart> parts = new();

    private Piece Add(string title) { var p = new Piece { Id = Guid.NewGuid(), Title = title }; pieces.Insert(0, p); setlist.Add(new EventPiece { PieceId = p.Id }); return p; }
    private PieceFile Pdf(Piece p, string name) { var f = new PieceFile { Id = Guid.NewGuid(), PieceId = p.Id, Name = name }; files.Add(f); return f; }
    private void Part(PieceFile f, Instrument i, int? from, int? to = null) => parts.Add(new PiecePart { Id = Guid.NewGuid(), PieceId = f.PieceId, FileId = f.Id, InstrumentId = i.Id, PageFrom = from, PageTo = to });
    private SetlistParts Build(bool grouped = false) => new(new InstrumentSet(new() { tr, timp, rull, cassa, group, fl, cl }, grouped), setlist, pieces, parts, files);

    private static SetlistInstrument Of(SetlistParts l, string name) => l.Instruments.Single(i => i.Name == name);

    [Fact]
    public void Una_Selezione_Sola_Per_Le_Due_Viste()
    {
        var a = Pdf(Add("Marcia"), "a.pdf"); var b = Pdf(Add("Valzer"), "b.pdf");
        Part(a, fl, 1); Part(a, tr, 2); Part(b, fl, 1, 2); Part(b, cl, null);   // clarinetto senza pagine: non conta
        var l = Build();

        Assert.Equal(new[] { "Flauto", "Tromba" }, l.Instruments.Select(i => i.Name));
        l.Toggle(Of(l, "Flauto").Parts);
        Assert.Null(l.State(l.Pieces[0].Parts));          // Marcia: solo una delle due
        Assert.True(l.State(l.Pieces[1].Parts));

        l.Toggle(l.Pieces[1].Parts);                      // tolta dal brano, lo strumento diventa parziale
        Assert.Null(l.State(Of(l, "Flauto").Parts));
        l.Toggle(Of(l, "Flauto").Parts);                  // da parziale si completa, non si svuota
        Assert.True(l.State(Of(l, "Flauto").Parts));
        Assert.Equal((2, 2), (l.SelectedCount, l.SelectedPieceCount));
        l.Clear();
        Assert.Empty(l.Plan());
    }

    [Fact]
    public void Parti_Mancanti_Solo_Per_Gli_Strumenti_Scelti()
    {
        var a = Pdf(Add("Marcia"), "a.pdf"); var b = Pdf(Add("Valzer"), "b.pdf"); Add("Senza PDF");
        Part(a, fl, 1); Part(a, tr, 2); Part(b, tr, 1);
        var l = Build();
        l.Toggle(Of(l, "Flauto").Parts);

        var m = Assert.Single(l.MissingOfSelected());
        Assert.Equal("Flauto", m.Name);
        Assert.Equal(new[] { "Valzer", "Senza PDF" }, m.Missing.Select(p => p.Piece.Title));
    }

    [Fact]
    public void Cartelle_E_Nomi_Nell_Ordine_Della_Scaletta_Puliti_E_Senza_Doppioni()
    {
        var a = Add("Che \"festa\"? 1/2 op."); var a1 = Pdf(a, "uno.pdf"); var a2 = Pdf(a, "due.pdf"); var a3 = Pdf(a, "uno.pdf");
        var b = Pdf(Add("Valzer"), "b.pdf");
        Part(b, tr, 3); Part(a1, fl, 1); Part(a2, fl, 1); Part(a3, fl, 1);
        var l = Build();
        foreach (var p in l.Pieces) l.Toggle(p.Parts);

        var plan = l.Plan();
        Assert.Equal(new[] { "01 - Che festa 1 2 op", "02 - Valzer" }, plan.Select(e => e.Folder).Distinct());
        Assert.Equal(4, plan.Select(e => e.Folder + "/" + e.FileName).Distinct(StringComparer.OrdinalIgnoreCase).Count());
        Assert.Equal("Valzer - Tromba.pdf", plan[^1].FileName);
        Assert.Equal("Che festa 1 2 op. - Flauto.pdf", plan[0].FileName);
        Assert.All(plan, e => Assert.DoesNotContain(e.FileName, c => "\"?/\\:*<>|".Contains(c)));
        Assert.Equal(1, Of(l, "Flauto").PieceCount);      // tre file, un brano solo
    }

    [Fact]
    public void Percussioni_Raggruppate_Una_Voce_Ma_File_Separati()
    {
        var a = Pdf(Add("Marcia"), "a.pdf");
        Part(a, timp, 1); Part(a, rull, 2); Part(a, cassa, 2);
        var l = Build(grouped: true);

        var p = Assert.Single(l.Instruments);
        Assert.Equal("Percussioni", p.Name);
        Assert.Same(p, Assert.Single(l.FindInstruments("timpani")));
        l.Toggle(p.Parts);
        Assert.Equal(new[] { "Marcia - Percussioni - Grancassa e Rullante.pdf", "Marcia - Percussioni - Timpani.pdf" }, l.Plan().Select(e => e.FileName));
        Assert.Equal(3, Build().Instruments.Count);       // non raggruppate: una voce ciascuna
    }

    [Fact]
    public void Ricerca_Per_Brano_O_Per_Strumento_Anche_Con_Nome_Alternativo()
    {
        var a = Pdf(Add("Marcia"), "a.pdf"); var b = Pdf(Add("Trumpet Tune"), "b.pdf"); var c = Pdf(Add("Valzer"), "c.pdf");
        Part(a, fl, 1); Part(a, tr, 2); Part(b, fl, 1); Part(b, tr, 2); Part(c, fl, 1);
        var l = Build();

        var found = l.FindPieces(" trumpet ");
        Assert.Equal(new[] { ("Marcia", 1), ("Trumpet Tune", 2) }, found.Select(p => (p.Piece.Title, p.Parts.Count)));
        Assert.Equal("Flauto", Assert.Single(l.FindInstruments("flute")).Name);
        Assert.Equal(3, l.FindPieces("").Count);
    }
}
