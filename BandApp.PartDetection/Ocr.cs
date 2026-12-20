namespace BandApp.PartDetection;

public enum OcrRegion
{
    /// <summary>Solo la parte alta della pagina (circa il 35%), dove di solito c'è il titolo: molto più veloce.</summary>
    Header,
    /// <summary>La fascia sotto il titolo, a sinistra, dove le edizioni a stampa scrivono l'etichetta dello strumento in piccolo: letta ingrandita.</summary>
    Label,
    FullPage,
}

/// <summary>Direzione dei righi del pentagramma nella pagina così come appare (senza rotazioni aggiunte).</summary>
public enum StaffOrientation
{
    /// <summary>Pagina vuota, copertina, testo: non si capisce.</summary>
    Unknown,
    /// <summary>Righi orizzontali: la pagina è dritta o capovolta (0° o 180°).</summary>
    Horizontal,
    /// <summary>Righi verticali: la pagina è girata di lato (90° o 270°).</summary>
    Vertical,
}

/// <param name="Text">Testo riconosciuto, una riga per ogni riga della pagina, dall'alto verso il basso.</param>
/// <param name="Confidence">Fiducia media del riconoscimento, da 0 a 100.</param>
public sealed record OcrPageResult(string Text, double Confidence);

/// <summary>
/// Motore OCR fornito dall'app (nel browser: Tesseract.js). La libreria lo usa per le pagine senza testo,
/// provando le rotazioni quando la scansione è girata o capovolta.
/// </summary>
public interface IOcrEngine
{
    /// <param name="page">Numero di pagina, da 1.</param>
    /// <param name="rotationDegrees">Gradi (0, 90, 180, 270), in senso orario, di cui ruotare la pagina così come appare prima di leggerla.</param>
    Task<OcrPageResult> RecognizeAsync(int page, int rotationDegrees, OcrRegion region, CancellationToken cancellationToken);

    /// <summary>
    /// Direzione dei righi, da un'immagine piccola della pagina: molto più veloce dell'OCR, serve a provare solo le rotazioni sensate.
    /// Facoltativo: senza, si provano tutte le rotazioni.
    /// </summary>
    Task<StaffOrientation> DetectStaffOrientationAsync(int page, CancellationToken cancellationToken) => Task.FromResult(StaffOrientation.Unknown);

    /// <summary>Libera la memoria tenuta dal motore tra un gruppo di pagine e l'altro (immagini, cache del PDF). Facoltativo.</summary>
    Task ReleaseMemoryAsync() => Task.CompletedTask;
}
