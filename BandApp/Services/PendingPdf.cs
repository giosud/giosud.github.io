namespace BandApp.Services;

/// <summary>Tiene in memoria i byte di un PDF appena caricato, per passarli all'editor delle sezioni senza riscaricarli.</summary>
public class PendingPdf
{
    private readonly Dictionary<Guid, byte[]> _files = new();

    public void Set(Guid fileId, byte[] bytes) { _files.Clear(); _files[fileId] = bytes; }

    public byte[]? Take(Guid fileId)
    {
        if (!_files.Remove(fileId, out var b)) return null;
        return b;
    }
}
