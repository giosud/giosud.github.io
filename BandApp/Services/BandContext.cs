using BandApp.Models;
using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>
/// Banda in uso e permessi di chi ha fatto l'accesso, condivisi tra le pagine, la barra superiore e quella in basso.
/// L'ultima banda aperta viene ricordata su questo dispositivo.
/// </summary>
public class BandContext
{
    private const string StorageKey = "bandapp.band";
    private readonly BandService _bands;
    private readonly SchoolService _school;
    private readonly IJSRuntime _js;

    public BandContext(BandService bands, SchoolService school, IJSRuntime js) => (_bands, _school, _js) = (bands, school, js);

    public List<MyBand> Bands { get; private set; } = new();
    public MyBand? Current { get; private set; }
    public Dictionary<string, int> Perms { get; private set; } = new();
    public Profile? Me { get; private set; }
    public int Unread { get; private set; }

    /// <summary>Scuole di musica dell'utente, comprese quelle di bande di cui non fa parte.</summary>
    public List<MySchool> Schools { get; private set; } = new();
    /// <summary>Scuola aperta da chi non fa parte della banda: al posto delle schede della banda si vede solo la scuola.</summary>
    public MySchool? ExternalSchool { get; private set; }
    private Guid? _schoolsOf;

    /// <summary>La banda in uso ha una scuola che l'utente può aprire.</summary>
    public bool HasSchool => Current is { } b && (CanRead(Features.School) || Schools.Any(s => s.BandId == b.Id));

    /// <summary>Legge le scuole una volta per utente; con refresh le rilegge.</summary>
    public async Task LoadSchoolsAsync(bool refresh = false)
    {
        var uid = _bands.CurrentUserId;
        if (!refresh && _schoolsOf == uid) return;
        try { Schools = await _school.GetMySchoolsAsync(); _schoolsOf = uid; }
        catch when (!refresh) { Schools = new(); _schoolsOf = uid; }   // script della scuola non ancora eseguito: il resto dell'app funziona
    }

    /// <summary>Chiamato dalle pagine della scuola quando l'utente non fa parte della banda.</summary>
    public void SetExternalSchool(MySchool school)
    {
        ExternalSchool = school;
        Current = null;
        Perms = new();
        Changed?.Invoke();
    }

    public event Action? Changed;
    /// <summary>Chiede di aprire il menu del + (dalla barra in basso o dal menu laterale).</summary>
    public event Action? AddRequested;
    public void RequestAdd() => AddRequested?.Invoke();

    public bool IsReinforcement => Current?.Role == Roles.Reinforcement;
    public bool CanRead(string feature) => Perms.TryGetValue(feature, out var l) && l >= 1;
    public bool CanManage(string feature) => Perms.TryGetValue(feature, out var l) && l >= 2;

    /// <summary>Almeno una voce del pulsante + è disponibile.</summary>
    public bool CanAddSomething => new[] { Features.Board, Features.Events, Features.Attendance, Features.Repertoire, Features.Members, Features.Inventory }.Any(CanManage) || (CanManage(Features.Polls) && !IsReinforcement);

    /// <summary>Carica le bande e sceglie quella in uso: l'ultima aperta o, se non c'è più, la prima dell'elenco.</summary>
    public async Task LoadAsync()
    {
        Bands = BandService.SortForMenu(await _bands.GetMyBandsAsync());
        string? saved = null;
        try { saved = await _js.InvokeAsync<string?>("localStorage.getItem", StorageKey); } catch { }
        var band = (Guid.TryParse(saved, out var id) ? Bands.FirstOrDefault(b => b.Id == id) : null) ?? Bands.FirstOrDefault();
        Perms = band is null ? new() : await _bands.GetMyPermissionsAsync(band.Id);
        await LoadSchoolsAsync();
        Current = band;
        ExternalSchool = band is null ? ExternalSchool ?? Schools.FirstOrDefault(s => !s.IsMember) : null;
        Changed?.Invoke();
    }

    /// <summary>Chiamato dalle pagine di una banda, che hanno già letto bande e permessi.</summary>
    public async Task SetAsync(Guid bandId, List<MyBand> bands, Dictionary<string, int> perms)
    {
        Bands = BandService.SortForMenu(bands);
        Current = Bands.FirstOrDefault(b => b.Id == bandId);
        Perms = perms;
        ExternalSchool = null;
        await LoadSchoolsAsync();
        if (Current is not null) await RememberAsync(bandId);
        Changed?.Invoke();
    }

    public async Task RememberAsync(Guid bandId)
    {
        try { await _js.InvokeVoidAsync("localStorage.setItem", StorageKey, bandId.ToString()); } catch { }
    }

    /// <summary>Aggiorna il numero di notifiche non lette e, la prima volta, il profilo per l'avatar.</summary>
    public async Task RefreshMeAsync()
    {
        if (_bands.CurrentUserId is not { } uid) { Clear(); return; }
        try
        {
            if (Me is null || Me.Id != uid) Me = await _bands.GetMyProfileAsync();
            Unread = await _bands.CountUnreadNotificationsAsync();
        }
        catch { /* la campanella resta com'è: gli errori compaiono nelle pagine */ }
        Changed?.Invoke();
    }

    public void SetUnread(int n) { Unread = n; Changed?.Invoke(); }

    public void SetMe(Profile? p) { Me = p; Changed?.Invoke(); }

    public void Clear()
    {
        Bands = new(); Current = null; Perms = new(); Me = null; Unread = 0;
        Schools = new(); ExternalSchool = null; _schoolsOf = null;
    }
}
