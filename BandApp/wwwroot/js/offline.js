// Parti salvate sul dispositivo per consultarle senza rete. Tutto in IndexedDB, niente server.
const DB = "diapason-offline", STORE = "parti";
let dbp = null;

function db() {
    return dbp ??= new Promise((ok, ko) => {
        const r = indexedDB.open(DB, 1);
        r.onupgradeneeded = () => r.result.createObjectStore(STORE, { keyPath: "key" });
        r.onsuccess = () => ok(r.result);
        r.onerror = () => { dbp = null; ko(r.error); };
    });
}
function run(mode, fn) {
    return db().then(d => new Promise((ok, ko) => {
        const t = d.transaction(STORE, mode), s = t.objectStore(STORE), q = fn(s);
        t.oncomplete = () => ok(q?.result);
        t.onerror = () => ko(t.error);
        t.onabort = () => ko(t.error);
    }));
}

/** Salva (o aggiorna) una parte: meta = dati descrittivi, bytes = il PDF della parte. */
export function save(meta, bytes) {
    const blob = new Blob([new Uint8Array(bytes)], { type: "application/pdf" });
    return run("readwrite", s => s.put({ ...meta, blob }));
}
export const remove = key => run("readwrite", s => s.delete(key));
export const clear = () => run("readwrite", s => s.clear());

/** Elenco senza i file (solo i dati descrittivi). */
export async function list() {
    const all = await run("readonly", s => s.getAll());
    return (all || []).map(({ blob, ...m }) => ({ ...m, size: blob?.size ?? 0 }));
}

/** Apre la parte salvata in una nuova scheda del browser (o la scarica se il browser non la mostra). */
export async function open(key) {
    const r = await run("readonly", s => s.get(key));
    if (!r?.blob) return false;
    const url = URL.createObjectURL(r.blob);
    const w = window.open(url, "_blank");
    if (!w) { location.href = url; }
    setTimeout(() => URL.revokeObjectURL(url), 5 * 60 * 1000);
    return true;
}

export const online = () => navigator.onLine;
