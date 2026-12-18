using System.Globalization;
using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Conversione tra gli orari del database (UTC) e quelli locali del browser.</summary>
public class BrowserTime
{
    private readonly IJSRuntime _js;
    private IJSObjectReference? _module;

    public BrowserTime(IJSRuntime js) => _js = js;

    private async Task<IJSObjectReference> Module() => _module ??= await _js.InvokeAsync<IJSObjectReference>("import", "./js/tempo.js");

    private static DateTime Parse(string s) => DateTime.ParseExact(s, "yyyy-MM-ddTHH:mm:ss", CultureInfo.InvariantCulture);

    public async Task<List<DateTime>> ToLocalAsync(IEnumerable<DateTimeOffset> values)
    {
        var list = values.Select(v => v.UtcDateTime.ToString("o", CultureInfo.InvariantCulture)).ToList();
        if (list.Count == 0) return new();
        var r = await (await Module()).InvokeAsync<string[]>("toLocal", new object[] { list });
        return r.Select(Parse).ToList();
    }

    public async Task<DateTime> ToLocalAsync(DateTimeOffset value) => (await ToLocalAsync(new[] { value }))[0];

    public async Task<DateTimeOffset> FromLocalAsync(DateTime local)
    {
        var iso = await (await Module()).InvokeAsync<string>("fromLocal", local.ToString("yyyy-MM-ddTHH:mm", CultureInfo.InvariantCulture));
        return DateTimeOffset.Parse(iso, CultureInfo.InvariantCulture);
    }

    public async Task<string> TimeZoneAsync() => await (await Module()).InvokeAsync<string>("timeZone");

    public async Task<DateTime> NowAsync() => Parse(await (await Module()).InvokeAsync<string>("now"));
}
