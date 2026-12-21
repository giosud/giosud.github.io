using BandApp.Pages;

namespace BandApp.Services;

/// <summary>
/// Pagine "elenco" che, sul computer, restano visibili a sinistra mentre a destra si apre il dettaglio
/// di una voce (un membro, un brano, un evento, un avviso, un oggetto, una divisa, un sondaggio).
/// </summary>
public static class MasterDetail
{
    /// <param name="ListType">La pagina dell'elenco.</param>
    /// <param name="Params">I parametri da darle (la banda e, per le pagine con dettaglio interno, "solo elenco").</param>
    /// <param name="SelectedId">La voce aperta, per evidenziarla nell'elenco (può mancare, ad esempio in "nuovo").</param>
    public record Match(Type ListType, Dictionary<string, object?> Params, Guid? SelectedId);

    /// <summary>Se l'indirizzo è il dettaglio di una voce di un elenco, dice quale elenco mostrare accanto.</summary>
    public static Match? Resolve(string relativeUri)
    {
        var q = relativeUri.IndexOf('?');
        var path = (q < 0 ? relativeUri : relativeUri[..q]).Trim('/');
        var query = q < 0 ? "" : relativeUri[(q + 1)..];
        var seg = path.Split('/');
        if (seg.Length < 3 || seg[0] != "bande" || !Guid.TryParse(seg[1], out var band)) return null;

        var p = new Dictionary<string, object?> { ["BandId"] = band };
        Match Page(Type t, Guid? id, bool listOnly = false)
        {
            if (listOnly) p["ListOnly"] = true;
            return new Match(t, p, id);
        }

        // il dettaglio è una pagina a parte: .../<sezione>/<id>
        if (seg.Length == 4 && Guid.TryParse(seg[3], out var id))
        {
            return seg[2] switch
            {
                "membri" => Page(typeof(Members), id),
                "repertorio" => Page(typeof(Repertoire), id),
                "eventi" => Page(typeof(BandAgenda), id),
                "bacheca" => Page(typeof(Board), id),
                _ => null,
            };
        }
        if (seg.Length != 3) return null;

        // il dettaglio sta nella stessa pagina, scelto da un parametro dell'indirizzo
        Guid? Param(params string[] names)
        {
            foreach (var part in query.Split('&', StringSplitOptions.RemoveEmptyEntries))
            {
                var kv = part.Split('=', 2);
                if (names.Contains(kv[0])) return kv.Length > 1 && Guid.TryParse(kv[1], out var g) ? g : Guid.Empty;
            }
            return null;
        }
        Match? InPage(Type t, string view, params string[] others)
        {
            var sel = Param(view);
            if (sel is null && Param(others) is null) return null;
            return Page(t, sel is { } s && s != Guid.Empty ? s : null, true);
        }
        return seg[2] switch
        {
            "inventario" => InPage(typeof(Inventory), "oggetto", "modifica", "nuovo"),
            "divise" => InPage(typeof(Uniforms), "divisa", "modifica", "nuova"),
            "sondaggi" => InPage(typeof(Polls), "sondaggio", "nuovo"),
            _ => null,
        };
    }
}
