using Microsoft.JSInterop;

namespace BandApp.Services;

/// <summary>Ricorda il codice invito mentre l'utente si registra o conferma l'email.</summary>
public class PendingInvite
{
    private const string Key = "bandapp.invite";
    private readonly IJSInProcessRuntime _js;

    public PendingInvite(IJSRuntime js) => _js = (IJSInProcessRuntime)js;

    public string? Code
    {
        get => _js.Invoke<string?>("localStorage.getItem", Key);
        set
        {
            if (string.IsNullOrEmpty(value)) _js.Invoke<object?>("localStorage.removeItem", Key);
            else _js.Invoke<object?>("localStorage.setItem", Key, value);
        }
    }
}
