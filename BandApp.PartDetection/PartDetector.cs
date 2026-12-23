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

        // testo del PDF di traverso: si raddrizza la pagina solo se i righi lo confermano (un avviso di copyright scritto in verticale
        // su una pagina dritta non deve farla girare)
        if (ocr is not null)
            for (var i = 0; i < count; i++)
            {
                if (scans[i] is not { Source: TextSource.TextLayer, Rotation: 90 or 270 } sc) continue;
                StaffOrientation staff;
                try { staff = await ocr.DetectStaffOrientationAsync(i + 1, cancellationToken); }
                catch (OperationCanceledException) { throw; }
                catch { continue; }
                if (staff == StaffOrientation.Horizontal) scans[i] = sc with { Rotation = 0 };
                // l'immagine della pagina resta in memoria per l'OCR, che qui non serve: si libera subito
                try { await ocr.ReleaseMemoryAsync(); } catch { /* facoltativo */ }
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
                if (viaOcr.Source == TextSource.Ocr && (viaOcr.Decisive || viaOcr.Candidates.Any(c => c.Confidence >= options.MinConfidence))) hint = viaOcr.Rotation;
            }
            done += group.Count;
            // sul telefono la memoria è poca: le immagini delle pagine già lette non servono più
            try { await ocr!.ReleaseMemoryAsync(); } catch { /* facoltativo */ }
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
                    if (cands.Count > 0) scans[group[k] - 1] = sc with { Candidates = cands, Lines = lines.Concat(sc.Lines).ToList() };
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

        // i righi del pentagramma dicono se la pagina è di lato o no: restano da provare due rotazioni invece di quattro
        StaffOrientation staff;
        try { staff = await ocr.DetectStaffOrientationAsync(page, ct); }
        catch (OperationCanceledException) { throw; }
        catch { staff = StaffOrientation.Unknown; }
        var allowed = staff switch
        {
            StaffOrientation.Horizontal => new[] { 0, 180 },
            StaffOrientation.Vertical => new[] { 90, 270 },
            _ => RotationOrder,
        };
        // la rotazione della pagina precedente vale se è compatibile con i righi; altrimenti la più vicina
        if (!allowed.Contains(hint)) hint = staff == StaffOrientation.Vertical ? (hint == 180 ? 270 : 90) : (hint == 270 ? 180 : 0);

        // prima la rotazione dell'ultima pagina letta: di solito è quella giusta
        var first = await Try(hint);
        if (first is not null && (HasTitle(first) || (first.Quality >= 0.55 && first.Words >= 5))) return first;
        if (staff != StaffOrientation.Unknown)
        {
            // righi noti: resta da scegliere tra due versi opposti. Il testo scritto al contrario non si legge, quindi qui si può
            // scegliere il verso più leggibile (una filigrana di lato non inganna: girata di 180° resta illeggibile)
            var flipped = await Try((hint + 180) % 360);
            ct.ThrowIfCancellationRequested();
            // capovolgere la pagina richiede un titolo vero o un testo chiaramente più leggibile: due letture rovinate di una partitura
            // (righi fitti, nessun titolo) danno sigle a caso come "TR" in tutti e due i versi
            if (flipped is not null && HasTitle(flipped)
                && (flipped.Candidates.Max(c => c.Confidence) >= 0.8 || first is null || flipped.Quality > first.Quality * 1.5))
                return flipped with { Decisive = true };
            if (first is null) return flipped ?? new PageScan(page, TextSource.None, hint, Array.Empty<PageLine>(), new List<Candidate>());
            if (flipped is not null && flipped.Quality > first.Quality * 2 && flipped.Quality >= 0.3) return flipped with { Decisive = true };
            return first with { Decisive = first.Quality > (flipped?.Quality ?? 0) * 1.5 && first.Quality >= 0.2 };
        }

        // altrimenti le altre rotazioni, tutte insieme (l'app può leggerle in parallelo)
        var others = allowed.Where(r => r != hint).ToList();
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

    private static List<Candidate> Evaluate(InstrumentMatcher matcher, IReadOnlyList<PageLine> lines, DetectionOptions options, bool collapseIndex = true)
    {
        var found = new Dictionary<string, Candidate>();
        var mentions = new HashSet<string>();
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
                mentions.Add(string.Join(",", m.BaseKeys.OrderBy(k => k, StringComparer.Ordinal)) + "#" + string.Join(",", m.Numbers));
                var baseConf = loc + (maxSize > 0 && line.Size >= 0.9 * maxSize ? 0.05 : 0) - (m.Strict ? 0.15 : 0);
                var resolved = matcher.Resolve(m);
                var label = Short(m.Raw);
                if (resolved.Count == 0)
                {
                    // strumento che la banda non ha: la chiave è lo strumento (non il testo), così "Piano" e "2 Piano" sono la stessa parte
                    var unknownKey = string.Join(",", m.BaseKeys.OrderBy(k => k, StringComparer.Ordinal)) + "#" + string.Join(",", m.Numbers.OrderBy(x => x));
                    Keep(found, "?" + (m.BaseKeys.Count > 0 ? unknownKey : TextTools.Normalize(label)), null, label, baseConf);
                    continue;
                }
                foreach (var r in resolved)
                    Keep(found, r.Instrument.Id.ToString(), r.Instrument, label, baseConf * r.Factor);
            }
        }
        // un elenco di strumenti (indice, organico, partitura con i nomi dei righi) non è il titolo di una parte:
        // con molti strumenti nella stessa pagina si tiene solo la partitura, se c'è
        // (si contano gli strumenti nominati, non le parti: "Flute, Clarinet, Horn 1&2" sono tre nomi anche se valgono sette parti)
        if (collapseIndex && found.Count >= 5 && mentions.Count >= 4)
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

        var strongUnmatched = new HashSet<int>();   // inizi sicuri di parti di strumenti che la banda non ha
        string? currentKey = null;
        var open = new List<(Candidate Cand, int From)>();

        void Close(int lastPage)
        {
            foreach (var (c, from) in open)
            {
                if (c.Instrument is { } inst) parts.Add(new DetectedPart(inst, from, lastPage, Math.Round(c.Confidence, 2), c.Label));
                else
                {
                    unmatched.Add(new UnmatchedPart(c.Label, from, lastPage));
                    if (c.Confidence >= 0.85) strongUnmatched.Add(from);
                }
            }
            open.Clear();
        }

        void Unassigned(int page)
        {
            if (unassigned.Count > 0 && unassigned[^1].To == page - 1) unassigned[^1] = unassigned[^1] with { To = page };
            else unassigned.Add(new PageRange(page, page));
        }

        var lineTokens = scans.Select(sc => sc.Lines.Select(l => TextTools.Tokens(l.Text).ToHashSet()).Where(t => t.Count >= 3).ToList()).ToList();
        bool RepeatedElsewhere(string text, int page)
        {
            var t = TextTools.Tokens(text).ToHashSet();
            if (t.Count < 3) return false;
            var pages = 0;
            for (var i = 0; i < lineTokens.Count && pages < 3; i++)
                if (i != page - 1 && lineTokens[i].Any(o => o.Intersect(t).Count() >= 0.7 * Math.Max(o.Count, t.Count))) pages++;
            return pages >= 3;
        }

        foreach (var s in scans)
        {
            var active = s.Candidates.Where(c => c.Confidence >= options.MinConfidence && !IsNoise(c)).ToList();
            // "Full score" insieme al nome di una parte (testo nascosto rimasto nel PDF, intestazione dell'edizione): conta la parte
            if (matcher.ScoreInstrument is { } scoreI && active.Count > 1 && active.Any(c => c.Instrument?.Id == scoreI.Id) && active.Any(c => c.Instrument is not null && c.Instrument.Id != scoreI.Id))
                active = active.Where(c => c.Instrument?.Id != scoreI.Id).ToList();
            // pagina con il frontespizio del brano (titolo ripetuto solo sulle prime pagine di ogni parte) ma senza strumento riconosciuto:
            // è l'inizio di una parte che non so nominare
            if (active.Count == 0 && markers.Contains(s.Page) && !s.Candidates.Any(c => c.Key == "!indice"))
                active.Add(new Candidate("?inizio-" + s.Page, null, "Parte non riconosciuta", options.MinConfidence));
            var isIndex = active.Count == 0 && s.Candidates.Any(c => c.Key == "!indice");
            var inScore = matcher.ScoreInstrument is { } scoreO && open.Any(o => o.Cand.Instrument?.Id == scoreO.Id);
            if (isIndex && !inScore && markers.Contains(s.Page))
            {
                // frontespizio con molti strumenti nell'intestazione (es. "Percussion: Bass Drum, Sus. Cym., Triangle..."):
                // non è l'elenco dell'organico ma l'inizio di una parte che li suona tutti
                // senza le righe che si ripetono (anche lette un po' diverse) nelle altre pagine: sottotitolo, editore...
                var own = s.Lines.Where(l => !RepeatedElsewhere(l.Text, s.Page)).ToList();
                active = Evaluate(matcher, own, options, collapseIndex: false)
                    .Where(c => c.Confidence >= options.MinConfidence && !IsNoise(c)).ToList();
                if (active.Count == 0) active.Add(new Candidate("?inizio-" + s.Page, null, "Parte non riconosciuta", options.MinConfidence));
                isIndex = false;
            }
            var key = string.Join("|", active.Select(c => c.Key).OrderBy(k => k, StringComparer.Ordinal));
            var starts = false;

            if (isIndex && inScore)
            {
                // nella partitura ogni pagina elenca i righi di tutti gli strumenti: è la partitura che continua
            }
            else if (isIndex)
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
            else if (key != currentKey && IsNumberedContinuation(s.Page, active, open))
            {
                // "2 Clarinetto basso", "Clarinetto basso 3": è il numero di pagina della stessa parte, non una parte nuova
            }
            else if (key != currentKey && open.Count > 0 && !markers.Contains(s.Page)
                     && open.All(o => active.Any(c => c.Key == o.Cand.Key))
                     && active.Where(c => !open.Any(o => o.Cand.Key == c.Key)).All(c => c.Confidence < 0.85))
            {
                // la stessa parte più un nome letto meno bene (es. "Cl. 2" scritto sopra un rigo della parte di sax): si continua
            }
            else if (key != currentKey || (markers.Contains(s.Page) && open.Count > 0 && !markers.Contains(open.Min(o => o.From))))
            {
                // un frontespizio apre una parte nuova anche con lo stesso strumento, se ciò che precede non parte da un frontespizio
                // (es. "Picc." ultimo rigo letto nella partitura, poi la parte "Piccolo")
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

        // con il frontespizio (titolo del brano sulla prima pagina di ogni parte) uno strumento che ha già una parte che inizia
        // da un frontespizio non può iniziarne un'altra in una pagina qualsiasi: è il nome di un rigo della partitura
        // (o un'indicazione nella musica). Quelle pagine restano a ciò che le precede.
        if (markers.Count > 0) DropStrayStarts(parts, unmatched, markers, Unassigned, matcher.ScoreInstrument);
        MoveLeadingPages(parts, scans, matcher.ScoreInstrument);
        if (markers.Count > 0 && matcher.ScoreInstrument is { } scoreA) AbsorbIntoScore(parts, unmatched, markers, scoreA);

        // più pagine di seguito con i nomi di tutti gli strumenti, prima delle parti: non è l'elenco dell'organico (una pagina)
        // ma la partitura, che su ogni pagina scrive i nomi dei righi
        if (matcher.ScoreInstrument is { } sc0 && parts.All(p => p.Instrument.Id != sc0.Id) && parts.Count >= 3)
        {
            var firstPart = parts.Min(p => p.FromPage);
            bool IsIndex(int pg) => scans[pg - 1].Candidates.Any(c => c.Key == "!indice");
            (int From, int To)? best = null;
            for (var pg = 1; pg < firstPart; pg++)
            {
                if (!IsIndex(pg)) continue;
                var end = pg;
                while (end + 1 < firstPart && IsIndex(end + 1)) end++;
                if (end > pg && (best is null || end - pg > best.Value.To - best.Value.From)) best = (pg, end);
                pg = end;
            }
            if (best is { } run)
            {
                parts.Add(new DetectedPart(sc0, run.From, run.To, 0.6, "Partitura generale (righi di tutti gli strumenti)"));
                for (var i = unassigned.Count - 1; i >= 0; i--)
                {
                    var r = unassigned[i];
                    if (r.To < run.From || r.From > run.To) continue;
                    unassigned.RemoveAt(i);
                    if (r.From < run.From) unassigned.Add(r with { To = run.From - 1 });
                    if (r.To > run.To) unassigned.Add(r with { From = run.To + 1 });
                }
            }
        }

        // partitura generale: nelle edizioni a stampa precede le parti dei singoli strumenti ed è l'ultimo gruppo di pagine
        // "senza nome" prima della prima parte riconosciuta (l'elenco dell'organico in coda al gruppo non ne fa parte)
        if (matcher.ScoreInstrument is { } score && parts.Count(p => p.Instrument.Id != score.Id) >= 3)
        {
            var firstPart = parts.Where(p => p.Instrument.Id != score.Id).Min(p => p.FromPage);
            var scoreRange = unmatched.Where(u => u.Label == "Parte non riconosciuta" && u.ToPage < firstPart)
                                      .OrderByDescending(u => u.FromPage).FirstOrDefault();
            // la copertina della partitura ("Conductor") può già essere stata riconosciuta: la partitura vera la segue
            var cover = scoreRange is null ? null : parts.FirstOrDefault(p => p.Instrument.Id == score.Id && p.ToPage == scoreRange.FromPage - 1);
            if (scoreRange is not null && (cover is not null || parts.All(p => p.Instrument.Id != score.Id)))
            {
                var to = scoreRange.ToPage;
                while (to > scoreRange.FromPage && scans[to - 1].Candidates.Any(c => c.Key == "!indice")) to--;
                unmatched.Remove(scoreRange);
                if (cover is not null) { parts.Remove(cover); parts.Add(cover with { ToPage = to }); }
                else parts.Add(new DetectedPart(score, scoreRange.FromPage, to, 0.5, "Partitura generale (dedotta)"));
                for (var pg = to + 1; pg <= scoreRange.ToPage; pg++) Unassigned(pg);
            }
        }

        // la partitura continua fino alla prima parte: le pagine senza nome tra le due sono sue (i righi della partitura non hanno titolo)
        if (matcher.ScoreInstrument is { } sc2 && parts.Any(p => p.Instrument.Id != sc2.Id))
        {
            var firstPart = parts.Where(p => p.Instrument.Id != sc2.Id).Min(p => p.FromPage);
            var cover = parts.Where(p => p.Instrument.Id == sc2.Id && p.ToPage < firstPart).OrderByDescending(p => p.ToPage).FirstOrDefault();
            if (cover is not null && cover.ToPage < firstPart - 1)
            {
                var gap = Enumerable.Range(cover.ToPage + 1, firstPart - 1 - cover.ToPage).ToList();
                bool Free(int pg) => unassigned.Any(r => r.From <= pg && pg <= r.To);
                if (gap.All(Free))
                {
                    var to = firstPart - 1;
                    while (to > cover.ToPage && scans[to - 1].Candidates.Any(c => c.Key == "!indice")) to--;
                    if (to > cover.ToPage)
                    {
                        parts.Remove(cover);
                        parts.Add(cover with { ToPage = to });
                        for (var i = unassigned.Count - 1; i >= 0; i--)
                        {
                            var r = unassigned[i];
                            if (r.To < cover.ToPage + 1 || r.From > to) continue;
                            unassigned.RemoveAt(i);
                            if (r.From < cover.ToPage + 1) unassigned.Add(r with { To = cover.ToPage });
                            if (r.To > to) unassigned.Add(r with { From = to + 1 });
                        }
                    }
                }
            }
        }

        // scansioni con un testo OCR di pessima qualità già nel PDF (es. Acrobat): nella partitura i nomi dei righi letti male
        // danno inizi di parte deboli e pagine senza nome. Se prima della prima parte "sicura" c'è una prova della partitura
        // (una parte del Direttore o almeno due pagine con i nomi di tutti gli strumenti), tutto il blocco è la partitura.
        if (matcher.ScoreInstrument is { } sc3)
        {
            bool Strong(DetectedPart p) => p.Instrument.Id != sc3.Id && (p.Confidence >= 0.85 || markers.Contains(p.FromPage));
            var strong = parts.Where(Strong).ToList();
            // anche una parte di uno strumento che la banda non ha (es. Arpa) è un inizio sicuro, se parte da un frontespizio o da un titolo chiaro
            var namedStarts = unmatched.Where(u => u.Label != "Parte non riconosciuta" && (markers.Contains(u.FromPage) || strongUnmatched.Contains(u.FromPage))).Select(u => u.FromPage);
            if (strong.Count >= 3)
            {
                var firstStrong = strong.Select(p => p.FromPage).Concat(namedStarts).Min();
                bool IsIndex(int pg) => scans[pg - 1].Candidates.Any(c => c.Key == "!indice");
                var indexPages = Enumerable.Range(1, firstStrong - 1).Where(IsIndex).ToList();
                var scoreHere = parts.Where(p => p.Instrument.Id == sc3.Id && p.FromPage < firstStrong).ToList();
                if (scoreHere.Count > 0 || indexPages.Count >= 2)
                {
                    var starts = scoreHere.Select(p => p.FromPage)
                        .Concat(indexPages.Take(1))
                        .Concat(unmatched.Where(u => u.Label == "Parte non riconosciuta" && u.FromPage < firstStrong).Select(u => u.FromPage));
                    var from = starts.Min();
                    var to = firstStrong - 1;
                    while (to > from && IsIndex(to) && !scoreHere.Any(p => p.ToPage >= to)) to--;
                    var label = scoreHere.FirstOrDefault()?.Label ?? "Partitura generale (dedotta)";
                    var conf = scoreHere.Count > 0 ? scoreHere.Max(p => p.Confidence) : 0.5;
                    parts.RemoveAll(p => p.FromPage >= from && p.FromPage < firstStrong);
                    unmatched.RemoveAll(u => u.FromPage >= from && u.FromPage < firstStrong);
                    parts.Add(new DetectedPart(sc3, from, to, conf, label));
                    for (var i = unassigned.Count - 1; i >= 0; i--)
                    {
                        var r = unassigned[i];
                        if (r.To < from || r.From > to) continue;
                        unassigned.RemoveAt(i);
                        if (r.From < from) unassigned.Add(r with { To = from - 1 });
                        if (r.To > to) unassigned.Add(r with { From = to + 1 });
                    }
                    for (var pg = to + 1; pg < firstStrong; pg++)
                        if (!parts.Any(p => p.FromPage <= pg && pg <= p.ToPage) && !unassigned.Any(r => r.From <= pg && pg <= r.To)) Unassigned(pg);
                }
            }
        }

        // gli intervalli non continui di uno stesso strumento restano separati: l'app sceglie con BestPerInstrument()
        parts = parts.OrderBy(p => p.FromPage).ThenBy(p => p.Instrument.Name, StringComparer.CurrentCultureIgnoreCase).ToList();
        var merged = new List<PageRange>();
        foreach (var r in unassigned.OrderBy(r => r.From))
            if (merged.Count > 0 && r.From <= merged[^1].To + 1) merged[^1] = merged[^1] with { To = Math.Max(merged[^1].To, r.To) };
            else merged.Add(r);
        SmoothRotations(parts, unmatched, scans, diagnostics);
        return new DetectionResult(pageCount, parts, merged, unmatched, diagnostics);
    }


    /// <summary>
    /// Dentro una parte le pagine hanno quasi sempre lo stesso verso: una pagina letta con l'OCR in un verso diverso da quasi tutte
    /// le altre, senza un titolo chiaro né un testo ben leggibile, segue le altre (una lettura rovinata non deve capovolgerla).
    /// </summary>
    private static void SmoothRotations(List<DetectedPart> parts, List<UnmatchedPart> unmatched, List<PageScan> scans, List<PageDiagnostic> diagnostics)
    {
        var ranges = parts.Select(p => (p.FromPage, p.ToPage)).Concat(unmatched.Select(u => (u.FromPage, u.ToPage))).Distinct().ToList();
        foreach (var (from, to) in ranges)
        {
            var pages = Enumerable.Range(from, to - from + 1).Where(pg => pg >= 1 && pg <= scans.Count && scans[pg - 1].Source == TextSource.Ocr).ToList();
            if (pages.Count < 3) continue;
            var major = pages.GroupBy(pg => scans[pg - 1].Rotation).OrderByDescending(g => g.Count()).First();
            if (major.Count() < pages.Count * 0.6) continue;
            foreach (var pg in pages)
            {
                var sc = scans[pg - 1];
                if (sc.Rotation == major.Key || sc.Quality >= 0.5 || sc.Candidates.Any(c => c.Confidence >= 0.8)) continue;
                // stesso asse (0/180 o 90/270): solo il verso è in dubbio; un asse diverso lo dicono i righi, e si lascia
                if ((sc.Rotation - major.Key + 360) % 180 != 0) continue;
                scans[pg - 1] = sc with { Rotation = major.Key };
                var i = diagnostics.FindIndex(d => d.Page == pg);
                if (i >= 0) diagnostics[i] = diagnostics[i] with { RotationDegrees = major.Key };
            }
        }
    }

    /// <summary>
    /// Dopo l'inizio della partitura (titolo chiaro "Full score"), i nomi degli strumenti sono quelli dei righi: una parte che
    /// comincia in una pagina senza frontespizio fa parte della partitura (es. "Piano" letto a sinistra di un rigo). Così anche la
    /// prima pagina di musica subito dopo la copertina della partitura, che ripete il titolo del brano come un frontespizio,
    /// se non ha un nome di strumento chiaro.
    /// </summary>
    private static void AbsorbIntoScore(List<DetectedPart> parts, List<UnmatchedPart> unmatched, HashSet<int> markers, InstrumentRef score)
    {
        // solo se le parti del PDF iniziano (quasi) tutte da un frontespizio: allora una parte senza frontespizio non è una parte
        var starts = parts.Where(p => p.Instrument.Id != score.Id).Select(p => p.FromPage).Concat(unmatched.Select(u => u.FromPage)).Distinct().ToList();
        if (starts.Count < 3 || starts.Count(markers.Contains) < starts.Count * 0.8) return;
        foreach (var d0 in parts.Where(p => p.Instrument.Id == score.Id && p.Confidence >= 0.85).OrderBy(p => p.FromPage).ToList())
        {
            var d = d0;
            while (true)
            {
                var next = d.ToPage + 1;
                var here = parts.Where(p => p.FromPage == next && p.Instrument.Id != score.Id).ToList();
                var hereU = unmatched.Where(u => u.FromPage == next).ToList();
                if (here.Count == 0 && hereU.Count == 0) break;
                var marker = markers.Contains(next);
                // subito dopo la copertina: nome poco chiaro, o strumento che ha già la sua parte altrove (nome di un rigo)
                // senza frontespizio: solo se la partitura è in fondo al PDF (dopo non ci sono altri frontespizi), altrimenti
                // la pagina può essere l'inizio di una parte vera (es. partitura all'inizio e poi le parti)
                var absorb = (!marker && !markers.Any(m => m > next)) || (next == d.FromPage + 1 && here.All(p => p.Confidence < 0.85
                    || parts.Any(o => o.Instrument.Id == p.Instrument.Id && o.FromPage != p.FromPage && markers.Contains(o.FromPage))));
                if (!absorb) break;
                var to = here.Select(p => p.ToPage).Concat(hereU.Select(u => u.ToPage)).Max();
                foreach (var p in here) parts.Remove(p);
                foreach (var u in hereU) unmatched.Remove(u);
                parts.Remove(d);
                d = d with { ToPage = Math.Max(d.ToPage, to) };
                parts.Add(d);
            }
        }
    }

    /// <summary>
    /// Ultima pagina di una parte che non nomina quello strumento ma, anche se letto male, nomina lo strumento della parte che
    /// segue (es. intestazione "1st Trombone" rovinata dall'OCR, letta solo nel corpo): è la prima pagina della parte seguente.
    /// </summary>
    private static void MoveLeadingPages(List<DetectedPart> parts, List<PageScan> scans, InstrumentRef? score)
    {
        foreach (var start in parts.Select(p => p.FromPage).Distinct().OrderBy(x => x).ToList())
        {
            var pg = start - 1;
            if (pg < 1 || pg > scans.Count) continue;
            var next = parts.Where(p => p.FromPage == start).ToList();
            var prev = parts.Where(p => p.ToPage == pg && p.FromPage < pg).ToList();
            if (prev.Count == 0 || parts.Any(p => p.FromPage == pg || (p.FromPage < pg && p.ToPage > pg))) continue;
            var named = scans[pg - 1].Candidates.Where(c => c.Instrument is not null && c.Confidence >= 0.35).Select(c => c.Instrument!.Id).ToHashSet();
            if (named.Count == 0 || prev.Any(p => named.Contains(p.Instrument.Id))) continue;
            // la partitura nomina tutti i righi: la sua ultima pagina non è l'inizio della parte che segue
            if (score is not null && prev.Any(p => p.Instrument.Id == score.Id)) continue;
            if (!next.All(p => named.Contains(p.Instrument.Id)) || !named.All(id => next.Any(p => p.Instrument.Id == id))) continue;
            foreach (var p in prev) { parts.Remove(p); parts.Add(p with { ToPage = pg - 1 }); }
            foreach (var p in next) { parts.Remove(p); parts.Add(p with { FromPage = pg }); }
        }
    }

    private static void DropStrayStarts(List<DetectedPart> parts, List<UnmatchedPart> unmatched, HashSet<int> markers, Action<int> unassigned, InstrumentRef? score = null)
    {
        var anchored = parts.Where(p => markers.Contains(p.FromPage)).Select(p => p.Instrument.Id).ToHashSet();
        // la partitura con un titolo chiaro ("Full score") è già trovata: un "Dir" letto male in un'altra pagina non è un'altra partitura
        if (score is not null && parts.Any(p => p.Instrument.Id == score.Id && p.Confidence >= 0.85)) anchored.Add(score.Id);
        // prima della prima parte con frontespizio c'è la partitura: lì un nome di strumento è il nome di un rigo,
        // anche se letto bene (l'OCR può leggere "Flute" con sicurezza a sinistra di un rigo)
        var firstAnchored = parts.Where(p => markers.Contains(p.FromPage) && p.Instrument.Id != score?.Id).Select(p => p.FromPage).DefaultIfEmpty(int.MaxValue).Min();
        bool Weak(DetectedPart p) => p.Confidence < 0.85 || (p.FromPage < firstAnchored && p.Instrument.Id != score?.Id);
        var stray = parts.Where(p => !markers.Contains(p.FromPage) && Weak(p) && anchored.Contains(p.Instrument.Id))
                         .Select(p => (p.FromPage, p.ToPage)).Distinct().OrderBy(r => r.FromPage).ToList();
        foreach (var (from, to) in stray)
        {
            // tutte le parti che iniziano lì (es. Corno 1-4 dallo stesso titolo "Horn"): si tolgono solo se sono tutte "vaganti"
            var here = parts.Where(p => p.FromPage == from && p.ToPage == to).ToList();
            if (here.Any(p => markers.Contains(p.FromPage) || !Weak(p) || !anchored.Contains(p.Instrument.Id))) continue;
            foreach (var p in here) parts.Remove(p);
            var before = parts.Where(p => p.ToPage == from - 1).ToList();
            var beforeU = unmatched.Where(u => u.ToPage == from - 1).ToList();
            if (before.Count == 0 && beforeU.Count == 0) { for (var pg = from; pg <= to; pg++) unassigned(pg); continue; }
            foreach (var p in before) { parts.Remove(p); parts.Add(p with { ToPage = to }); }
            foreach (var u in beforeU) { unmatched.Remove(u); unmatched.Add(u with { ToPage = to }); }
        }
    }

    /// <summary>
    /// Vero se i titoli della pagina sono quelli della parte aperta con in più, all'inizio o alla fine, il numero di pagina
    /// all'interno della parte (le edizioni a stampa scrivono "2 Flute" sulle pagine pari e "Flute 3" sulle dispari).
    /// </summary>
    private static bool IsNumberedContinuation(int page, List<Candidate> active, List<(Candidate Cand, int From)> open)
    {
        if (open.Count == 0 || active.Count == 0) return false;
        var n = (page - open[0].From + 1).ToString(System.Globalization.CultureInfo.InvariantCulture);
        if (page - open[0].From < 1) return false;
        var openLabels = open.Select(o => TextTools.Normalize(o.Cand.Label)).ToHashSet();
        foreach (var c in active)
        {
            var t = TextTools.Normalize(c.Label);
            string? stripped = null;
            if (t.StartsWith(n + " ", StringComparison.Ordinal)) stripped = t[(n.Length + 1)..];
            else if (t.EndsWith(" " + n, StringComparison.Ordinal)) stripped = t[..^(n.Length + 1)];
            if (stripped is null || !openLabels.Contains(stripped))
                return false;
        }
        return true;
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

        var clusters = new List<(string Rep, Dictionary<int, double> Pages)>();
        foreach (var s in scans)
        {
            foreach (var line in s.Lines.Take(6).Select(l => (Text: TextTools.Normalize(l.Text), l.Size)).Where(t => t.Text.Length >= 10 && t.Text.Contains(' ')).DistinctBy(t => t.Text))
            {
                var hit = clusters.FindIndex(c => Similar(c.Rep, line.Text));
                if (hit < 0) clusters.Add((line.Text, new Dictionary<int, double> { [s.Page] = line.Size }));
                else clusters[hit].Pages[s.Page] = Math.Max(line.Size, clusters[hit].Pages.GetValueOrDefault(s.Page));
            }
        }
        var best = clusters.OrderByDescending(c => c.Pages.Count).FirstOrDefault();
        if (best.Pages is null) return result;
        // con il testo del PDF si conosce il corpo del carattere: il titolo del brano è grande sulla prima pagina di ogni parte
        // e piccolo nell'intestazione delle pagine seguenti, che quindi non sono inizi di parte
        // (solo se tutte le pagine hanno il corpo: con l'OCR non si conosce)
        var maxSize = best.Pages.Values.All(v => v > 0) ? best.Pages.Values.Max() : 0;
        var pages = maxSize > 0 ? best.Pages.Where(kv => kv.Value >= 0.8 * maxSize).Select(kv => kv.Key).ToHashSet() : best.Pages.Keys.ToHashSet();
        // deve ricorrere su parecchie pagine, ma non su tutte (altrimenti è un'intestazione fissa)
        if (pages.Count < Math.Max(4, pageCount * 0.12) || pages.Count > pageCount * 0.9) return result;
        return pages;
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
        /// <summary>Il verso è stato scelto con sicurezza (titolo trovato o testo molto più leggibile che al contrario).</summary>
        public bool Decisive { get; init; }
    }
}
