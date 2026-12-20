using BandApp.PartDetection;
using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>OCR nel browser (pdf.js + Tesseract.js, vedi wwwroot/js/ocr.js) per le scansioni senza testo.</summary>
public sealed class BrowserOcrEngine : IOcrEngine, IAsyncDisposable
{
    private readonly IJSRuntime _js;
    private readonly byte[] _pdf;
    private IJSObjectReference? _module;
    private int _docId;

    public BrowserOcrEngine(IJSRuntime js, byte[] pdf) { _js = js; _pdf = pdf; }

    public async Task<OcrPageResult> RecognizeAsync(int page, int rotationDegrees, OcrRegion region, CancellationToken ct)
    {
        await EnsureOpenAsync(ct);
        var r = await _module!.InvokeAsync<Result>("recognize", ct, _docId, page, rotationDegrees, region.ToString());
        return new OcrPageResult(r.Text ?? "", r.Confidence);
    }

    public async Task<StaffOrientation> DetectStaffOrientationAsync(int page, CancellationToken ct)
    {
        await EnsureOpenAsync(ct);
        var r = await _module!.InvokeAsync<string>("staffOrientation", ct, _docId, page);
        return Enum.TryParse<StaffOrientation>(r, out var o) ? o : StaffOrientation.Unknown;
    }

    public async Task ReleaseMemoryAsync()
    {
        if (_module is null) return;
        await _module.InvokeVoidAsync("trim", _docId);
    }

    /// <summary>Chiude i lettori OCR (Tesseract) a riconoscimento finito: sul telefono libera molta memoria. Il PDF resta aperto per le miniature.</summary>
    public async Task ReleaseOcrAsync()
    {
        if (_module is null) return;
        try { await _module.InvokeVoidAsync("releaseOcr"); await _module.InvokeVoidAsync("trim", _docId); } catch { /* pagina chiusa */ }
    }

    private sealed class Result
    {
        public string? Text { get; set; }
        public double Confidence { get; set; }
    }

    /// <summary>Apre il PDF con pdf.js e restituisce il numero di pagine.</summary>
    public async Task<int> OpenAsync(CancellationToken ct = default)
    {
        await EnsureOpenAsync(ct);
        return await _module!.InvokeAsync<int>("pageCount", ct, _docId);
    }

    /// <summary>Disegna una pagina (ruotata di <paramref name="rotation"/> gradi) e restituisce l'indirizzo dell'immagine.</summary>
    public async Task<string> RenderPageAsync(int page, double scale, int rotation)
    {
        await EnsureOpenAsync(default);
        return await _module!.InvokeAsync<string>("renderPage", _docId, page, scale, rotation);
    }

    public async Task RevokeAsync(string url)
    {
        if (_module is null) return;
        try { await _module.InvokeVoidAsync("revoke", url); } catch { /* pagina chiusa */ }
    }

    /// <summary>Lettura del testo con pdf.js, per i PDF che il lettore .NET non apre (es. cifrati).</summary>
    public async Task<IPageTextProvider> OpenTextProviderAsync(CancellationToken ct)
    {
        await EnsureOpenAsync(ct);
        var count = await _module!.InvokeAsync<int>("pageCount", ct, _docId);
        return new JsTextProvider(_module!, _docId, count);
    }

    private async Task EnsureOpenAsync(CancellationToken ct)
    {
        if (_module is not null) return;
        _module = await _js.InvokeAsync<IJSObjectReference>("import", ct, "./js/ocr.js");
        _docId = await _module.InvokeAsync<int>("open", ct, _pdf);
    }

    private sealed class JsTextProvider : IPageTextProvider
    {
        private readonly IJSObjectReference _m; private readonly int _id;
        public JsTextProvider(IJSObjectReference m, int id, int count) { _m = m; _id = id; PageCount = count; }
        public int PageCount { get; }
        public PageContent Read(int page) => throw new NotSupportedException();
        public async Task<PageContent> ReadAsync(int page)
        {
            try
            {
                var r = await _m.InvokeAsync<Page>("textChunks", _id, page);
                var glyphs = r.Chunks.Select(c => new PdfTextProvider.Glyph(c.Text, c.X, c.Y, c.EndX, c.Size)).ToList();
                return new PageContent(PdfTextProvider.BuildLines(glyphs), r.Rotation);
            }
            catch { return new PageContent(Array.Empty<PageLine>()); }
        }
        public void Dispose() { }
        private sealed class Chunk { public string Text { get; set; } = ""; public double X { get; set; } public double Y { get; set; } public double EndX { get; set; } public double Size { get; set; } }
        private sealed class Page { public int Rotation { get; set; } public List<Chunk> Chunks { get; set; } = new(); }
    }

    public async ValueTask DisposeAsync()
    {
        if (_module is null) return;
        try { await _module.InvokeVoidAsync("releaseOcr"); await _module.InvokeVoidAsync("close", _docId); await _module.DisposeAsync(); } catch { /* pagina chiusa */ }
    }
}
