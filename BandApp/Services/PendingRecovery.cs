namespace BandApp.Services;

/// <summary>Si è arrivati dal link di recupero password: la prima pagina deve portare alla scelta della nuova password.</summary>
public class PendingRecovery
{
    public bool Active { get; set; }
}
