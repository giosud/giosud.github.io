using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace BandApp.PartDetection;

internal static partial class TextTools
{
    [GeneratedRegex(@"(\d+)\s*[-–—]\s*(\d+)")]
    private static partial Regex RangeRegex();

    [GeneratedRegex(@"(?<![\p{L}\d])([A-G8])\s?[~>»♭](?![\p{L}\d])")]
    private static partial Regex FlatRegex();

    [GeneratedRegex(@"\b([1Il][Ss]t|2nd|3rd|4th)(?=[A-Z]{2})")]
    private static partial Regex GluedOrdinalRegex();

    [GeneratedRegex(@"\b(PERCUSSION|Percussion) 11\b")]
    private static partial Regex PercussionTwoRegex();

    [GeneratedRegex(@"\b(no|non|senza|poco|molto|con)[\s-]*vib(r(ato)?)?\b\.?", RegexOptions.IgnoreCase)]
    private static partial Regex NoVibratoRegex();

    /// <summary>Minuscolo, senza accenti né punteggiatura; "1-3" diventa "1 rangeto 3". I token sono separati da uno spazio.</summary>
    public static string Normalize(string? s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        // OCR: ordinale attaccato al nome ("IStFLUTE") e "II" romano letto come "11" dopo "Percussion"
        s = GluedOrdinalRegex().Replace(s, "$1 ");
        // "no vib.", "senza vib." sono indicazioni di esecuzione, non il vibrafono
        s = NoVibratoRegex().Replace(s, " ");
        s = PercussionTwoRegex().Replace(s, "$1 2");
        s = RangeRegex().Replace(s, "$1 rangeto $2");
        // il segno del bemolle letto male dall'OCR: "B~", "E>", "8~" sono Bb ed Eb
        s = FlatRegex().Replace(s, m => (m.Groups[1].Value == "8" ? "B" : m.Groups[1].Value) + "b");
        var d = s.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(d.Length);
        foreach (var c in d)
        {
            var cat = CharUnicodeInfo.GetUnicodeCategory(c);
            if (cat == UnicodeCategory.NonSpacingMark) continue;
            if (c is 'º' or 'ª' or '°') { sb.Append(' '); continue; }
            if (c == '♭') { sb.Append('b'); continue; }
            // "FLUTE2" (OCR che perde lo spazio) diventa "flute 2"; "1st", "2nd" restano interi
            if (char.IsDigit(c) && sb.Length > 0 && char.IsLetter(sb[^1])) sb.Append(' ');
            sb.Append(char.IsLetterOrDigit(c) ? char.ToLowerInvariant(c) : ' ');
        }
        return string.Join(' ', sb.ToString().Split(' ', StringSplitOptions.RemoveEmptyEntries));
    }

    public static string[] Tokens(string? s)
    {
        var n = Normalize(s);
        return n.Length == 0 ? Array.Empty<string>() : n.Split(' ');
    }

    /// <summary>"Flauto 2" -> ("flauto", 2); "Sax contralto" -> ("sax contralto", null).</summary>
    public static (string Base, int? Number) SplitNumber(string name)
    {
        var t = Tokens(name);
        if (t.Length > 1 && int.TryParse(t[^1], out var n) && n is >= 1 and <= 20)
            return (string.Join(' ', t[..^1]), n);
        return (string.Join(' ', t), null);
    }

    /// <summary>Quota di lettere "normali" tra i caratteri visibili: basso se il testo è illeggibile (font senza mappatura, rumore OCR).</summary>
    public static double LetterRatio(string text)
    {
        int letters = 0, visible = 0;
        foreach (var c in text)
        {
            if (char.IsWhiteSpace(c)) continue;
            visible++;
            if (char.IsLetter(c) || char.IsDigit(c)) letters++;
        }
        return visible == 0 ? 0 : (double)letters / visible;
    }

    /// <summary>Falso per i caratteri dell'area privata Unicode (simboli dei font musicali) e per i caratteri di controllo.</summary>
    public static bool IsReadable(string value)
    {
        foreach (var c in value)
        {
            if (c is >= '\uE000' and <= '\uF8FF') return false;
            if (char.IsControl(c) || char.IsSurrogate(c)) return false;
        }
        return true;
    }

    public static int AlphaCount(string text) => text.Count(char.IsLetter);

    /// <summary>Parole che sembrano parole vere: almeno tre lettere, solo lettere, con almeno una vocale.</summary>
    public static int WordCount(string text)
    {
        var n = 0;
        foreach (var w in Tokens(text))
            if (w.Length >= 3 && w.All(char.IsLetter) && w.Any(c => "aeiouy".Contains(c))) n++;
        return n;
    }
}
