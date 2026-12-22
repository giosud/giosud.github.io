using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Una parte salvata sul dispositivo per consultarla senza rete.</summary>
public class OfflinePart
{
    public string Key { get; set; } = "";
    public Guid BandId { get; set; }
    public Guid PieceId { get; set; }
    public string Title { get; set; } = "";
    public string Instrument { get; set; } = "";
    /// <summary>Identifica quale PDF e quali pagine sono state salvate: se cambia, la copia è da aggiornare.</summary>
    public string Version { get; set; } = "";
    public string SavedAt { get; set; } = "";
    public long Size { get; set; }
}

/// <summary>Salva sul dispositivo le parti scelte dall'utente (solo a mano). Vedi wwwroot/js/offline.js.</summary>
public class OfflineParts : IAsyncDisposable
{
    private readonly IJSRuntime _js;
    private IJSObjectReference? _module;

    public OfflineParts(IJSRuntime js) => _js = js;

    private async Task<IJSObjectReference> ModuleAsync() =>
        _module ??= await _js.InvokeAsync<IJSObjectReference>("import", "./js/offline.js");

    public static string KeyFor(Guid pieceId, string groupKey) => $"{pieceId}|{groupKey}";

    public async Task<List<OfflinePart>> ListAsync() =>
        await (await ModuleAsync()).InvokeAsync<List<OfflinePart>>("list");

    public async Task SaveAsync(OfflinePart meta, byte[] bytes)
    {
        meta.SavedAt = DateTime.UtcNow.ToString("o");
        await (await ModuleAsync()).InvokeVoidAsync("save", meta, bytes);
    }

    public async Task RemoveAsync(string key) => await (await ModuleAsync()).InvokeVoidAsync("remove", key);

    /// <summary>Toglie tutte le parti: si usa quando si esce dall'account.</summary>
    public async Task ClearAsync() { try { await (await ModuleAsync()).InvokeVoidAsync("clear"); } catch { /* memoria non disponibile */ } }

    public async Task<bool> OpenAsync(string key) => await (await ModuleAsync()).InvokeAsync<bool>("open", key);

    public async ValueTask DisposeAsync() { if (_module is not null) { try { await _module.DisposeAsync(); } catch { } } }
}
