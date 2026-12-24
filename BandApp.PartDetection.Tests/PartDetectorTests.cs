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

    // ---------- casi trovati sui PDF veri (dicembre 2026) ----------

    private static readonly InstrumentRef Co1 = I("Corno 1");
    private static readonly InstrumentRef Co2 = I("Corno 2");
    private static readonly InstrumentRef ClB = I("Clarinetto basso");
    private static readonly InstrumentRef ClP = I("Clarinetto piccolo");
    private static readonly InstrumentRef Cl3 = I("Clarinetto 3");

    [Fact]
    public async Task Clarinetto_Basso_In_Sib_Non_E_Il_Clarinetto_Soprano()
    {
        var pdf = new TestPdf();
        pdf.Add("Copertina");
        pdf.Add("Bass Clarinet in Bb");
        pdf.Add("Clarinet in Bb 1");
        var r = await Run(pdf, null, Cl1, Cl2, Cl3, ClB);
        Assert.Equal((2, 2), Range(r, ClB));
        Assert.Equal((3, 3), Range(r, Cl1));
        Assert.Null(Range(r, Cl3));
    }

    [Fact]
    public async Task Numero_Di_Pagina_Accanto_Al_Nome_Non_Apre_Una_Parte_Nuova()
    {
        var pdf = new TestPdf();
        pdf.Add("Xylophone");      // la banda non ha lo xilofono
        pdf.Add("2 Xylophone");
        pdf.Add("Xylophone 3");
        pdf.Add("Flauto 1");
        pdf.Add("2 Flauto 1");
        var r = await Run(pdf);
        var u = Assert.Single(r.UnmatchedParts);
        Assert.Equal((1, 3), (u.FromPage, u.ToPage));
        Assert.Equal((4, 5), Range(r, Fl1));
    }

    [Theory]
    [InlineData("1st & 2nd Horns in F")]
    [InlineData("Ist & 2nd HORNS IN F")]
    [InlineData("Corni 1 e 2")]
    public async Task Due_Numeri_Prima_Del_Nome(string title)
    {
        var pdf = new TestPdf();
        pdf.Add("Copertina");
        pdf.Add(title);
        var r = await Run(pdf, null, Co1, Co2, Fl1);
        Assert.Equal((2, 2), Range(r, Co1));
        Assert.Equal((2, 2), Range(r, Co2));
    }

    [Theory]
    [InlineData("FLUTE2", "Flauto 2")]
    [InlineData("Ist FLUTE", "Flauto 1")]
    [InlineData("FHORN 1", "Corno 1")]
    [InlineData("Clarinet in E~", "Clarinetto piccolo")]
    [InlineData("E> CLARINET", "Clarinetto piccolo")]
    [InlineData("Clarinet in E~ MEMORY arr. Naohiro lwai", "Clarinetto piccolo")]
    [InlineData("B> CLARINET 1", "Clarinetto 1")]
    public async Task Errori_Tipici_Dell_Ocr(string title, string expected)
    {
        var ocr = new FakeOcr(new() { [1] = ("Copertina del brano", 0), [2] = (title + "\nAllegro", 0) });
        var r = await PartDetector.DetectAsync(EmptyPagesPdf(2), new[] { Fl1, Fl2, Co1, Co2, Cl1, Cl2, ClP }, ocr);
        var part = Assert.Single(r.Parts, p => p.FromPage == 2);
        Assert.Equal(expected, part.Instrument.Name);
    }

    [Theory]
    [InlineData(90, 0, 90)]     // testo che si legge dal basso in alto: la pagina va girata di 90° in senso orario
    [InlineData(270, 0, 270)]
    [InlineData(180, 0, 180)]
    [InlineData(0, 90, 270)]    // pagina con /Rotate 90: appare girata in senso orario, si raddrizza con 270°
    [InlineData(90, 90, 0)]
    public async Task Rotazione_Delle_Pagine_Con_Testo_E_Quella_Da_Applicare(int textAngle, int pageRotate, int expected)
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 1", textAngle, pageRotate, "Brano di prova");
        var r = await Run(pdf);
        Assert.Equal(expected, r.Pages[0].RotationDegrees);
    }

    [Fact]
    public async Task Titolo_Piccolo_Nell_Intestazione_Delle_Pagine_Seguenti_Non_E_Un_Frontespizio()
    {
        const string titolo = "Brano famoso di prova";
        var pdf = new TestPdf();
        for (var part = 0; part < 4; part++)
        {
            var first = pdf.Add(part switch { 0 => "Flauto 1", 1 => "Flauto 2", 2 => "Clarinetto 1", _ => "Clarinetto 2" });
            first.Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));
            for (var k = 0; k < 2; k++)
            {
                var cont = pdf.Add(null);
                if (k == 0) cont.Lines.Add(new TestPdf.Line(titolo, 8, 200, 20));     // intestazione piccola
                cont.Lines.Add(new TestPdf.Line($"battuta {part * 10 + k} e musica", 10, 72, 300));
            }
        }
        var r = await Run(pdf);
        Assert.Equal((1, 3), Range(r, Fl1));
        Assert.Equal((4, 6), Range(r, Fl2));
        Assert.Equal((10, 12), Range(r, Cl2));
        Assert.Empty(r.UnmatchedParts);
    }

    /// <summary>OCR finto che conosce anche la direzione dei righi.</summary>
    private sealed class FakeOcrWithStaff : IOcrEngine
    {
        private readonly Dictionary<int, (string Text, int NeededRotation)> _pages;
        public List<(int Page, int Rot)> Calls { get; } = new();
        public FakeOcrWithStaff(Dictionary<int, (string, int)> pages) => _pages = pages;

        public Task<OcrPageResult> RecognizeAsync(int page, int rotationDegrees, OcrRegion region, CancellationToken ct)
        {
            lock (Calls) Calls.Add((page, rotationDegrees));
            if (_pages.TryGetValue(page, out var p) && p.NeededRotation == rotationDegrees)
                return Task.FromResult(new OcrPageResult(p.Text, 85));
            return Task.FromResult(new OcrPageResult("l1 .- I| ~~ ' ,", 12));
        }

        public Task<StaffOrientation> DetectStaffOrientationAsync(int page, CancellationToken ct) =>
            Task.FromResult(_pages.TryGetValue(page, out var p) && p.NeededRotation is 90 or 270 ? StaffOrientation.Vertical : StaffOrientation.Horizontal);
    }

    [Fact]
    public async Task Righi_Del_Pentagramma_Riducono_Le_Rotazioni_Da_Provare_E_Raddrizzano_Le_Continuazioni()
    {
        var ocr = new FakeOcrWithStaff(new()
        {
            [1] = ("Flauto 1\nBrano di prova", 0),
            [2] = ("Flauto 2\nBrano di prova", 270),
            [3] = ("Allegro moderato con brio cantabile", 270),   // continuazione girata, senza titolo
            [4] = ("Clarinetto 1\nBrano di prova", 0),
        });
        var r = await PartDetector.DetectAsync(EmptyPagesPdf(4), Band, ocr);
        Assert.Equal((2, 3), Range(r, Fl2));
        Assert.Contains(r.Pages, p => p.Page == 3 && p.RotationDegrees == 270);
        Assert.DoesNotContain(ocr.Calls, c => c.Page == 3 && c.Rot is 0 or 180);
        Assert.True(ocr.Calls.Count(c => c.Page == 3) <= 2, "troppe prove per una pagina di continuazione");
    }

    [Fact]
    public async Task Partitura_Con_I_Nomi_Dei_Righi_Su_Ogni_Pagina_Va_Al_Direttore()
    {
        var pdf = new TestPdf();
        for (var i = 0; i < 3; i++)
            pdf.Add(null, 0, 0, "Fl. 1, 2", "Clarinetto 1", "Clarinetto 2", "Sax contralto", "Tromba 1", "Tromba 2", $"battuta {i * 10}");  // 1-3 partitura
        pdf.Add("Flauto 1");        // 4
        pdf.Add("Flauto 2");        // 5
        pdf.Add("Timpani");         // 6
        pdf.Add("Basso tuba");      // 7
        var r = await Run(pdf);
        Assert.Equal((1, 3), Range(r, Dir));
        Assert.Equal((4, 4), Range(r, Fl1));
    }

    [Fact]
    public async Task Tuba_Con_Nome_Alternativo_Riconosce_Bass_In_C_E_Non_Il_Contrabbasso()
    {
        var tuba = I("Tuba", "Bassi");
        var cb = I("Contrabbasso");
        var pdf = new TestPdf();
        pdf.Add("Flute 1");         // 1
        pdf.Add("Bass in C");       // 2
        pdf.Add("Contrabass");      // 3
        var r = await Run(pdf, null, Fl1, tuba, cb, Timp);
        Assert.Equal((2, 2), Range(r, tuba));
        Assert.Equal((3, 3), Range(r, cb));
    }

    [Fact]
    public async Task Pagina_Della_Parte_Con_Scritta_Full_Score_Nascosta_Non_Va_Al_Direttore()
    {
        var pdf = new TestPdf();
        pdf.Add("Full Score", 0, 0, "Brano");                // 1 partitura
        pdf.Add(null, more: "note note note partitura");       // 2
        pdf.Add("Flauto 1", 0, 0, "Full Score");               // 3 parte con la scritta della partitura rimasta nel PDF
        pdf.Add("Flauto 2");                                   // 4
        pdf.Add("Timpani");                                    // 5
        var r = await Run(pdf);
        Assert.Equal((1, 2), Range(r, Dir));
        Assert.Equal((3, 3), Range(r, Fl1));
    }

    [Fact]
    public async Task Numero_Prima_Della_Tonalita_Separa_Le_Parti_Numerate()
    {
        var sx1 = I("Sax contralto 1"); var sx2 = I("Sax contralto 2");
        var pdf = new TestPdf();
        pdf.Add("1st Bb Trumpet");             // 1
        pdf.Add("2nd Bb Trumpet");             // 2
        pdf.Add("1st Eb Alto Saxophone");      // 3
        pdf.Add("2nd Eb Alto Saxophone");      // 4
        pdf.Add("Timpani");                    // 5
        var r = await Run(pdf, null, Tr1, Tr2, sx1, sx2, Timp);
        Assert.Equal((1, 1), Range(r, Tr1));
        Assert.Equal((2, 2), Range(r, Tr2));
        Assert.Equal((3, 3), Range(r, sx1));
        Assert.Equal((4, 4), Range(r, sx2));
        Assert.Single(r.Parts, x => x.Instrument.Id == Tr1.Id);
    }

    [Fact]
    public async Task Pagina_Con_Intestazione_Rovinata_Che_Nomina_La_Parte_Seguente_Va_A_Quella()
    {
        var pdf = new TestPdf();
        pdf.Add("Flauto 2");                                   // 1
        pdf.Add(null, 0, 0, "note note note continuazione");   // 2
        var p3 = pdf.Add(null, 0, 0, "xx yy zz");              // 3 intestazione illeggibile, il nome solo nel corpo
        p3.Lines.Add(new TestPdf.Line("Tromba 1", 11, 72, 420));
        pdf.Add("Tromba 1");                                   // 4
        pdf.Add("Timpani");                                    // 5
        var r = await Run(pdf);
        Assert.Equal((1, 2), Range(r, Fl2));
        Assert.Equal((3, 4), Range(r, Tr1));
    }

    private sealed class FakeOcrNoisyScore : IOcrEngine
    {
        public Task<OcrPageResult> RecognizeAsync(int page, int rotationDegrees, OcrRegion region, CancellationToken ct) =>
            Task.FromResult((page, rotationDegrees) switch
            {
                (1, 0) => new OcrPageResult("Flauto 1\nBrano di prova", 85),
                (_, 0) => new OcrPageResult("Allegro moderato", 40),
                (4, 180) => new OcrPageResult("Tr.", 45),            // sigla letta a caso nella pagina capovolta
                _ => new OcrPageResult("l1 .- I|", 12),
            });
        public Task<StaffOrientation> DetectStaffOrientationAsync(int page, CancellationToken ct) => Task.FromResult(StaffOrientation.Horizontal);
    }

    [Fact]
    public async Task Lettura_Rovinata_Non_Capovolge_Una_Pagina_Della_Parte()
    {
        var r = await PartDetector.DetectAsync(EmptyPagesPdf(6), Band, new FakeOcrNoisyScore());
        Assert.DoesNotContain(r.Parts, x => x.Instrument.Id == Tr1.Id || x.Instrument.Id == Tr2.Id);
        Assert.All(r.Pages, p => Assert.Equal(0, p.RotationDegrees));
    }

    [Fact]
    public async Task Dopo_La_Copertina_Della_Partitura_Le_Pagine_Restano_Al_Direttore()
    {
        const string titolo = "Brano famoso di prova";
        var piano = I("Pianoforte", "Piano");
        var pdf = new TestPdf();
        foreach (var nome in new[] { "Flauto 1", "Flauto 2", "Clarinetto 1" })
        {
            pdf.Add(nome).Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));
            pdf.Add(null, 0, 0, "battute e musica della parte");
        }                                                                   // 1-6 parti
        pdf.Add("Full Score");                                              // 7 copertina della partitura
        var p8 = pdf.Add(null);                                             // 8 prima pagina di musica, col titolo del brano
        p8.Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));
        p8.Lines.Add(new TestPdf.Line("Clarinet, or", 10, 72, 400));      // rigo del clarinetto, che ha già la sua parte
        pdf.Add(null, 0, 0, "battute 20 30");                               // 9
        pdf.Add("Piano");                                                   // 10 nome di un rigo letto come titolo
        pdf.Add(null, 0, 0, "battute 40 50");                               // 11
        var r = await Run(pdf, null, Fl1, Fl2, Cl1, Dir, piano);
        Assert.Equal((7, 11), Range(r, Dir));
        Assert.Null(Range(r, piano));
        Assert.Equal((5, 6), Range(r, Cl1));
    }

    [Fact]
    public async Task Prima_Pagina_Della_Partitura_Con_Tutti_I_Righi_Resta_Al_Direttore()
    {
        const string titolo = "Brano famoso di prova";
        var pdf = new TestPdf();
        foreach (var nome in new[] { "Flauto 1", "Flauto 2", "Clarinetto 1" })
        {
            pdf.Add(nome).Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));
            pdf.Add(null, 0, 0, "battute e musica della parte");
        }                                                                   // 1-6 parti
        pdf.Add("Full Score");                                              // 7 copertina
        var p8 = pdf.Add(null, 0, 0, "Flauto 1", "Flauto 2", "Clarinetto 1", "Clarinetto 2", "Sax contralto", "Tromba 1", "Tromba 2");
        p8.Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));               // 8 prima pagina: titolo e nomi di tutti i righi
        pdf.Add(null, 0, 0, "battute 20 30");                               // 9
        var r = await Run(pdf);
        Assert.Equal((7, 9), Range(r, Dir));
        Assert.Empty(r.UnassignedPages);
    }

    [Fact]
    public async Task Frontespizio_Delle_Percussioni_Con_Molti_Strumenti_Non_E_Un_Elenco()
    {
        const string titolo = "Brano famoso di prova";
        var gc = I("Grancassa", "Bass Drum"); var pt = I("Piatti", "Cymbals"); var tr = I("Triangolo", "Triangle"); var rl = I("Rullante", "Snare Drum");
        var pdf = new TestPdf();
        pdf.Add("Flauto 1").Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));        // 1
        pdf.Add(null, 0, 0, "battute e musica");                                     // 2
        pdf.Add("Clarinetto 1").Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));    // 3
        pdf.Add(null, 0, 0, "battute e musica");                                     // 4
        pdf.Add("Flauto 2").Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));        // 5
        pdf.Add(null, 0, 0, "battute e musica");                                     // 6
        var p7 = pdf.Add("Percussion", 0, 0, "Timpani, Bass Drum, Snare Drum, Cymbals, Triangle");
        p7.Lines.Add(new TestPdf.Line(titolo, 20, 150, 30));                         // 7
        pdf.Add(null, 0, 0, "battute e musica");                                     // 8
        var r = await Run(pdf, null, Fl1, Fl2, Cl1, Timp, gc, pt, tr, rl);
        Assert.Equal((7, 8), Range(r, gc));
        Assert.Equal((7, 8), Range(r, Timp));
        Assert.Empty(r.UnassignedPages);
    }

    [Fact]
    public async Task Ordinale_Attaccato_Al_Nome_E_Percussion_II_Letto_Undici()
    {
        var picc = I("Ottavino", "Piccolo"); var pc1 = I("Percussioni 1", "Percussion"); var pc2 = I("Percussioni 2", "Percussion");
        var fl1 = I("Flauto 1", "Flute"); var fl2 = I("Flauto 2", "Flute");
        var ocr = new FakeOcr(new()
        {
            [1] = ("IStFLUTE & PICCOLO\nAllegro moderato con brio", 0),
            [2] = ("2ndFLUTE\nAllegro moderato con brio", 0),
            [3] = ("PERCUSSION 1\nAllegro moderato con brio", 0),
            [4] = ("PERCUSSION 11\nAllegro moderato con brio", 0),
        });
        var r = await PartDetector.DetectAsync(EmptyPagesPdf(4), new[] { picc, fl1, fl2, pc1, pc2 }, ocr);
        Assert.Equal((1, 1), Range(r, fl1));
        Assert.Equal((1, 1), Range(r, picc));
        Assert.Equal((2, 2), Range(r, fl2));
        Assert.Equal((3, 3), Range(r, pc1));
        Assert.Equal((4, 4), Range(r, pc2));
    }

    [Fact]
    public async Task No_Vib_Non_E_Il_Vibrafono()
    {
        var tb1 = I("Trombone 1", "Trombone"); var tb2 = I("Trombone 2", "Trombone"); var vib = I("Vibrafono", "Vib.", "Vibraphone");
        var ocr = new FakeOcr(new()
        {
            [1] = ("1st TROMBONE no vib.\nAllegro moderato con brio", 0),
            [2] = ("2nd TROMBONE senza vibrato\nAllegro moderato con brio", 0),
            [3] = ("Vib.\nAllegro moderato con brio", 0),
        });
        var r = await PartDetector.DetectAsync(EmptyPagesPdf(3), new[] { tb1, tb2, vib }, ocr);
        Assert.Equal((1, 1), Range(r, tb1));
        Assert.Equal((2, 2), Range(r, tb2));
        Assert.Equal((3, 3), Range(r, vib));

        var esteso = new FakeOcr(new() { [1] = ("Vibraphone\nAllegro moderato con brio", 0) });
        Assert.Equal((1, 1), Range(await PartDetector.DetectAsync(EmptyPagesPdf(1), new[] { tb1, tb2, vib }, esteso), vib));
    }
}
