using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Stato delle notifiche push su questo dispositivo.</summary>
public record PushState(bool Configured, bool Supported, bool NeedsInstall, string Permission, bool Subscribed, bool OptedOut, bool Postponed)
{
    public bool Denied => Permission == "denied";
}

/// <summary>Attivazione e disattivazione delle notifiche push del dispositivo corrente.</summary>
public class PushService
{
    private readonly IJSRuntime _js;
    private readonly BandService _bands;
    private readonly string? _key;

    public PushService(IJSRuntime js, BandService bands, IConfiguration config)
    {
        _js = js; _bands = bands; _key = config["Push:VapidPublicKey"];
    }

    private sealed record Sub(
        [property: System.Text.Json.Serialization.JsonPropertyName("endpoint")] string Endpoint,
        [property: System.Text.Json.Serialization.JsonPropertyName("p256dh")] string P256dh,
        [property: System.Text.Json.Serialization.JsonPropertyName("auth")] string Auth);

    private async Task<IJSObjectReference> Module() => await _js.InvokeAsync<IJSObjectReference>("import", "./js/push.js");

    public async Task<PushState> GetStateAsync()
    {
        if (string.IsNullOrWhiteSpace(_key)) return new PushState(false, false, false, "default", false, false, false);
        try
        {
            await using var m = await Module();
            if (!await m.InvokeAsync<bool>("supported"))
            {
                var ua = await _js.InvokeAsync<string>("eval", "navigator.userAgent");
                return new PushState(true, false, ua.Contains("iPhone") || ua.Contains("iPad"), "default", false, false, false);
            }
            var sub = await m.InvokeAsync<Sub?>("current");
            return new PushState(true, true, false, await m.InvokeAsync<string>("permission"), sub is not null,
                await m.InvokeAsync<string?>("getFlag", "off") == "1", await m.InvokeAsync<string?>("getFlag", "later") == "1");
        }
        catch { return new PushState(true, false, false, "default", false, false, false); }
    }

    /// <summary>Chiede il permesso (serve un gesto dell'utente) e iscrive il dispositivo. True se attivate.</summary>
    public async Task<bool> EnableAsync()
    {
        await using var m = await Module();
        var sub = await m.InvokeAsync<Sub?>("subscribe", _key);
        if (sub is null) return false;
        await _bands.SavePushSubscriptionAsync(sub.Endpoint, sub.P256dh, sub.Auth);
        await m.InvokeVoidAsync("setFlag", "off", null);
        await m.InvokeVoidAsync("setFlag", "later", null);
        return true;
    }

    /// <summary>Disattivazione manuale: da ora non si riattivano da sole.</summary>
    public async Task DisableAsync()
    {
        await using var m = await Module();
        var endpoint = await m.InvokeAsync<string?>("unsubscribe");
        if (endpoint is not null) await _bands.DeletePushSubscriptionAsync(endpoint);
        await m.InvokeVoidAsync("setFlag", "off", "1");
    }

    /// <summary>«Non ora»: non richiedere il permesso su questo dispositivo finché non lo attiva da sé.</summary>
    public async Task PostponeAsync()
    {
        await using var m = await Module();
        await m.InvokeVoidAsync("setFlag", "later", "1");
    }

    /// <summary>
    /// All'avvio dopo l'accesso: se il permesso è già stato dato e non è stato disattivato a mano, iscrive il dispositivo
    /// per l'utente attuale (anche dopo un cambio di utente sullo stesso telefono). Non mostra richieste.
    /// </summary>
    public async Task AutoSyncAsync(PushState s)
    {
        if (!s.Supported || s.OptedOut || s.Permission != "granted") return;
        try
        {
            await using var m = await Module();
            var sub = await m.InvokeAsync<Sub?>("current") ?? await m.InvokeAsync<Sub?>("subscribe", _key);
            if (sub is not null) await _bands.SavePushSubscriptionAsync(sub.Endpoint, sub.P256dh, sub.Auth);
        }
        catch { /* non è essenziale */ }
    }
}
