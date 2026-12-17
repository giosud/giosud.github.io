using System.Globalization;
using System.Text;

namespace BandApp.PartDetection.Tests;

/// <summary>Scrive PDF minimi a mano (font Helvetica), con testo dritto, ruotato o capovolto e pagine con /Rotate.</summary>
internal sealed class TestPdf
{
    public sealed record Line(string Text, double Size, double FromLeft, double FromTop);

    public sealed class Page
    {
        public List<Line> Lines { get; } = new();
        /// <summary>Gradi (antiorari) di cui è ruotato il testo nella pagina: 0 dritto, 180 capovolto, 90 e 270 di lato.</summary>
        public int TextAngle { get; set; }
        /// <summary>Valore /Rotate della pagina (come la mostrerebbe un lettore).</summary>
        public int PageRotate { get; set; }
        public bool GarbledFont { get; set; }
    }

    private readonly List<Page> _pages = new();

    /// <summary>Aggiunge una pagina: il titolo in alto a destra e, se serve, altre righe.</summary>
    public Page Add(string? title, int textAngle = 0, int pageRotate = 0, params string[] more)
    {
        var p = new Page { TextAngle = textAngle, PageRotate = pageRotate };
        if (title is not null) p.Lines.Add(new Line(title, 22, 400, 60));
        var y = 110.0;
        foreach (var m in more) { p.Lines.Add(new Line(m, 11, 72, y)); y += 16; }
        _pages.Add(p);
        return p;
    }

    public byte[] Build()
    {
        const double W = 612, H = 792;
        var objs = new List<string>();   // indice 0 = oggetto 1
        string Obj(int n) => $"{n} 0 obj\n";
        var pageIds = new List<int>();
        // oggetti: 1 catalogo, 2 pagine, 3 font, poi per ogni pagina (pagina, contenuto)
        objs.Add("<< /Type /Catalog /Pages 2 0 R >>");
        objs.Add(""); // riempito dopo
        objs.Add("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>");

        foreach (var p in _pages)
        {
            var sb = new StringBuilder();
            sb.Append("BT\n");
            foreach (var l in p.Lines)
            {
                var text = p.GarbledFont ? new string('¤', Math.Max(4, l.Text.Length)) : l.Text;
                // posizione nel riferimento "dritto" (origine in basso a sinistra), poi ruotata attorno al centro
                var fx = l.FromLeft;
                var fy = H - l.FromTop;
                var a = p.TextAngle * Math.PI / 180;
                var c = Math.Cos(a); var s = Math.Sin(a);
                var (cx, cy) = (W / 2, H / 2);
                var x = cx + (fx - cx) * c - (fy - cy) * s;
                var y = cy + (fx - cx) * s + (fy - cy) * c;
                sb.Append(CultureInfo.InvariantCulture, $"/F1 {l.Size} Tf\n");
                sb.Append(CultureInfo.InvariantCulture, $"{c:0.######} {s:0.######} {-s:0.######} {c:0.######} {x:0.##} {y:0.##} Tm\n");
                sb.Append('(').Append(text.Replace("\\", "\\\\").Replace("(", "\\(").Replace(")", "\\)")).Append(") Tj\n");
            }
            sb.Append("ET\n");
            var content = sb.ToString();
            var pageId = objs.Count + 1;
            var contentId = pageId + 1;
            pageIds.Add(pageId);
            objs.Add($"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 {W} {H}] /Resources << /Font << /F1 3 0 R >> >> /Contents {contentId} 0 R /Rotate {p.PageRotate} >>");
            objs.Add($"<< /Length {Encoding.Latin1.GetByteCount(content)} >>\nstream\n{content}endstream");
        }
        objs[1] = $"<< /Type /Pages /Kids [{string.Join(" ", pageIds.Select(i => $"{i} 0 R"))}] /Count {pageIds.Count} >>";

        var ms = new MemoryStream();
        void Write(string s) { var b = Encoding.Latin1.GetBytes(s); ms.Write(b, 0, b.Length); }
        Write("%PDF-1.4\n");
        var offsets = new List<long>();
        for (var i = 0; i < objs.Count; i++)
        {
            offsets.Add(ms.Position);
            Write(Obj(i + 1) + objs[i] + "\nendobj\n");
        }
        var xref = ms.Position;
        Write($"xref\n0 {objs.Count + 1}\n0000000000 65535 f \n");
        foreach (var o in offsets) Write($"{o:D10} 00000 n \n");
        Write($"trailer\n<< /Size {objs.Count + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        return ms.ToArray();
    }
}
