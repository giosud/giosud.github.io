using System.Text.Json;
using Microsoft.JSInterop;
using Supabase.Gotrue;
using Supabase.Gotrue.Interfaces;

namespace BandApp.Services;

/// <summary>Salva la sessione di Supabase nel localStorage del browser, così l'accesso resta attivo.</summary>
public class LocalStorageSessionHandler : IGotrueSessionPersistence<Session>
{
    private const string Key = "bandapp.session";
    private readonly IJSInProcessRuntime _js;

    public LocalStorageSessionHandler(IJSRuntime js) => _js = (IJSInProcessRuntime)js;

    public void SaveSession(Session session) =>
        _js.InvokeVoid("localStorage.setItem", Key, JsonSerializer.Serialize(session));

    public void DestroySession() => _js.InvokeVoid("localStorage.removeItem", Key);

    public Session? LoadSession()
    {
        var json = _js.Invoke<string?>("localStorage.getItem", Key);
        if (string.IsNullOrEmpty(json)) return null;
        try { return JsonSerializer.Deserialize<Session>(json); }
        catch { return null; }
    }

    public Task SaveSessionAsync(Session session, CancellationToken cancellationToken = default)
    {
        SaveSession(session);
        return Task.CompletedTask;
    }

    public Task DestroySessionAsync(CancellationToken cancellationToken = default)
    {
        DestroySession();
        return Task.CompletedTask;
    }

    public Task<Session?> LoadSessionAsync(CancellationToken cancellationToken = default) =>
        Task.FromResult(LoadSession());
}
