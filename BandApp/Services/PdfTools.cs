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

    /// <summary>Un archivio .zip in preparazione; chiudendolo si libera la memoria, scaricato o no.</summary>
    public sealed class Zip : IAsyncDisposable
    {
        internal IJSObjectReference Module = default!;
        internal int Id;
        public async Task AddAsync(string name, byte[] bytes) => await Module.InvokeVoidAsync("zipAdd", Id, name, bytes);
        /// <summary>Scarica l'archivio; restituisce la dimensione in byte.</summary>
        public async Task<long> DownloadAsync(string name) => await Module.InvokeAsync<long>("zipDownload", Id, name);
        public async ValueTask DisposeAsync() { try { await Module.InvokeVoidAsync("zipClose", Id); } catch { /* pagina chiusa */ } }
    }

    public async Task<Zip> ZipStartAsync()
    {
        var m = await ModuleAsync();
        return new Zip { Module = m, Id = await m.InvokeAsync<int>("zipStart") };
    }

    // nel browser GetInvalidFileNameChars segue le regole di Unix: quelli vietati da Windows vanno aggiunti a mano
    private static readonly HashSet<char> BadChars = Path.GetInvalidFileNameChars().Concat("/\\:*?\"<>|").ToHashSet();

    /// <summary>Toglie i caratteri non ammessi nei nomi di file e di cartella (anche il punto finale, che Windows non accetta).</summary>
    public static string SafeName(string s)
    {
        var t = new string(s.Select(c => BadChars.Contains(c) || char.IsControl(c) ? ' ' : c).ToArray());
        return string.Join(" ", t.Split(' ', StringSplitOptions.RemoveEmptyEntries)).TrimEnd('.', ' ');
    }

    public async ValueTask DisposeAsync()
    {
        if (_module is not null) try { await _module.DisposeAsync(); } catch { }
    }
}
