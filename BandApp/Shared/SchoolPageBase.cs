using BandApp.Models;
using BandApp.Services;
using Microsoft.AspNetCore.Components;

namespace BandApp.Shared;

/// <summary>
/// Base per le pagine della scuola di musica. A differenza di BandPageBase funziona anche per chi
/// non fa parte della banda: in quel caso le barre dell'app mostrano solo la scuola.
/// </summary>
public abstract class SchoolPageBase : ComponentBase
{
    [Inject] protected BandService Bands { get; set; } = default!;
    [Inject] protected SchoolService Schools { get; set; } = default!;
    [Inject] protected BandContext Ctx { get; set; } = default!;
    [Inject] protected NavigationManager Nav { get; set; } = default!;
    [Inject] protected BrowserTime Time { get; set; } = default!;

    [Parameter] public Guid BandId { get; set; }

    protected MySchool? School;
    protected SchoolData Data = new();
    protected DateTime Now;
    protected string? Error, Info;
    protected bool Loaded, Busy;

    protected DateOnly Today => DateOnly.FromDateTime(Now);
    protected string Root => $"bande/{BandId}/scuola";
    /// <summary>Con ?anno=nuovo, Corsi e Orario lavorano sull'anno in preparazione invece che su quello in corso.</summary>
    [SupplyParameterFromQuery(Name = "anno")] public string? YearQuery { get; set; }
    protected bool IsNext => YearQuery == "nuovo";
    protected string BackUrl => IsNext ? $"{Root}/nuovo-anno" : Root;

    protected async Task<SchoolData> LoadDataAsync() => IsNext ? await Schools.GetNextAsync(BandId) ?? new() : await Schools.GetDataAsync(BandId);

    /// <summary>Le classi che l'utente può gestire: tutte per chi organizza, le proprie per l'insegnante.</summary>
    protected IEnumerable<SchoolClass> MyClasses => Data.SortedClasses().Where(c => School!.CanOrganize || c.TeacherId == School.TeacherId);
    protected bool CanEditClass(Guid classId) => School!.CanOrganize || (School.IsTeacher && Data.Classes.Any(c => c.Id == classId && c.TeacherId == School.TeacherId));

    protected override async Task OnParametersSetAsync()
    {
        Error = Info = null;
        try
        {
            Now = await Time.NowAsync();
            await Ctx.LoadSchoolsAsync(refresh: true);
            School = Ctx.Schools.FirstOrDefault(s => s.BandId == BandId);
            if (School is { IsMember: false }) Ctx.SetExternalSchool(School);
            else if (School is not null && Ctx.Current?.Id != BandId)
                await Ctx.SetAsync(BandId, await Bands.GetMyBandsAsync(), await Bands.GetMyPermissionsAsync(BandId));
            if (School is not null)
            {
                // prima di tutto va accettata l'informativa: lo chiede la pagina iniziale della scuola
                if (School.NeedsPrivacy && this is not Pages.School.SchoolHome) { Nav.NavigateTo(Root, replace: true); return; }
                await LoadAsync();
            }
        }
        catch (Exception ex) { Error = BandService.ErrorText(ex); }
        Loaded = true;
    }

    protected abstract Task LoadAsync();

    /// <summary>Esegue un'azione mostrando l'esito; restituisce false se non è riuscita.</summary>
    protected async Task<bool> Run(Func<Task> action, string? okMessage = null)
    {
        Error = Info = null;
        Busy = true;
        try
        {
            await action();
            Info = okMessage;
            return true;
        }
        catch (Exception ex) { Error = BandService.ErrorText(ex); return false; }
        finally { Busy = false; }
    }
}
