using System.Text.RegularExpressions;

namespace BandApp.PartDetection;

/// <summary>Un nome di strumento trovato in una riga di testo, con gli eventuali numeri di parte (es. "Flauti 1 e 2" -> 1, 2).</summary>
internal sealed record Mention(IReadOnlySet<string> BaseKeys, IReadOnlyList<int> Numbers, bool Strict, string Raw);

internal sealed record Resolved(InstrumentRef Instrument, double Factor);

/// <summary>Riconosce nelle righe di testo i nomi degli strumenti della banda (nomi, abbreviazioni, lingue, numeri di parte).</summary>
internal sealed partial class InstrumentMatcher
{
    private sealed record Entry(InstrumentRef Instrument, string BaseKey, int? Number);

    private sealed class Synonym
    {
        public required string[] Tokens { get; init; }
        public bool Strict { get; init; }
        public HashSet<string> BaseKeys { get; } = new();
    }

    private readonly Dictionary<string, List<Entry>> _byBase = new();
    private readonly List<Synonym> _synonyms;
    private readonly HashSet<string> _words;

    // ---------- numeri di parte ----------

    private static readonly Dictionary<string, int> NumberWords = new()
    {
        ["primo"] = 1, ["prima"] = 1, ["first"] = 1, ["premier"] = 1, ["erste"] = 1, ["primero"] = 1,
        ["secondo"] = 2, ["seconda"] = 2, ["second"] = 2, ["deuxieme"] = 2, ["zweite"] = 2, ["segundo"] = 2,
        ["terzo"] = 3, ["terza"] = 3, ["third"] = 3, ["troisieme"] = 3, ["dritte"] = 3, ["tercero"] = 3,
        ["quarto"] = 4, ["quarta"] = 4, ["fourth"] = 4, ["quatrieme"] = 4, ["vierte"] = 4, ["cuarto"] = 4,
        ["quinto"] = 5, ["fifth"] = 5, ["sesto"] = 6, ["sixth"] = 6,
        ["1st"] = 1, ["ist"] = 1, ["lst"] = 1, ["2nd"] = 2, ["2na"] = 2, ["ind"] = 2, ["znd"] = 2, ["3ra"] = 3, ["dth"] = 4, ["3rd"] = 3, ["4th"] = 4, ["5th"] = 5, ["6th"] = 6,
        ["1er"] = 1, ["1ere"] = 1, ["2eme"] = 2, ["3eme"] = 3, ["4eme"] = 4,
    };

    private static readonly Dictionary<string, int> Romans = new()
    {
        ["i"] = 1, ["ii"] = 2, ["iii"] = 3, ["il"] = 2, ["ll"] = 2, ["lll"] = 3, ["ill"] = 3, ["hi"] = 3, ["lii"] = 3, ["hl"] = 2, ["iv"] = 4, ["v"] = 5, ["vi"] = 6, ["vii"] = 7, ["viii"] = 8,
    };

    private static readonly HashSet<string> Connectors = new() { "e", "ed", "and", "et", "y", "und", "o" };

    // tonalità dopo "in": "Clarinetto in Sib", "Corno in Fa", "Trumpet in Bb"
    private static readonly HashSet<string> Notes = new()
    {
        "do", "re", "mi", "fa", "sol", "la", "si", "sib", "mib", "lab", "reb", "solb", "dob", "fab",
        "c", "d", "e", "f", "g", "a", "b", "bb", "eb", "ab", "db", "gb", "cb", "es", "as", "h",
    };

    private static readonly HashSet<string> Flats = new() { "bemolle", "flat", "diesis", "sharp", "b" };

    [GeneratedRegex(@"(?<=\d)\s*[/,&+]\s*(?=\d)")]
    private static partial Regex NumberJoinRegex();

    // ---------- nomi alternativi comuni (italiano, inglese, francese, tedesco, spagnolo) ----------

    private static readonly Dictionary<string, string[]> Builtin = new()
    {
        ["ottavino"] = new[] { "piccolo", "flautino", "flauto piccolo", "piccolo flute", "petite flute" },
        ["flauto"] = new[] { "flute", "flauti", "flauto traverso", "flute traversiere", "floete", "flote", "flauta", "fluit" },
        ["flauto contralto"] = new[] { "alto flute", "flute alto" },
        ["flauto basso"] = new[] { "bass flute" },
        ["oboe"] = new[] { "oboi", "hautbois", "oboen", "obe" },
        ["corno inglese"] = new[] { "english horn", "cor anglais", "corno ingl" },
        ["fagotto"] = new[] { "bassoon", "basson", "fagott", "fagotti", "fagot" },
        ["controfagotto"] = new[] { "contrabassoon", "contrebasson", "kontrafagott" },
        ["clarinetto"] = new[] { "clarinet", "clarinette", "klarinette", "clarinetti", "clarinete", "bb clarinet", "clarinetto sib", "clarinetto in sib", "clarinet in bb" },
        ["requinto"] = new[] { "eb clarinet", "clarinetto mib", "clarinetto in mib", "clarinete requinto", "clarinet in eb", "eb clarinette", "requinto clarinet" },
        ["clarinetto piccolo"] = new[] { "eb clarinet", "clarinet in eb", "clarinetto mib", "clarinetto in mib", "clarinetto in eb", "quartino", "piccolo clarinet" },
        ["clarinetto basso"] = new[] { "bass clarinet", "clarinette basse", "bassklarinette", "clarinete bajo", "clarinetto basso sib" },
        ["clarinetto contralto"] = new[] { "alto clarinet", "clarinetto alto" },
        ["sax soprano"] = new[] { "soprano sax", "soprano saxophone", "sassofono soprano", "saxophone soprano", "sax sop" },
        ["sax contralto"] = new[] { "alto sax", "alto saxophone", "sax alto", "sassofono contralto", "sassofono alto", "saxophone alto", "alto saxofon", "sax contr" },
        ["sax tenore"] = new[] { "tenor sax", "tenor saxophone", "sassofono tenore", "saxophone tenor", "tenorsaxophon", "sax ten" },
        ["sax baritono"] = new[] { "baritone sax", "baritone saxophone", "bari sax", "sassofono baritono", "saxophone baryton", "sax bar" },
        ["tromba"] = new[] { "trumpet", "trompette", "trompete", "trombe", "trumpet in bb", "tromba in sib", "tromba sib", "trompeta" },
        ["cornetta"] = new[] { "cornet", "cornet a pistons", "cornette", "kornett" },
        ["flicorno soprano"] = new[] { "flugelhorn", "flicorno", "flugel horn", "flicorno sopr", "bugle" },
        ["flicorno contralto"] = new[] { "alto horn", "tenor horn", "genis", "eb horn", "flicorno alto" },
        ["flicorno tenore"] = new[] { "flicorno ten", "tenorhorn" },
        ["flicorno baritono"] = new[] { "baritone", "baritono", "flicorno bar", "baritone horn" },
        ["corno"] = new[] { "horn", "french horn", "cor", "corni", "horn in f", "corno in fa", "waldhorn", "horns", "trompa" },
        ["trombone"] = new[] { "posaune", "trombones", "tromboni", "trombon", "trombone tenore", "tenor trombone" },
        ["trombone basso"] = new[] { "bass trombone", "bassposaune", "trombone bass" },
        ["euphonium"] = new[] { "eufonio", "bombardino", "euphonium bc", "euphonium tc", "baritone euphonium" },
        ["basso tuba"] = new[] { "tuba", "bass tuba", "bass", "eb bass", "bb bass", "bass in eb", "bass in bb", "basses", "bassi", "basso", "tuba in do", "tuba in fa", "tuba in mib", "tuba bass" },
        ["sousaphone"] = new[] { "sousafono", "susafono" },
        ["timpani"] = new[] { "timpano", "timpani", "kettledrums", "pauken", "timbales" },
        ["rullante"] = new[] { "snare drum", "side drum", "tamburo", "caisse claire", "snare", "tamburo rullante", "sn dr", "s dr", "snare dr" },
        ["grancassa"] = new[] { "bass drum", "gran cassa", "grosse caisse", "grosse trommel", "bombo", "bs dr", "b dr", "bass dr" },
        ["piatti"] = new[] { "cymbals", "cymbal", "piatti a due", "cinelli", "piatto", "crash cymbals", "suspended cymbal" },
        ["triangolo"] = new[] { "triangle" },
        ["tamburello"] = new[] { "tambourine", "tamburino" },
        ["glockenspiel"] = new[] { "campanelli", "bells", "orchestra bells", "carillon" },
        ["xilofono"] = new[] { "xylophone", "xylofon", "silofono" },
        ["vibrafono"] = new[] { "vibraphone", "vibes", "vibrafon" },
        ["marimba"] = new[] { "marimba" },
        ["campane tubolari"] = new[] { "tubular bells", "chimes", "campane", "cloches" },
        ["batteria"] = new[] { "drums", "drum set", "drum kit", "drumset", "schlagzeug", "bateria" },
        ["percussioni"] = new[] { "percussion", "percussions", "perc", "percusion", "percussioni varie", "battery" },
        ["violino"] = new[] { "violin", "violon", "violini", "violine", "geige", "violines" },
        ["viola"] = new[] { "viole", "bratsche", "violas" },
        ["violoncello"] = new[] { "cello", "violoncelle", "violoncelli", "celli", "violonchelo", "cellos" },
        ["contrabbasso"] = new[] { "double bass", "stringbass", "string bass", "contrabasso", "kontrabass", "contrebasse", "contrabbassi", "string bass", "doublebass", "contrabass", "contrabasses", "contrebasse" },
        ["arpa"] = new[] { "harp", "harpe", "harfe", "arpa" },
        ["chitarra"] = new[] { "guitar", "guitare", "gitarre", "guitarra", "chitarra classica", "chitarra acustica" },
        ["chitarra elettrica"] = new[] { "electric guitar", "el guitar", "gtr el" },
        ["basso elettrico"] = new[] { "electric bass", "bass guitar", "el bass", "basso el" },
        ["pianoforte"] = new[] { "piano", "klavier", "pf", "pianos" },
        ["tastiera"] = new[] { "keyboard", "keyboards", "synth", "synthesizer", "sintetizzatore", "tastiere" },
        ["organo"] = new[] { "organ", "orgue", "orgel", "organo elettrico" },
        ["fisarmonica"] = new[] { "accordion", "accordeon", "akkordeon" },
        ["direttore"] = new[] { "partitura", "score", "full score", "conductor", "direttore d orchestra", "maestro", "partitura generale", "partitura completa", "conductor score", "particella direttore", "dir", "partition", "partitur" },
        ["voce"] = new[] { "voice", "canto", "vocals", "vocal", "voce solista", "soprano", "cantante" },
    };

    public InstrumentMatcher(IReadOnlyList<InstrumentRef> instruments)
    {
        var syn = new Dictionary<string, Synonym>();

        void AddSynonym(string phrase, string baseKey)
        {
            var tokens = TextTools.Tokens(phrase);
            if (tokens.Length == 0 || tokens.Length > 6) return;
            if (tokens.All(t => int.TryParse(t, out _))) return;
            var key = string.Join(' ', tokens);
            if (!syn.TryGetValue(key, out var s))
            {
                // la tonalità finale ("in Eb") non rende il nome un'abbreviazione: conta solo il nome vero e proprio
                var core = tokens[..CoreLength(tokens)];
                var tiny = core.Count(t => t.Length <= 2);
                var strict = core.Length == 1 ? core[0].Length <= 3 : tiny * 2 >= core.Length;
                s = new Synonym { Tokens = tokens, Strict = strict };
                syn[key] = s;
            }
            s.BaseKeys.Add(baseKey);
        }

        foreach (var inst in instruments)
        {
            var (baseKey, number) = TextTools.SplitNumber(inst.Name);
            if (baseKey.Length == 0) continue;
            if (!_byBase.TryGetValue(baseKey, out var list)) _byBase[baseKey] = list = new List<Entry>();
            list.Add(new Entry(inst, baseKey, number));
        }

        foreach (var (baseKey, entries) in _byBase)
        {
            AddSynonym(baseKey, baseKey);
            foreach (var plural in Plurals(baseKey)) AddSynonym(plural, baseKey);

            // nomi comuni: dal nome dello strumento ("Basso tuba") o, se la banda lo chiama con un nome alternativo ("Tuba", "Bassi"),
            // dalla voce del catalogo che ha quel nome tra gli alternativi
            var builtinKeys = Builtin.ContainsKey(baseKey)
                ? new List<string> { baseKey }
                : Builtin.Where(kv => kv.Value.Any(a => TextTools.Normalize(a) == baseKey)).Select(kv => kv.Key).ToList();
            if (builtinKeys.Count == 1)
            {
                var key = builtinKeys[0];
                if (key != baseKey) AddSynonym(key, baseKey);
                foreach (var a in Builtin[key]) { AddSynonym(a, baseKey); foreach (var p in Plurals(TextTools.Normalize(a))) AddSynonym(p, baseKey); }
            }

            foreach (var e in entries)
                foreach (var alias in e.Instrument.Aliases ?? Array.Empty<string>())
                {
                    // un alias può avere il numero in coda ("Cl. 1"): il numero lo gestisce la ricerca
                    var (aliasBase, _) = TextTools.SplitNumber(alias);
                    AddSynonym(aliasBase, baseKey);
                }
        }

        // nomi di strumenti che la banda non ha: servono per non scambiarli con uno simile ("Eb alto clarinet" non è "Clarinetto 1")
        foreach (var (baseKey, aliases) in Builtin)
        {
            if (_byBase.ContainsKey(baseKey)) continue;
            foreach (var a in new[] { baseKey }.Concat(aliases))
            {
                var n = TextTools.Normalize(a);
                if (n.Length >= 4 || n.Contains(' ')) AddSynonym(n, baseKey);
            }
        }

        // prima i nomi più lunghi; la tonalità finale ("in Bb") non conta come parola del nome, così "Bass Clarinet in Bb"
        // trova "bass clarinet" (2 parole) prima di "clarinet in bb" (1 parola + tonalità)
        _words = syn.Values.Where(x => x.Tokens[0].Length >= 4).Select(x => x.Tokens[0]).ToHashSet();
        _synonyms = syn.Values.OrderByDescending(s => CoreLength(s.Tokens)).ThenByDescending(s => s.Tokens.Length)
                              .ThenByDescending(s => s.Tokens.Sum(t => t.Length)).ToList();
    }

    private static int CoreLength(string[] tokens)
    {
        var n = tokens.Length;
        if (n >= 3 && tokens[n - 2] == "in" && Notes.Contains(tokens[n - 1])) return n - 2;
        if (n >= 4 && tokens[n - 3] == "in" && Notes.Contains(tokens[n - 2]) && Flats.Contains(tokens[n - 1])) return n - 3;
        return n;
    }

    public bool HasInstruments => _byBase.Count > 0;

    /// <summary>Lo strumento "Direttore" della banda (partitura generale), se c'è.</summary>
    public InstrumentRef? ScoreInstrument => _byBase.Values.SelectMany(l => l).Select(e => e.Instrument)
        .FirstOrDefault(i => { var n = TextTools.Normalize(i.Name); return n.Contains("diretto") || n.Contains("conductor") || n.Contains("partitura") || n.Contains("maestro"); });

    /// <summary>Plurali italiani/inglesi dell'ultima parola ("flauto" -> "flauti", "oboe" -> "oboi", "tromba" -> "trombe").</summary>
    private static IEnumerable<string> Plurals(string phrase)
    {
        var t = TextTools.Tokens(phrase);
        if (t.Length == 0) yield break;
        var last = t[^1];
        if (last.Length < 4 || last.All(char.IsDigit)) yield break;
        string? p = last[^1] switch { 'o' => last[..^1] + "i", 'e' => last[..^1] + "i", 'a' => last[..^1] + "e", _ => null };
        if (p is not null) yield return string.Join(' ', t[..^1].Append(p));
        yield return string.Join(' ', t[..^1].Append(last + "s"));
    }

    // ---------- ricerca nel testo ----------

    /// <summary>Trova i nomi di strumento in una riga di testo.</summary>
    public List<Mention> Find(string line)
    {
        var result = new List<Mention>();
        if (!HasInstruments || string.IsNullOrWhiteSpace(line)) return result;

        var joined = NumberJoinRegex().Replace(line, " and ");
        var t = SplitKeyPrefix(TextTools.Tokens(joined));
        if (t.Length == 0) return result;
        var used = new bool[t.Length];

        foreach (var s in _synonyms)
        {
            var len = s.Tokens.Length;
            for (var i = 0; i + len <= t.Length; i++)
            {
                if (!Matches(t, i, s.Tokens, used)) continue;
                // le abbreviazioni valgono solo in righe brevi, che sono quasi solo il titolo della parte
                if (s.Strict && t.Length > 6) continue;

                var end = i + len;
                var start = i;
                var numbers = NumbersAfter(t, end, out var next);
                if (numbers.Count == 0) numbers = NumberBefore(t, i, out start);
                for (var k = start; k < Math.Max(next, end); k++) used[k] = true;
                result.Add(new Mention(s.BaseKeys, numbers, s.Strict, line.Trim()));
            }
        }
        return result;
    }

    private static readonly string[] KeyPrefixes = { "bb", "eb", "ab", "db", "gb", "b", "e", "f", "c", "a", "d", "g" };

    /// <summary>L'OCR a volte attacca la tonalità al nome ("FHORN", "BbCLARINET"): si staccano se il resto è un nome noto.</summary>
    private string[] SplitKeyPrefix(string[] tokens)
    {
        List<string>? list = null;
        for (var i = 0; i < tokens.Length; i++)
        {
            var tk = tokens[i];
            string[]? split = null;
            if (tk.Length >= 5 && !_words.Contains(tk))
                foreach (var pre in KeyPrefixes)
                    if (tk.StartsWith(pre, StringComparison.Ordinal) && _words.Contains(tk[pre.Length..])) { split = new[] { pre, tk[pre.Length..] }; break; }
            if (split is null) { list?.Add(tk); continue; }
            list ??= tokens.Take(i).ToList();
            list.AddRange(split);
        }
        return list?.ToArray() ?? tokens;
    }

    private static bool Matches(string[] t, int at, string[] syn, bool[] used)
    {
        for (var k = 0; k < syn.Length; k++)
            if (used[at + k] || t[at + k] != syn[k]) return false;
        return true;
    }

    private static int? ParseNumber(string token, bool allowRoman)
    {
        if (int.TryParse(token, out var n)) return n is >= 1 and <= 8 ? n : null;
        if (NumberWords.TryGetValue(token, out var w)) return w;
        if (allowRoman && Romans.TryGetValue(token, out var r)) return r;
        return null;
    }

    private static List<int> NumbersAfter(string[] t, int from, out int next)
    {
        var numbers = new List<int>();
        var i = from;
        next = from;

        // "in Sib", "in Fa", "in Bb": la tonalità non è il numero della parte
        if (i + 1 < t.Length && t[i] == "in" && Notes.Contains(t[i + 1]))
        {
            i += 2;
            if (i < t.Length && Flats.Contains(t[i])) i++;
        }

        while (i < t.Length)
        {
            var n = ParseNumber(t[i], allowRoman: true);
            if (n is null) break;
            numbers.Add(n.Value);
            i++;
            if (i + 1 < t.Length && t[i] == "rangeto" && ParseNumber(t[i + 1], true) is { } hi && hi > numbers[^1])
            {
                for (var x = numbers[^1] + 1; x <= hi; x++) numbers.Add(x);
                i += 2;
            }
            if (i + 1 < t.Length && Connectors.Contains(t[i]) && ParseNumber(t[i + 1], true) is not null) { i++; continue; }
            // due numeri romani di seguito ("Flauto I II") sono due parti; due numeri arabi di seguito no (il secondo è la pagina)
            if (i < t.Length && Romans.ContainsKey(t[i]) && Romans.ContainsKey(t[i - 1])) continue;
            break;
        }
        if (numbers.Count > 0) next = i;
        return numbers.Distinct().ToList();
    }

    /// <summary>Numeri prima del nome: "2nd Flute", "1st & 2nd Horns", "3rd and 4th Horns".</summary>
    private static List<int> NumberBefore(string[] t, int at, out int start)
    {
        start = at;
        var numbers = new List<int>();
        var i = at - 1;
        // la tonalità tra numero e nome: "1st Bb Trumpet", "2nd Eb Alto Saxophone" (anche letta male: "£b" diventa "b", "Ey")
        if (i >= 1 && t[i].Length <= 2 && t[i].All(char.IsLetter) && ParseNumber(t[i], allowRoman: false) is null && ParseNumber(t[i - 1], allowRoman: false) is not null) i--;
        while (i >= 0 && ParseNumber(t[i], allowRoman: false) is { } n)
        {
            numbers.Insert(0, n);
            start = i;
            // "1st & 2nd": il simbolo sparisce nella normalizzazione, "1st and 2nd" ha il connettore
            if (i >= 2 && Connectors.Contains(t[i - 1]) && ParseNumber(t[i - 2], false) is not null) i -= 2;
            else i--;
            if (numbers.Count >= 4) break;
        }
        return numbers.Distinct().ToList();
    }

    // ---------- associazione agli strumenti della banda ----------

    /// <summary>Strumenti della banda a cui corrisponde il titolo; vuoto se nella banda non c'è (es. "Flauto 3" quando ci sono solo Flauto 1 e 2).</summary>
    public List<Resolved> Resolve(Mention m)
    {
        var cands = m.BaseKeys.Where(_byBase.ContainsKey).SelectMany(b => _byBase[b]).ToList();
        if (cands.Count == 0) return new List<Resolved>();
        var multiBase = m.BaseKeys.Count(_byBase.ContainsKey) > 1 ? 0.7 : 1.0;

        List<Resolved> hits;
        if (m.Numbers.Count == 0)
        {
            hits = cands.Select(c => new Resolved(c.Instrument, cands.Count == 1 ? 1.0 : 0.75)).ToList();
        }
        else
        {
            var exact = cands.Where(c => c.Number is { } n ? m.Numbers.Contains(n) : m.Numbers.Contains(1)).ToList();
            if (exact.Count > 0) hits = exact.Select(c => new Resolved(c.Instrument, 1.0)).ToList();
            else if (cands.Count == 1 && cands[0].Number is null) hits = new() { new Resolved(cands[0].Instrument, 0.8) };
            else hits = new();
        }
        return hits.Select(h => h with { Factor = h.Factor * multiBase }).ToList();
    }
}
