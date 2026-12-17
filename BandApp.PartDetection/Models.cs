namespace BandApp.PartDetection;

/// <summary>Strumento della banda da cercare nel PDF: nome (con eventuale numero finale, es. "Flauto 2") e nomi alternativi.</summary>
public sealed record InstrumentRef(Guid Id, string Name, IReadOnlyList<string>? Aliases = null);

/// <summary>Parte individuata: lo strumento e l'intervallo di pagine (numerate da 1) in cui si trova.</summary>
public sealed record DetectedPart(InstrumentRef Instrument, int FromPage, int ToPage, double Confidence, string Label);

public sealed record PageRange(int From, int To);

/// <summary>Un titolo di parte trovato nel PDF che non corrisponde a nessuno strumento della banda (es. "Flauto 3").</summary>
public sealed record UnmatchedPart(string Label, int FromPage, int ToPage);

/// <summary>Da dove viene il testo di una pagina.</summary>
public enum TextSource { None, TextLayer, Ocr }

/// <summary>Come è andata l'analisi di una pagina, utile per mostrare e correggere la proposta.</summary>
public sealed record PageDiagnostic(
    int Page,
    TextSource Source,
    int RotationDegrees,
    string Header,
    IReadOnlyList<string> Found,
    bool StartsPart);

public sealed record DetectionResult(
    int PageCount,
    IReadOnlyList<DetectedPart> Parts,
    IReadOnlyList<PageRange> UnassignedPages,
    IReadOnlyList<UnmatchedPart> UnmatchedParts,
    IReadOnlyList<PageDiagnostic> Pages)
{
    /// <summary>Pagine lette con l'OCR.</summary>
    public int OcrPages => Pages.Count(p => p.Source == TextSource.Ocr);

    /// <summary>Pagine senza alcun testo leggibile (né testo nel PDF né OCR).</summary>
    public int UnreadablePages => Pages.Count(p => p.Source == TextSource.None);

    /// <summary>Un solo intervallo per strumento (il più lungo): le altre occorrenze restano in <see cref="Parts"/>.</summary>
    public IReadOnlyList<DetectedPart> BestPerInstrument() =>
        Parts.GroupBy(p => p.Instrument.Id)
             .Select(g => g.OrderByDescending(p => p.ToPage - p.FromPage).ThenByDescending(p => p.Confidence).First())
             .OrderBy(p => p.FromPage).ToList();
}

public sealed record DetectionProgress(int Page, int PageCount, string Stage);

public sealed class DetectionOptions
{
    /// <summary>Sotto questa fiducia (0-1) un titolo non fa iniziare una parte.</summary>
    public double MinConfidence { get; set; } = 0.5;

    /// <summary>Righe in alto in cui cercare il titolo della parte.</summary>
    public int HeaderLines { get; set; } = 8;

    /// <summary>Righe in basso (piè di pagina) in cui cercare il titolo della parte.</summary>
    public int FooterLines { get; set; } = 3;

    /// <summary>Pagine lette in parallelo con l'OCR (dipende da quanti lettori ha il motore).</summary>
    public int OcrConcurrency { get; set; } = 4;

    /// <summary>Usa l'OCR per le pagine senza testo (scansioni), se è disponibile un motore OCR.</summary>
    public bool UseOcr { get; set; } = true;
}

public class PartDetectionException : Exception
{
    public PartDetectionException(string message, Exception? inner = null) : base(message, inner) { }
}
