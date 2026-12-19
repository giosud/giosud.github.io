// Condivide un collegamento con il pannello del telefono; dove non c'è, lo copia. Restituisce true se è stato copiato.
export async function share(title, text, url) {
    if (navigator.share) {
        try { await navigator.share({ title, text, url }); } catch { /* annullato */ }
        return false;
    }
    await navigator.clipboard.writeText(url);
    return true;
}
