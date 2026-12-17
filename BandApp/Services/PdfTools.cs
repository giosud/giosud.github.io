using BandApp.Models;
using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Estrae le pagine di una parte da un PDF e le scarica (PDF singolo o archivio .zip). Vedi wwwroot/js/pdftools.js.</summary>
public class PdfTools : IAsyncDisposable
{
    private readonly IJSRuntime _js;
    private IJSObjectReference? _module;

    public PdfTools(IJSRuntime js) => _js = js;

    private async Task<IJSObjectReference> ModuleAsync() =>
        _module ??= await _js.InvokeAsync<IJSObjectReference>("import", "./js/pdftools.js");

    public sealed class Source : IAsyncDisposable
    {
        internal IJSObjectReference Module = default!;
        internal int Id;
        /// <summary>Le pagine indicate, ciascuna con la rotazione salvata per il file.</summary>
        public async Task<byte[]> ExtractAsync(IEnumerable<int> pages, PieceFile file)
        {
            var list = pages.ToArray();
            return await Module.InvokeAsync<byte[]>("extract", Id, list, list.Select(file.RotationOf).ToArray());
        }
        public async ValueTask DisposeAsync() { try { await Module.InvokeVoidAsync("closeSource", Id); } catch { /* pagina chiusa */ } }
    }

    public async Task<Source> OpenAsync(byte[] pdf)
    {
        var m = await ModuleAsync();
        return new Source { Module = m, Id = await m.InvokeAsync<int>("openSource", pdf) };
    }

    public async Task DownloadPdfAsync(string name, byte[] bytes) => await (await ModuleAsync()).InvokeVoidAsync("downloadBytes", name, bytes);

    public async Task ZipStartAsync() => await (await ModuleAsync()).InvokeVoidAsync("zipStart");
    public async Task ZipAddAsync(string name, byte[] bytes) => await (await ModuleAsync()).InvokeVoidAsync("zipAdd", name, bytes);
    public async Task ZipDownloadAsync(string name) => await (await ModuleAsync()).InvokeVoidAsync("zipDownload", name);

    /// <summary>Toglie i caratteri non ammessi nei nomi di file.</summary>
    public static string SafeName(string s)
    {
        var bad = Path.GetInvalidFileNameChars().Concat(new[] { '/', '\\', ':' }).ToHashSet();
        var t = new string(s.Select(c => bad.Contains(c) ? ' ' : c).ToArray());
        return string.Join(" ", t.Split(' ', StringSplitOptions.RemoveEmptyEntries)).Trim();
    }

    public async ValueTask DisposeAsync()
    {
        if (_module is not null) try { await _module.DisposeAsync(); } catch { }
    }
}
