namespace BandApp.PartDetection;

/// <summary>
/// Individua in un PDF con tutte le sezioni di un brano le pagine di ogni strumento.
/// Non crea PDF separati: restituisce solo l'associazione strumento - pagine.
/// </summary>
public static class PartDetector
{
    private static readonly int[] RotationOrder = { 0, 180, 90, 270 };

    /// <summary>Analizza il PDF. L'OCR è facoltativo: senza, le pagine senza testo restano non leggibili.</summary>
    public static async Task<DetectionResult> DetectAsync(
        byte[] pdf,
        IReadOnlyList<InstrumentRef> instruments,
        IOcrEngine? ocr = null,
        DetectionOptions? options = null,
        IProgress<DetectionProgress>? progress = null,
        CancellationToken cancellationToken = default,
        Func<Task<IPageTextProvider>>? textFallback = null)
    {
        IPageTextProvider provider;
        try { provider = new PdfTextProvider(pdf); }
        catch (PartDetectionException) when (textFallback is not null)
        {
            // il lettore interno non sa aprire il file (es. cifrato, o funzioni non disponibili nel browser): si usa l'alternativa dell'app
            provider = await textFallback();
        }
        using (provider) return await DetectAsync(provider, instruments, ocr, options, progress, cancellationToken);
    }

    public static async Task<DetectionResult> DetectAsync(
        IPageTextProvider pages,
        IReadOnlyList<InstrumentRef> instruments,
        IOcrEngine? ocr = null,
        DetectionOptions? options = null,
        IProgress<DetectionProgress>? progress = null,
        CancellationToken cancellationToken = default)
    {
        options ??= new DetectionOptions();
        var matcher = new InstrumentMatcher(instruments);
        var count = pages.PageCount;

        // 1. testo di tutte le pagine
        var contents = new List<PageContent>(count);
        for (var p = 1; p <= count; p++)
        {
            cancellationToken.ThrowIfCancellationRequested();
            progress?.Report(new DetectionProgress(p, count, "Lettura delle pagine"));
            contents.Add(await pages.ReadAsync(p));
            if (p % 4 == 0) await Task.Yield();
        }

        // 2. righe uguali su quasi tutte le pagine (licenza, filigrana, copyright) non sono contenuto: si tolgono.
        //    Una pagina che resta senza testo è di fatto una scansione o un disegno: va letta con l'OCR.
        contents = StripRepeatedLines(contents);

        var scans = new PageScan?[count];
        var needOcr = new List<int>();
        var thin = new List<int>();
        for (var i = 0; i < count; i++)
        {
            var content = contents[i];
            if (content.IsUsable)
            {
                var scan = new PageScan(i + 1, TextSource.TextLayer, content.RotationDegrees, content.Lines, Evaluate(matcher, content.Lines, options));
                scans[i] = scan;
                if (content.IsThin && !scan.Candidates.Any(c => c.Confidence >= options.MinConfidence)) thin.Add(i);
            }
            else if (ocr is not null && options.UseOcr) needOcr.Add(i);
            else scans[i] = new PageScan(i + 1, TextSource.None, 0, Array.Empty<PageLine>(), new List<Candidate>());
        }

        // l'OCR sulle pagine "magre" serve solo se il PDF è in gran parte scansionato: in un PDF normale la copertina con due parole è solo una copertina
        if (ocr is not null && options.UseOcr && thin.Count > 0 && (count - needOcr.Count - thin.Count) * 2 < count)
            needOcr.AddRange(thin);
        needOcr.Sort();

        // 3. OCR a gruppi di pagine in parallelo, ciascun gruppo parte dalla rotazione trovata dal precedente
        var hint = 0;
        var done = 0;
        var firstGroup = true;
        for (var at = 0; at < needOcr.Count;)
        {
            // la prima pagina da sola: serve a scoprire la rotazione che poi vale per le altre
            var group = needOcr.Skip(at).Take(firstGroup ? 1 : options.OcrConcurrency).ToList();
            at += group.Count; firstGroup = false;
            progress?.Report(new DetectionProgress(group[0] + 1, count, "Riconoscimento del testo (OCR)"));
            var h = hint;
            var results = await Task.WhenAll(group.Select(i => OcrPageAsync(i + 1, ocr!, matcher, options, h, cancellationToken)));
            for (var k = 0; k < group.Count; k++)
            {
                var i = group[k];
                var viaOcr = results[k];
                var existing = scans[i];
                // una pagina "magra" tiene il suo testo se l'OCR non trova un titolo
                if (existing is null || viaOcr.Candidates.Any(c => c.Confidence >= options.MinConfidence)) scans[i] = viaOcr;
                if (viaOcr.Source == TextSource.Ocr && viaOcr.Candidates.Any(c => c.Confidence >= options.MinConfidence)) hint = viaOcr.Rotation;
            }
            done += group.Count;
            await Task.Yield();
        }

        // 4. pagine che iniziano una parte (frontespizio) ma senza nome letto: seconda lettura ingrandita della sola etichetta
        if (ocr is not null && options.UseOcr)
        {
            var all = scans.Select(x => x!).ToList();
            var markers = FindStartMarkers(all, count);
            var retry = markers.Where(pg => scans[pg - 1] is { Source: TextSource.Ocr } sc && !sc.Candidates.Any(c => c.Confidence >= options.MinConfidence) && !sc.Candidates.Any(c => c.Key == "!indice"))
                               .OrderBy(pg => pg).ToList();
            for (var at = 0; at < retry.Count; at += options.OcrConcurrency)
            {
                var group = retry.Skip(at).Take(options.OcrConcurrency).ToList();
                progress?.Report(new DetectionProgress(group[0], count, "Lettura delle etichette"));
                var texts = await Task.WhenAll(group.Select(async pg =>
                {
                    try { return await ocr.RecognizeAsync(pg, scans[pg - 1]!.Rotation, OcrRegion.Label, cancellationToken); }
                    catch (OperationCanceledException) { throw; }
                    catch { return new OcrPageResult("", 0); }
                }));
                for (var k = 0; k < group.Count; k++)
                {
                    var sc = scans[group[k] - 1]!;
                    var lines = texts[k].Text.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries).Select(l => new PageLine(l)).ToList();
                    var cands = Evaluate(matcher, lines, options).Where(c => c.Key != "!indice").ToList();
                    if (cands.Count > 0) scans[group[k] - 1] = sc with { Candidates = cands, Lines = sc.Lines.Concat(lines).ToList() };
                }
                await Task.Yield();
            }
        }

        return Assemble(scans.Select(x => x!).ToList(), count, options, matcher);
    }

    private static List<PageContent> StripRepeatedLines(List<PageContent> contents)
    {
        var n = contents.Count;
        if (n < 4) return contents;
        var repeated = contents.SelectMany(c => c.Lines.Select(l => TextTools.Normalize(l.Text)).Where(t => t.Length >= 8).Distinct())
                               .GroupBy(t => t).Where(g => g.Count() > 0.85 * n).Select(g => g.Key).ToHashSet();
        if (repeated.Count == 0) return contents;
        return contents.Select(c => c.Lines.Any(l => repeated.Contains(TextTools.Normalize(l.Text)))
            ? c with { Lines = c.Lines.Where(l => !repeated.Contains(TextTools.Normalize(l.Text))).ToList() }
            : c).ToList();
    }

    // ---------- OCR con prova delle rotazioni ----------

    private static async Task<PageScan> OcrPageAsync(int page, IOcrEngine ocr, InstrumentMatcher matcher, DetectionOptions options, int hint, CancellationToken ct)
    {
        async Task<PageScan?> Try(int rot)
        {
            OcrPageResult res;
            try { res = await ocr.RecognizeAsync(page, rot, OcrRegion.Header, ct); }
            catch (OperationCanceledException) { throw; }
            catch { return null; }

            var lines = res.Text.Split('\n', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries)
                                .Select(l => new PageLine(l)).ToList();
            var cands = Evaluate(matcher, lines, options);
            var words = TextTools.WordCount(res.Text);
            var quality = Math.Clamp(res.Confidence / 100.0, 0, 1) * Math.Min(1.0, words / 5.0);
            return new PageScan(page, quality >= 0.15 || cands.Count > 0 ? TextSource.Ocr : TextSource.None, rot, lines, cands) { Quality = quality, Words = words };
        }

        bool HasTitle(PageScan s) => s.Candidates.Any(c => c.Confidence >= options.MinConfidence);

        // prima la rotazione dell'ultima pagina letta: di solito è quella giusta
        var first = await Try(hint);
        if (first is not null && (HasTitle(first) || (first.Quality >= 0.55 && first.Words >= 5))) return first;

        // altrimenti le altre rotazioni, tutte insieme (l'app può leggerle in parallelo)
        var others = RotationOrder.Where(r => r != hint).ToList();
        var results = (await Task.WhenAll(others.Select(Try))).Where(r => r is not null).Select(r => r!).ToList();
        if (first is not null) results.Insert(0, first);
        ct.ThrowIfCancellationRequested();

        var withTitle = results.Where(HasTitle).OrderByDescending(r => r.Candidates.Max(c => c.Confidence)).ThenByDescending(r => r.Quality).FirstOrDefault();
        if (withTitle is not null) return withTitle;
        // nessun titolo in nessuna rotazione: la pagina è di continuazione. Si tiene la rotazione suggerita: scegliere "la più leggibile"
        // sarebbe fuorviante (una filigrana verticale si legge benissimo a 90° o 270° anche su una pagina dritta)
        return first ?? results.OrderByDescending(r => r.Quality).FirstOrDefault()
               ?? new PageScan(page, TextSource.None, 0, Array.Empty<PageLine>(), new List<Candidate>());
    }

    // ---------- ricerca dei titoli in una pagina ----------

    private static List<Candidate> Evaluate(InstrumentMatcher matcher, IReadOnlyList<PageLine> lines, DetectionOptions options)
    {
        var found = new Dictionary<string, Candidate>();
        var n = lines.Count;
        if (n == 0) return new List<Candidate>();
        var maxSize = lines.Max(l => l.Size);

        for (var idx = 0; idx < n; idx++)
        {
            var line = lines[idx];
            double loc;
            if (idx < options.HeaderLines) loc = idx < 4 ? 0.9 : 0.8;
            else if (idx >= n - options.FooterLines) loc = 0.7;
            else loc = 0.4;

            if (loc < 0.5 && TextTools.Tokens(line.Text).Length > 6) continue;   // nel corpo della pagina contano solo righe brevi

            foreach (var m in matcher.Find(line.Text))
            {
                var baseConf = loc + (maxSize > 0 && line.Size >= 0.9 * maxSize ? 0.05 : 0) - (m.Strict ? 0.15 : 0);
                var resolved = matcher.Resolve(m);
                var label = Short(m.Raw);
                if (resolved.Count == 0)
                {
                    Keep(found, "?" + TextTools.Normalize(label), null, label, baseConf);
                    continue;
                }
                foreach (var r in resolved)
                    Keep(found, r.Instrument.Id.ToString(), r.Instrument, label, baseConf * r.Factor);
            }
        }
        // un elenco di strumenti (indice, organico, partitura con i nomi dei righi) non è il titolo di una parte:
        // con molti strumenti nella stessa pagina si tiene solo la partitura, se c'è
        if (found.Count >= 5)
        {
            foreach (var k in found.Where(kv => !(IsScore(kv.Value) && kv.Value.Confidence >= 0.85)).Select(kv => kv.Key).ToList()) found.Remove(k);
            found["!indice"] = new Candidate("!indice", null, "Elenco di strumenti", 0);
        }
        return found.Values.OrderByDescending(c => c.Confidence).ToList();
    }

    private static bool IsScore(Candidate c)
    {
        if (c.Instrument is null) return false;
        var n = TextTools.Normalize(c.Instrument.Name);
        return n.Contains("diretto") || n.Contains("conductor") || n.Contains("partitura") || n.Contains("score") || n.Contains("maestro");
    }

    private static void Keep(Dictionary<string, Candidate> found, string key, InstrumentRef? inst, string label, double conf)
    {
        if (!found.TryGetValue(key, out var old) || conf > old.Confidence)
            found[key] = new Candidate(key, inst, label, conf);
    }

    private static string Short(string s) => s.Length <= 50 ? s : s[..50].TrimEnd() + "…";

    // ---------- costruzione delle parti ----------

    private static DetectionResult Assemble(List<PageScan> scans, int pageCount, DetectionOptions options, InstrumentMatcher matcher)
    {
        // righe identiche su più della metà delle pagine (titolo del brano, compositore, copyright) non sono titoli di parte
        if (pageCount >= 4)
        {
            var repeated = scans.SelectMany(s => s.Lines.Select(l => TextTools.Normalize(l.Text)).Where(t => t.Length > 0).Distinct())
                                .GroupBy(t => t).Where(g => g.Count() > 0.55 * pageCount).Select(g => g.Key).ToHashSet();
            if (repeated.Count > 0)
                for (var i = 0; i < scans.Count; i++)
                {
                    var s = scans[i];
                    if (!s.Lines.Any(l => repeated.Contains(TextTools.Normalize(l.Text)))) continue;
                    var cleaned = s.Lines.Select(l => repeated.Contains(TextTools.Normalize(l.Text)) ? l with { Text = "" } : l).ToList();
                    scans[i] = s with { Candidates = Evaluate(matcher, cleaned, options) };
                }
        }

        // titoli del brano che contengono per caso il nome di uno strumento ("Trumpet Voluntary") compaiono su quasi ogni pagina: si scartano
        var perKey = scans.SelectMany(s => s.Candidates.Where(c => c.Confidence >= options.MinConfidence).Select(c => c.Key).Distinct())
                          .GroupBy(k => k).ToDictionary(g => g.Key, g => g.Count());
        var noise = new HashSet<string>();
        if (pageCount >= 4 && perKey.Count >= 3)
            foreach (var (key, n) in perKey)
                if (n > 0.55 * pageCount) noise.Add(key);
        // un titolo esplicito (alta fiducia) vale comunque, anche se lo strumento compare spesso
        bool IsNoise(Candidate c) => noise.Contains(c.Key) && c.Confidence < 0.85;

        var markers = FindStartMarkers(scans, pageCount);

        var diagnostics = new List<PageDiagnostic>();
        var parts = new List<DetectedPart>();
        var unmatched = new List<UnmatchedPart>();
        var unassigned = new List<PageRange>();

        string? currentKey = null;
        var open = new List<(Candidate Cand, int From)>();

        void Close(int lastPage)
        {
            foreach (var (c, from) in open)
            {
                if (c.Instrument is { } inst) parts.Add(new DetectedPart(inst, from, lastPage, Math.Round(c.Confidence, 2), c.Label));
                else unmatched.Add(new UnmatchedPart(c.Label, from, lastPage));
            }
            open.Clear();
        }

        void Unassigned(int page)
        {
            if (unassigned.Count > 0 && unassigned[^1].To == page - 1) unassigned[^1] = unassigned[^1] with { To = page };
            else unassigned.Add(new PageRange(page, page));
        }

        foreach (var s in scans)
        {
            var active = s.Candidates.Where(c => c.Confidence >= options.MinConfidence && !IsNoise(c)).ToList();
            // pagina con il frontespizio del brano (titolo ripetuto solo sulle prime pagine di ogni parte) ma senza strumento riconosciuto:
            // è l'inizio di una parte che non so nominare
            if (active.Count == 0 && markers.Contains(s.Page) && !s.Candidates.Any(c => c.Key == "!indice"))
                active.Add(new Candidate("?inizio-" + s.Page, null, "Parte non riconosciuta", options.MinConfidence));
            var key = string.Join("|", active.Select(c => c.Key).OrderBy(k => k, StringComparer.Ordinal));
            var starts = false;
            var isIndex = active.Count == 0 && s.Candidates.Any(c => c.Key == "!indice");

            if (isIndex)
            {
                // elenco dell'organico: non appartiene a nessuna parte e interrompe quella precedente
                Close(s.Page - 1);
                currentKey = null;
                Unassigned(s.Page);
            }
            else if (active.Count == 0)
            {
                if (open.Count == 0) Unassigned(s.Page);
            }
            else if (key != currentKey)
            {
                Close(s.Page - 1);
                foreach (var c in active) open.Add((c, s.Page));
                currentKey = key;
                starts = true;
            }

            diagnostics.Add(new PageDiagnostic(
                s.Page, s.Source, s.Rotation,
                string.Join(" / ", s.Lines.Take(2).Select(l => l.Text)),
                s.Candidates.Select(c => $"{c.Label} ({c.Confidence:0.##})").ToList(),
                starts));
        }
        Close(pageCount);

        // partitura generale: nelle edizioni a stampa precede le parti dei singoli strumenti ed è l'ultimo gruppo di pagine
        // "senza nome" prima della prima parte riconosciuta (l'elenco dell'organico in coda al gruppo non ne fa parte)
        if (matcher.ScoreInstrument is { } score && parts.All(p => p.Instrument.Id != score.Id) && parts.Count >= 3)
        {
            var firstPart = parts.Min(p => p.FromPage);
            var scoreRange = unmatched.Where(u => u.Label == "Parte non riconosciuta" && u.ToPage < firstPart)
                                      .OrderByDescending(u => u.FromPage).FirstOrDefault();
            if (scoreRange is not null)
            {
                var to = scoreRange.ToPage;
                while (to > scoreRange.FromPage && scans[to - 1].Candidates.Any(c => c.Key == "!indice")) to--;
                unmatched.Remove(scoreRange);
                parts.Add(new DetectedPart(score, scoreRange.FromPage, to, 0.5, "Partitura generale (dedotta)"));
                for (var pg = to + 1; pg <= scoreRange.ToPage; pg++) Unassigned(pg);
            }
        }

        // gli intervalli non continui di uno stesso strumento restano separati: l'app sceglie con BestPerInstrument()
        parts = parts.OrderBy(p => p.FromPage).ThenBy(p => p.Instrument.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
        var merged = new List<PageRange>();
        foreach (var r in unassigned.OrderBy(r => r.From))
            if (merged.Count > 0 && r.From <= merged[^1].To + 1) merged[^1] = merged[^1] with { To = Math.Max(merged[^1].To, r.To) };
            else merged.Add(r);
        return new DetectionResult(pageCount, parts, merged, unmatched, diagnostics);
    }


    // ---------- inizio parte dal frontespizio ----------

    /// <summary>
    /// Nelle edizioni a stampa il titolo del brano compare in cima alla prima pagina di ogni parte e non sulle pagine seguenti.
    /// Si cerca la riga (anche con piccoli errori di OCR) che ricorre su molte pagine ma non su tutte.
    /// </summary>
    private static HashSet<int> FindStartMarkers(List<PageScan> scans, int pageCount)
    {
        var result = new HashSet<int>();
        if (pageCount < 6) return result;

        var clusters = new List<(string Rep, HashSet<int> Pages)>();
        foreach (var s in scans)
        {
            foreach (var line in s.Lines.Take(6).Select(l => TextTools.Normalize(l.Text)).Where(t => t.Length >= 10 && t.Contains(' ')).Distinct())
            {
                var hit = clusters.FindIndex(c => Similar(c.Rep, line));
                if (hit < 0) clusters.Add((line, new HashSet<int> { s.Page }));
                else clusters[hit].Pages.Add(s.Page);
            }
        }
        var best = clusters.OrderByDescending(c => c.Pages.Count).FirstOrDefault();
        if (best.Pages is null) return result;
        // deve ricorrere su parecchie pagine, ma non su tutte (altrimenti è un'intestazione fissa)
        if (best.Pages.Count < Math.Max(4, pageCount * 0.12) || best.Pages.Count > pageCount * 0.9) return result;
        return best.Pages;
    }

    private static bool Similar(string a, string b)
    {
        if (a == b) return true;
        var max = Math.Max(a.Length, b.Length);
        if (Math.Abs(a.Length - b.Length) > max * 0.2) return false;
        return Distance(a, b) <= max * 0.18;
    }

    private static int Distance(string a, string b)
    {
        var prev = new int[b.Length + 1];
        var cur = new int[b.Length + 1];
        for (var j = 0; j <= b.Length; j++) prev[j] = j;
        for (var i = 1; i <= a.Length; i++)
        {
            cur[0] = i;
            for (var j = 1; j <= b.Length; j++)
                cur[j] = Math.Min(Math.Min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
            (prev, cur) = (cur, prev);
        }
        return prev[b.Length];
    }

    private sealed record Candidate(string Key, InstrumentRef? Instrument, string Label, double Confidence);

    private sealed record PageScan(int Page, TextSource Source, int Rotation, IReadOnlyList<PageLine> Lines, List<Candidate> Candidates)
    {
        public double Quality { get; init; }
        public int Words { get; init; }
    }
}
