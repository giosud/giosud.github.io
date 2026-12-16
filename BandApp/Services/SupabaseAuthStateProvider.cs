using System.Security.Claims;
using Microsoft.AspNetCore.Components.Authorization;

namespace BandApp.Services;

/// <summary>Collega lo stato di accesso di Supabase ad &lt;AuthorizeView&gt; di Blazor.</summary>
public class SupabaseAuthStateProvider : AuthenticationStateProvider
{
    private readonly Supabase.Client _client;

    public SupabaseAuthStateProvider(Supabase.Client client)
    {
        _client = client;
        _client.Auth.AddStateChangedListener((_, _) =>
            NotifyAuthenticationStateChanged(GetAuthenticationStateAsync()));
    }

    public override Task<AuthenticationState> GetAuthenticationStateAsync()
    {
        var user = _client.Auth.CurrentUser;
        if (user is null || _client.Auth.CurrentSession is null)
            return Task.FromResult(new AuthenticationState(new ClaimsPrincipal(new ClaimsIdentity())));

        var name = user.UserMetadata is { } md && md.TryGetValue("full_name", out var n) && n is not null
            ? n.ToString() ?? user.Email
            : user.Email;

        var identity = new ClaimsIdentity(new[]
        {
            new Claim(ClaimTypes.NameIdentifier, user.Id ?? ""),
            new Claim(ClaimTypes.Email, user.Email ?? ""),
            new Claim(ClaimTypes.Name, name ?? ""),
        }, "supabase");

        return Task.FromResult(new AuthenticationState(new ClaimsPrincipal(identity)));
    }
}
