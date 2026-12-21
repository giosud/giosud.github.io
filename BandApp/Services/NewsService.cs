using System.Net.Http.Json;
using Microsoft.AspNetCore.Components;
using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Le novità di una versione dell'app (wwwroot/novita.json).</summary>
public record NewsVersion(string Versione, DateOnly Data, string Titolo, List<string> Punti);

/// <summary>Novità delle versioni e ultima vista su questo dispositivo.</summary>
public class NewsService
{
    private const string StorageKey = "diappason.novita.vista";
    private readonly IJSRuntime _js;
    private readonly NavigationManager _nav;
    private List<NewsVersion>? _all;

    public NewsService(IJSRuntime js, NavigationManager nav) => (_js, _nav) = (js, nav);

    /// <summary>Tutte le versioni, dalla più recente.</summary>
    public async Task<List<NewsVersion>> GetAllAsync()
    {
        if (_all is not null) return _all;
        using var http = new HttpClient { BaseAddress = new Uri(_nav.BaseUri) };
        return _all = await http.GetFromJsonAsync<List<NewsVersion>>("novita.json") ?? new();
    }

    /// <summary>La versione più recente se non è ancora stata vista; al primo utilizzo la segna come vista e non mostra nulla.</summary>
    public async Task<NewsVersion?> GetUnseenAsync()
    {
        if ((await GetAllAsync()).FirstOrDefault() is not { } last) return null;
        var seen = await _js.InvokeAsync<string?>("localStorage.getItem", StorageKey);
        if (seen == last.Versione) return null;
        if (!string.IsNullOrEmpty(seen)) return last;
        await MarkSeenAsync(last);
        return null;
    }

    public async Task MarkSeenAsync(NewsVersion v) => await _js.InvokeVoidAsync("localStorage.setItem", StorageKey, v.Versione);
}
