using BandApp.Models;
using BandApp.Services;
using Microsoft.AspNetCore.Components;

namespace BandApp.Shared;

/// <summary>Base per le pagine di una banda: carica la banda e i permessi dell'utente corrente.</summary>
public abstract class BandPageBase : ComponentBase
{
    [Inject] protected BandService Bands { get; set; } = default!;
    [Inject] protected BandContext Ctx { get; set; } = default!;
    [Inject] protected NavigationManager Nav { get; set; } = default!;

    [Parameter] public Guid BandId { get; set; }

    protected Band? Band;
    protected Dictionary<string, int> Perms = new();
    protected string? Error, Info;
    protected bool Loaded;

    protected bool IsAdmin => MyRole == Roles.Admin;
    protected string? MyRole;
    protected Guid MyMemberId;

    protected bool CanRead(string feature) => Perms.TryGetValue(feature, out var l) && l >= 1;
    protected bool CanManage(string feature) => Perms.TryGetValue(feature, out var l) && l >= 2;

    protected override async Task OnParametersSetAsync()
    {
        Error = Info = null;
        try
        {
            Band = await Bands.GetBandAsync(BandId);
            if (Band is not null)
            {
                Perms = await Bands.GetMyPermissionsAsync(BandId);
                var mine = await Bands.GetMyBandsAsync();
                var me = mine.FirstOrDefault(b => b.Id == BandId);
                MyRole = me?.Role;
                MyMemberId = me?.MemberId ?? Guid.Empty;
                await Ctx.SetAsync(BandId, mine, Perms);
                await LoadAsync();
            }
        }
        catch (Exception ex)
        {
            Error = BandService.ErrorText(ex);
        }
        Loaded = true;
    }

    /// <summary>Caricamento specifico della pagina, dopo banda e permessi.</summary>
    protected virtual Task LoadAsync() => Task.CompletedTask;

    protected async Task Run(Func<Task> action, string? okMessage = null)
    {
        Error = Info = null;
        try
        {
            await action();
            Info = okMessage;
        }
        catch (Exception ex)
        {
            Error = BandService.ErrorText(ex);
        }
    }
}
