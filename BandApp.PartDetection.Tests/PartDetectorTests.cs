using Xunit;

namespace BandApp.PartDetection.Tests;

public class PartDetectorTests
{
    private static InstrumentRef I(string name, params string[] aliases) => new(Guid.NewGuid(), name, aliases);

    private static readonly InstrumentRef Fl1 = I("Flauto 1", "Fl.");
    private static readonly InstrumentRef Fl2 = I("Flauto 2", "Fl.");
    private static readonly InstrumentRef Cl1 = I("Clarinetto 1", "Cl.");
    private static readonly InstrumentRef Cl2 = I("Clarinetto 2", "Cl.");
    private static readonly InstrumentRef Sax = I("Sax contralto", "Sax A.");
    private static readonly InstrumentRef Tr1 = I("Tromba 1", "Tr.");
    private static readonly InstrumentRef Tr2 = I("Tromba 2", "Tr.");
    private static readonly InstrumentRef Dir = I("Direttore");
    private static readonly InstrumentRef Timp = I("Timpani");
    private static readonly InstrumentRef Bat = I("Basso tuba", "Tuba", "Bassi");

    private static readonly InstrumentRef[] Band = { Fl1, Fl2, Cl1, Cl2, Sax, Tr1, Tr2, Dir, Timp, Bat };

    private static (int From, int To)? Range(DetectionResult r, InstrumentRef i)
    {
        var p = r.Parts.Where(x => x.Instrument.Id == i.Id).OrderByDescending(x => x.ToPage - x.FromPage).FirstOrDefault();
        return p is null ? null : (p.FromPage, p.ToPage);
    }

    private static Task<DetectionResult> Run(TestPdf pdf, IOcrEngine? ocr = null, params InstrumentRef[] band) =>
        PartDetector.DetectAsync(pdf.Build(), band.Length > 0 ? band : Band, ocr);

    [Fact]
    public async Task PdfNormale_TrovaLeParti_ELaCopertinaResta_NonAssegnata()
    {
        var pdf = new TestPdf();
        pdf.Add("The Music of Rocky", more: "Bill Conti");           // 1 copertina
        pdf.Add("Flauto 1", more: "The Music of Rocky");             // 2
        pdf.Add(null, more: "note note note continuazione pagina"); // 3 continuazione
        pdf.Add("Flauto 2");                                          // 4
        pdf.Add("Clarinetto in Sib 1");                               // 5
        pdf.Add("Clarinetto 2");                                      // 6
        pdf.Add("Sax contralto");                                     // 7
        pdf.Add("Partitura");                                         // 8

        var r = await Run(pdf);

        Assert.Equal((2, 3), Range(r, Fl1));
        Assert.Equal((4, 4), Range(r, Fl2));
        Assert.Equal((5, 5), Range(r, Cl1));
        Assert.Equal((6, 6), Range(r, Cl2));
        Assert.Equal((7, 7), Range(r, Sax));
        Assert.Equal((8, 8), Range(r, Dir));
        Assert.Equal(new[] { new PageRange(1, 1) }, r.UnassignedPages);
        Assert.Equal(0, r.OcrPages);
    }

    [Fact]
    public async Task Titolo_Del_Brano_Con_Nome_Di_Strumento_Su_Ogni_Pagina_Viene_Ignorato()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1", more: "Trumpet Voluntary");
        pdf.Add("Flauto 2", more: "Trumpet Voluntary");
        pdf.Add("Clarinetto 1", more: "Trumpet Voluntary");
        pdf.Add("Clarinetto 2", more: "Trumpet Voluntary");
        pdf.Add("Sax contralto", more: "Trumpet Voluntary");
        pdf.Add("Tromba 1", more: "Trumpet Voluntary");

        var r = await Run(pdf);

        Assert.Equal((1, 1), Range(r, Fl1));
        Assert.Equal((5, 5), Range(r, Sax));
        Assert.Equal((6, 6), Range(r, Tr1));
        Assert.Null(Range(r, Tr2));
    }

    [Fact]
    public async Task Titolo_Cumulativo_Assegna_La_Stessa_Pagina_A_Piu_Strumenti()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauti 1 e 2");
        pdf.Add("Clarinetti 1 - 2");
        pdf.Add("Trombe 1/2");

        var r = await Run(pdf);

        Assert.Equal((1, 1), Range(r, Fl1));
        Assert.Equal((1, 1), Range(r, Fl2));
        Assert.Equal((2, 2), Range(r, Cl1));
        Assert.Equal((2, 2), Range(r, Cl2));
        Assert.Equal((3, 3), Range(r, Tr1));
        Assert.Equal((3, 3), Range(r, Tr2));
    }

    [Theory]
    [InlineData("Fl. 1")]
    [InlineData("1st Flute")]
    [InlineData("FLAUTO I")]
    [InlineData("Primo Flauto")]
    [InlineData("1° Flauto")]
    [InlineData("Flute 1")]
    [InlineData("Flauto 1°")]
    public async Task Varianti_Del_Nome_E_Del_Numero(string title)
    {
        var pdf = new TestPdf();
        pdf.Add("Spartito");
        pdf.Add(title);
        pdf.Add("Flauto 2");

        var r = await Run(pdf);

        Assert.Equal((2, 2), Range(r, Fl1));
        Assert.Equal((3, 3), Range(r, Fl2));
    }

    [Theory]
    [InlineData("Alto Sax", "Sax contralto")]
    [InlineData("Sax A.", "Sax contralto")]
    [InlineData("Bb Clarinet 2", "Clarinetto 2")]
    [InlineData("Clarinetto in Sib 2", "Clarinetto 2")]
    [InlineData("Trumpet in Bb 2", "Tromba 2")]
    [InlineData("Tuba", "Basso tuba")]
    [InlineData("Kettledrums", "Timpani")]
    [InlineData("Full Score", "Direttore")]
    public async Task Nomi_In_Altre_Lingue_E_Abbreviazioni(string title, string expected)
    {
        var pdf = new TestPdf();
        pdf.Add("Copertina");
        pdf.Add(title);
        var r = await Run(pdf);
        var part = Assert.Single(r.Parts);
        Assert.Equal(expected, part.Instrument.Name);
        Assert.Equal((2, 2), (part.FromPage, part.ToPage));
    }

    [Theory]
    [InlineData(0, 0)]
    [InlineData(180, 0)]      // testo capovolto
    [InlineData(90, 0)]       // testo di lato
    [InlineData(270, 0)]
    [InlineData(0, 90)]       // pagina con /Rotate
    [InlineData(0, 180)]
    [InlineData(0, 270)]
    public async Task Pagine_Girate_O_Capovolte_Con_Testo_Nel_Pdf(int textAngle, int pageRotate)
    {
        var pdf = new TestPdf();
        pdf.Add("Copertina", textAngle, pageRotate, "Brano di prova");
        pdf.Add("Flauto 1", textAngle, pageRotate, "Brano di prova");
        pdf.Add(null, textAngle, pageRotate, "solo musica qui");
        pdf.Add("Flauto 2", textAngle, pageRotate, "Brano di prova");

        var r = await Run(pdf);

        Assert.Equal((2, 3), Range(r, Fl1));
        Assert.Equal((4, 4), Range(r, Fl2));
    }

    [Fact]
    public async Task Pagine_Miste_Dritte_E_Capovolte()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1");
        pdf.Add("Flauto 2", textAngle: 180);
        pdf.Add("Clarinetto 1", textAngle: 90);
        pdf.Add("Clarinetto 2", pageRotate: 180);

        var r = await Run(pdf);

        Assert.Equal((1, 1), Range(r, Fl1));
        Assert.Equal((2, 2), Range(r, Fl2));
        Assert.Equal((3, 3), Range(r, Cl1));
        Assert.Equal((4, 4), Range(r, Cl2));
    }

    [Fact]
    public async Task Parte_Non_Presente_Nella_Banda_Chiude_Quella_Precedente()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 2");
        pdf.Add(null, more: "musica");
        pdf.Add("Flauto 3");          // la banda ha solo Flauto 1 e 2
        pdf.Add(null, more: "musica");
        pdf.Add("Clarinetto 1");

        var r = await Run(pdf);

        Assert.Equal((1, 2), Range(r, Fl2));
        Assert.Equal((5, 5), Range(r, Cl1));
        var u = Assert.Single(r.UnmatchedParts);
        Assert.Equal((3, 4), (u.FromPage, u.ToPage));
        Assert.Contains("Flauto 3", u.Label);
    }

    [Fact]
    public async Task Strumento_Senza_Numero_Con_Due_Parti_Numerate_Va_A_Entrambe()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto");
        var r = await Run(pdf);
        Assert.Equal((1, 1), Range(r, Fl1));
        Assert.Equal((1, 1), Range(r, Fl2));
    }

    [Fact]
    public async Task Intestazione_Nel_Piede_Di_Pagina()
    {
        var pdf = new TestPdf();
        var p = pdf.Add(null);
        p.Lines.Add(new TestPdf.Line("Brano", 20, 72, 60));
        p.Lines.Add(new TestPdf.Line("righe di musica", 11, 72, 200));
        p.Lines.Add(new TestPdf.Line("Sax contralto", 10, 72, 760));
        for (var i = 0; i < 12; i++) p.Lines.Add(new TestPdf.Line($"rigo {i}", 10, 72, 220 + i * 20));
        var r = await Run(pdf);
        Assert.Equal((1, 1), Range(r, Sax));
    }

    // ---------- OCR simulato ----------

    /// <summary>OCR finto: per ogni pagina una scansione con un certo orientamento; legge solo se la rotazione richiesta la raddrizza.</summary>
    private sealed class FakeOcr : IOcrEngine
    {
        private readonly Dictionary<int, (string Text, int NeededRotation)> _pages;
        public List<(int Page, int Rot)> Calls { get; } = new();

        public FakeOcr(Dictionary<int, (string, int)> pages) => _pages = pages;

        public Task<OcrPageResult> RecognizeAsync(int page, int rotationDegrees, OcrRegion region, CancellationToken ct)
        {
            Calls.Add((page, rotationDegrees));
            if (_pages.TryGetValue(page, out var p) && p.NeededRotation == rotationDegrees)
                return Task.FromResult(new OcrPageResult(p.Text, 88));
            return Task.FromResult(new OcrPageResult("l1 .- I| ~~ ' ,", 12));   // rumore
        }
    }

    private static byte[] EmptyPagesPdf(int n)
    {
        var pdf = new TestPdf();
        for (var i = 0; i < n; i++) pdf.Add(null);
        return pdf.Build();
    }

    [Fact]
    public async Task Scansione_Senza_Testo_Usa_L_Ocr_E_Raddrizza_Le_Pagine()
    {
        var ocr = new FakeOcr(new()
        {
            [1] = ("Brano di prova\nBill Conti", 0),
            [2] = ("Flauto 1\nBrano di prova", 0),
            [3] = ("", 0),
            [4] = ("Flauto 2\nBrano di prova", 180),     // capovolta
            [5] = ("Clarinetto 1\nBrano di prova", 90),  // girata di lato
            [6] = ("Clarinetto 2\nBrano di prova", 0),
        });

        var r = await PartDetector.DetectAsync(EmptyPagesPdf(6), Band, ocr);

        Assert.Equal((2, 3), Range(r, Fl1));
        Assert.Equal((4, 4), Range(r, Fl2));
        Assert.Equal((5, 5), Range(r, Cl1));
        Assert.Equal((6, 6), Range(r, Cl2));
        Assert.Equal(6, r.OcrPages + r.UnreadablePages);
        Assert.Contains(r.Pages, p => p.Page == 4 && p.RotationDegrees == 180);
        Assert.Contains(r.Pages, p => p.Page == 5 && p.RotationDegrees == 90);
    }

    [Fact]
    public async Task Ocr_Ricorda_La_Rotazione_Delle_Pagine_Precedenti()
    {
        // tutte le pagine sono capovolte: dopo la prima non si devono più provare le altre rotazioni per prime
        var pages = new Dictionary<int, (string, int)>();
        for (var i = 1; i <= 6; i++) pages[i] = ($"Flauto {(i % 2) + 1}\nBrano", 180);
        var ocr = new FakeOcr(pages);

        await PartDetector.DetectAsync(EmptyPagesPdf(6), Band, ocr);

        var firstTries = ocr.Calls.GroupBy(c => c.Page).Select(g => g.First().Rot).ToList();
        Assert.Equal(180, firstTries[^1]);
        Assert.True(ocr.Calls.Count <= 4 + 5, $"troppe chiamate OCR: {ocr.Calls.Count}");
    }

    [Fact]
    public async Task Testo_Del_Pdf_Illeggibile_Ripiega_Sull_Ocr()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1").GarbledFont = true;     // il testo c'è ma è spazzatura
        pdf.Add("Flauto 2").GarbledFont = true;
        var ocr = new FakeOcr(new() { [1] = ("Flauto 1", 0), [2] = ("Flauto 2", 0) });

        var r = await PartDetector.DetectAsync(pdf.Build(), Band, ocr);

        Assert.Equal((1, 1), Range(r, Fl1));
        Assert.Equal((2, 2), Range(r, Fl2));
        Assert.Equal(2, r.OcrPages);
    }

    [Fact]
    public async Task Senza_Ocr_Le_Pagine_Senza_Testo_Restano_Non_Leggibili()
    {
        var r = await PartDetector.DetectAsync(EmptyPagesPdf(3), Band, ocr: null);
        Assert.Empty(r.Parts);
        Assert.Equal(3, r.UnreadablePages);
        Assert.Equal(new[] { new PageRange(1, 3) }, r.UnassignedPages);
    }

    [Fact]
    public async Task Documento_Misto_Testo_E_Scansioni()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1");                  // 1 testo
        pdf.Add(null);                         // 2 scansione
        pdf.Add("Flauto 2");                  // 3 testo
        var ocr = new FakeOcr(new() { [2] = ("Clarinetto 1", 270) });

        var r = await PartDetector.DetectAsync(pdf.Build(), Band, ocr);

        Assert.Equal((1, 1), Range(r, Fl1));
        Assert.Equal((2, 2), Range(r, Cl1));
        Assert.Equal((3, 3), Range(r, Fl2));
    }

    [Fact]
    public async Task File_Non_Pdf_Da_Errore_Chiaro()
    {
        await Assert.ThrowsAsync<PartDetectionException>(() =>
            PartDetector.DetectAsync(System.Text.Encoding.ASCII.GetBytes("questo non è un pdf"), Band));
    }

    [Fact]
    public async Task Elenco_Strumenti_Vuoto_Non_Assegna_Nulla()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1");
        var r = await PartDetector.DetectAsync(pdf.Build(), Array.Empty<InstrumentRef>());
        Assert.Empty(r.Parts);
        Assert.Single(r.UnassignedPages);
    }

    [Fact]
    public async Task BestPerInstrument_Sceglie_L_Intervallo_Piu_Lungo()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1");
        pdf.Add("Flauto 2");
        pdf.Add("Flauto 1");
        pdf.Add(null, more: "musica");
        pdf.Add(null, more: "musica");
        var r = await Run(pdf);
        var best = r.BestPerInstrument().Single(p => p.Instrument.Id == Fl1.Id);
        Assert.Equal((3, 5), (best.FromPage, best.ToPage));
    }

    [Fact]
    public async Task Pdf_Con_Testo_E_Copertina_Scarna_Non_Usa_L_Ocr()
    {
        var pdf = new TestPdf();
        pdf.Add("Rocky");                       // copertina con una parola
        pdf.Add("Flauto 1", more: "Brano di prova con un po di testo");
        pdf.Add("Flauto 2", more: "Brano di prova con un po di testo");
        var ocr = new FakeOcr(new());
        await PartDetector.DetectAsync(pdf.Build(), Band, ocr);
        Assert.Empty(ocr.Calls);
    }

    [Fact]
    public async Task Frontespizio_Ripetuto_Sulle_Prime_Pagine_Separa_Le_Parti_Anche_Senza_Nome()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1", more: "Brano di prova famoso");     // 1
        pdf.Add(null, more: "solo musica qui");                   // 2
        pdf.Add(null, 0, 0, "Brano di prova famoso", "etichetta sconosciuta"); // 3 nuova parte senza nome
        pdf.Add(null, more: "solo musica qui");                   // 4
        pdf.Add("Flauto 2", more: "Brano di prova famoso");     // 5
        pdf.Add(null, more: "solo musica qui");                   // 6
        pdf.Add(null, more: "Brano di prova famoso");            // 7 nuova parte senza nome
        pdf.Add(null, more: "solo musica qui");                   // 8
        var r = await Run(pdf);
        Assert.Equal((1, 2), Range(r, Fl1));
        Assert.Equal((5, 6), Range(r, Fl2));
        Assert.Equal(new[] { (3, 4), (7, 8) }, r.UnmatchedParts.Select(u => (u.FromPage, u.ToPage)).OrderBy(x => x.FromPage).ToArray());
    }

    [Fact]
    public async Task Strumento_Simile_Ma_Diverso_Non_Viene_Scambiato_E_Ocr_Il_Vale_2()
    {
        var pdf = new TestPdf();
        pdf.Add("Eb clarinet");          // la banda non ha il clarinetto piccolo
        pdf.Add("Bb clarinet Il");       // OCR: "II" letto "Il"
        var r = await Run(pdf);
        Assert.Null(Range(r, Cl1));
        Assert.Equal((2, 2), Range(r, Cl2));
        Assert.Single(r.UnmatchedParts);
    }

    [Fact]
    public async Task Partitura_Senza_Nome_Prima_Delle_Parti_Va_Al_Direttore_Senza_L_Indice()
    {
        const string titolo = "Brano famoso di prova";
        var pdf = new TestPdf();
        pdf.Add("Copertina");                                                    // 1
        pdf.Add(null, 0, 0, titolo, "pentagrammi generali");             // 2 partitura
        pdf.Add(null, 0, 0, "ancora pentagrammi generali");                                 // 3
        pdf.Add(null, 0, 0, "Flauto 1", "Flauto 2", "Clarinetto 1", "Clarinetto 2", "Sax contralto"); // 4 elenco organico
        pdf.Add("Flauto 1", 0, 0, titolo);                                       // 5
        pdf.Add("Flauto 2", 0, 0, titolo);                                       // 6
        pdf.Add("Clarinetto 1", 0, 0, titolo);                                   // 7
        pdf.Add("Clarinetto 2", 0, 0, titolo);                                   // 8
        var r = await Run(pdf);
        Assert.Equal((2, 3), Range(r, Dir));
        Assert.Equal((5, 5), Range(r, Fl1));
        Assert.Contains(r.UnassignedPages, p => p.From <= 4 && p.To >= 4);
    }
}
