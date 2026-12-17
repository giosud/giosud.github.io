using System.Globalization;
using System.Text;
using System.Text.RegularExpressions;

namespace BandApp.PartDetection;

internal static partial class TextTools
{
    [GeneratedRegex(@"(\d+)\s*[-–—]\s*(\d+)")]
    private static partial Regex RangeRegex();

    /// <summary>Minuscolo, senza accenti né punteggiatura; "1-3" diventa "1 rangeto 3". I token sono separati da uno spazio.</summary>
    public static string Normalize(string? s)
    {
        if (string.IsNullOrEmpty(s)) return "";
        s = RangeRegex().Replace(s, "$1 rangeto $2");
        var d = s.Normalize(NormalizationForm.FormD);
        var sb = new StringBuilder(d.Length);
        foreach (var c in d)
        {
            var cat = CharUnicodeInfo.GetUnicodeCategory(c);
            if (cat == UnicodeCategory.NonSpacingMark) continue;
            if (c is 'º' or 'ª' or '°') { sb.Append(' '); continue; }
            if (c == '♭') { sb.Append('b'); continue; }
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
