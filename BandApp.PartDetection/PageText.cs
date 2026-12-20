using UglyToad.PdfPig;
using UglyToad.PdfPig.Content;
using UglyToad.PdfPig.Core;

namespace BandApp.PartDetection;

/// <summary>Una riga di testo di una pagina; <paramref name="Size"/> è il corpo del carattere (0 se non noto, come nell'OCR).</summary>
public sealed record PageLine(string Text, double Size = 0);

/// <summary>Testo di una pagina in ordine di lettura, dall'alto verso il basso, già raddrizzato se la pagina è girata.</summary>
/// <param name="RotationDegrees">Gradi (0, 90, 180, 270), in senso orario, di cui ruotare la pagina così come appare (con il suo /Rotate) perché il testo sia dritto: stesso significato della rotazione usata per l'OCR.</param>
public sealed record PageContent(IReadOnlyList<PageLine> Lines, int RotationDegrees = 0)
{
    public string Text => string.Join("\n", Lines.Select(l => l.Text));

    /// <summary>Pochissimo testo (es. solo un numero di pagina): in una scansione può essere un residuo e non il contenuto vero.</summary>
    public bool IsThin => TextTools.AlphaCount(Text) < 12;

    /// <summary>C'è abbastanza testo leggibile per poter cercare un titolo.</summary>
    public bool IsUsable
    {
        get
        {
            var t = Text;
            return TextTools.AlphaCount(t) >= 2 && TextTools.LetterRatio(t) >= 0.55;
        }
    }
}

/// <summary>Fonte del testo delle pagine di un PDF. Implementata sul testo incorporato nel PDF; si può sostituire nei test.</summary>
public interface IPageTextProvider : IDisposable
{
    int PageCount { get; }

    /// <summary>Legge la pagina (da 1). Una pagina senza testo, o con testo illeggibile, dà <see cref="PageContent.IsUsable"/> falso.</summary>
    PageContent Read(int page);

    /// <summary>Come <see cref="Read"/>, ma asincrono (per fonti che passano dal browser).</summary>
    Task<PageContent> ReadAsync(int page) => Task.FromResult(Read(page));
}

/// <summary>Legge il testo incorporato nei PDF normali con PdfPig, compresi i testi ruotati e capovolti.</summary>
public sealed class PdfTextProvider : IPageTextProvider
{
    private readonly PdfDocument _doc;

    public PdfTextProvider(byte[] pdf)
    {
        try { _doc = PdfDocument.Open(pdf); }
        catch (Exception ex) { throw new PartDetectionException("Il file non è un PDF leggibile (o è protetto da password): " + ex.GetType().Name + " - " + ex.Message, ex); }
        PageCount = _doc.NumberOfPages;
    }

    public int PageCount { get; }

    public PageContent Read(int pageNumber)
    {
        try
        {
            var page = _doc.GetPage(pageNumber);
            return Raddrizza(page.Letters);
        }
        catch
        {
            // una pagina rovinata non deve fermare tutto il documento
            return new PageContent(Array.Empty<PageLine>());
        }
    }

    public readonly record struct Glyph(string Value, double X, double Y, double EndX, double Size);

    /// <summary>Raggruppa pezzi di testo (già in riferimento dritto, y crescente verso l'alto) in righe, dall'alto in basso.</summary>
    public static List<PageLine> BuildLines(List<Glyph> glyphs)
    {
        // righe: dall'alto (y grande) al basso
        glyphs.Sort((a, b) => b.Y.CompareTo(a.Y));
        var lines = new List<List<Glyph>>();
        foreach (var g in glyphs)
        {
            var line = lines.Count > 0 ? lines[^1] : null;
            if (line is not null)
            {
                var avgY = line.Average(x => x.Y);
                var avgSize = line.Average(x => x.Size);
                if (Math.Abs(g.Y - avgY) <= Math.Max(1.0, 0.45 * Math.Max(avgSize, g.Size))) { line.Add(g); continue; }
            }
            lines.Add(new List<Glyph> { g });
        }

        var result = new List<PageLine>();
        foreach (var line in lines)
        {
            line.Sort((a, b) => a.X.CompareTo(b.X));
            var sb = new System.Text.StringBuilder();
            Glyph? prev = null;
            foreach (var g in line)
            {
                if (prev is { } p && g.X - p.EndX > 0.22 * Math.Max(p.Size, g.Size) && !char.IsWhiteSpace(g.Value[0]) && sb.Length > 0 && sb[^1] != ' ')
                    sb.Append(' ');
                sb.Append(g.Value);
                prev = g;
            }
            var text = sb.ToString().Trim();
            if (text.Length > 0) result.Add(new PageLine(text, line.Average(x => x.Size)));
        }
        return result;
    }

    /// <summary>Porta le lettere in un riferimento "dritto" (leggibile da sinistra a destra, dall'alto in basso) e le raggruppa in righe.</summary>
    private static PageContent Raddrizza(IReadOnlyList<Letter> letters)
    {
        // i simboli musicali (note, chiavi, pause) dei font musicali sono "testo" nel PDF, ma con caratteri dell'area privata Unicode:
        // vanno tolti, altrimenti una parte scritta con un programma di notazione sembra una pagina di testo illeggibile
        letters = letters.Where(l => !string.IsNullOrEmpty(l.Value) && TextTools.IsReadable(l.Value)).ToList();
        if (letters.Count == 0) return new PageContent(Array.Empty<PageLine>());

        var groups = letters.GroupBy(l => l.TextOrientation).Where(g => g.Key != TextOrientation.Other)
                            .OrderByDescending(g => g.Count()).ToList();
        if (groups.Count == 0) return new PageContent(Array.Empty<PageLine>());
        var orientation = groups[0].Key;

        var glyphs = new List<Glyph>();
        foreach (var l in groups[0])
        {
            if (string.IsNullOrEmpty(l.Value)) continue;
            var (x, y) = Upright(orientation, l.StartBaseLine);
            var (ex, _) = Upright(orientation, l.EndBaseLine);
            var size = l.PointSize > 0 ? l.PointSize : Math.Abs(l.BoundingBox.Height);
            glyphs.Add(new Glyph(l.Value, x, y, ex, size));
        }
        if (glyphs.Count == 0) return new PageContent(Array.Empty<PageLine>());

        var result = BuildLines(glyphs);

        // PdfPig tiene già conto del /Rotate della pagina: "Rotate90" è il testo che, a pagina visualizzata, si legge dall'alto in basso
        // e va girato di 90° in senso antiorario (270° in senso orario) per raddrizzarlo
        var degrees = orientation switch
        {
            TextOrientation.Rotate90 => 270,
            TextOrientation.Rotate180 => 180,
            TextOrientation.Rotate270 => 90,
            _ => 0,
        };
        return new PageContent(result, degrees);
    }

    /// <summary>
    /// Coordinate nel riferimento in cui il testo si legge in orizzontale e "in alto" è y crescente.
    /// Per PdfPig "Rotate90" è il testo che si legge dall'alto in basso (x' = -y, y' = x), "Rotate270" quello che si legge dal basso in alto (x' = y, y' = -x), "Rotate180" quello capovolto (x' = -x, y' = -y).
    /// </summary>
    private static (double X, double Y) Upright(TextOrientation o, PdfPoint p) => o switch
    {
        TextOrientation.Rotate90 => (-p.Y, p.X),
        TextOrientation.Rotate270 => (p.Y, -p.X),
        TextOrientation.Rotate180 => (-p.X, -p.Y),
        _ => (p.X, p.Y),
    };

    public void Dispose() => _doc.Dispose();
}
