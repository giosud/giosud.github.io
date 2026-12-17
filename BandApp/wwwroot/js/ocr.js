// OCR delle pagine di un PDF nel browser: pdf.js disegna la pagina, Tesseract.js legge il testo.
// Le librerie si scaricano solo la prima volta che serve (e il browser le tiene in cache).
const PDFJS = "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.min.mjs";
const PDFJS_WORKER = "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.worker.min.mjs";
const TESSERACT = "https://cdn.jsdelivr.net/npm/tesseract.js@5.1.1/dist/tesseract.esm.min.js";

let pdfjs = null;
// più lettori in parallelo: una pagina girata si prova in tutte le rotazioni insieme
const POOL = Math.max(2, Math.min(4, navigator.hardwareConcurrency || 2));
let pool = null;
const waiting = [];
const docs = new Map();
let nextId = 1;

async function loadPdfjs() {
    if (!pdfjs) {
        pdfjs = await import(PDFJS);
        pdfjs.GlobalWorkerOptions.workerSrc = PDFJS_WORKER;
    }
    return pdfjs;
}

async function loadPool() {
    if (!pool) {
        pool = (async () => {
            const mod = await import(TESSERACT);
            const createWorker = mod.createWorker || (mod.default && mod.default.createWorker);
            const workers = await Promise.all(Array.from({ length: POOL }, async () => {
                const w = await createWorker("ita+eng");
                // testo sparso: titolo ed etichetta dello strumento sono scritte in punti diversi della fascia, tra i righi
                await w.setParameters({ tessedit_pageseg_mode: "11" });
                return w;
            }));
            return workers.map(w => ({ w, busy: false }));
        })();
    }
    return pool;
}

async function recognizeCanvas(canvas) {
    const slots = await loadPool();
    let slot = slots.find(s => !s.busy);
    if (!slot) slot = await new Promise(res => waiting.push(res));
    slot.busy = true;
    try {
        return (await slot.w.recognize(canvas)).data;
    } finally {
        slot.busy = false;
        const next = waiting.shift();
        if (next) { slot.busy = true; next(slot); }
    }
}

export async function open(bytes) {
    const lib = await loadPdfjs();
    const doc = await lib.getDocument({ data: new Uint8Array(bytes).slice() }).promise;
    const id = nextId++;
    docs.set(id, doc);
    return id;
}

export async function recognize(id, pageNumber, rotation, region) {
    const headerOnly = region === "Header";
    const label = region === "Label";
    const doc = docs.get(id);
    if (!doc) throw new Error("PDF non aperto");
    const page = await doc.getPage(pageNumber);
    const rot = ((page.rotate || 0) + rotation) % 360;
    const base = page.getViewport({ scale: 1, rotation: rot });
    // circa 800 px di larghezza bastano per leggere i titoli (grandi) e tengono l OCR veloce
    // le etichette degli strumenti sono piccole (circa 10 pt): per la fascia del titolo serve più risoluzione
    const scale = Math.min(3, Math.max(1, (label ? 2600 : headerOnly ? 1500 : 1000) / base.width));
    const viewport = page.getViewport({ scale, rotation: rot });
    const full = document.createElement("canvas");
    full.width = Math.ceil(viewport.width);
    full.height = Math.ceil(viewport.height);
    await page.render({ canvasContext: full.getContext("2d"), viewport }).promise;

    let canvas = full;
    if (label) {
        // fascia sotto il titolo, a sinistra: l'etichetta dello strumento (piccola) è qui
        const x = 0, y = Math.floor(full.height * 0.07), w = Math.ceil(full.width * 0.6), h = Math.ceil(full.height * 0.15);
        canvas = document.createElement("canvas");
        canvas.width = w; canvas.height = h;
        canvas.getContext("2d").drawImage(full, x, y, w, h, 0, 0, w, h);
    } else if (headerOnly) {
        const h = Math.ceil(full.height * 0.3);
        canvas = document.createElement("canvas");
        canvas.width = full.width;
        canvas.height = h;
        canvas.getContext("2d").drawImage(full, 0, 0, full.width, h, 0, 0, full.width, h);
    }
    page.cleanup();

    const data = await recognizeCanvas(canvas);
    return { text: data.text || "", confidence: data.confidence || 0 };
}

export async function close(id) {
    const doc = docs.get(id);
    docs.delete(id);
    if (doc) await doc.destroy();
}

export async function pageCount(id) {
    return docs.get(id).numPages;
}

// Testo di una pagina come pezzi con posizione, già raddrizzati secondo l'orientamento prevalente del testo
// (stesse regole della lettura con PdfPig): serve per i PDF che il lettore .NET non sa aprire (es. cifrati).
export async function textChunks(id, pageNumber) {
    const page = await docs.get(id).getPage(pageNumber);
    const content = await page.getTextContent();
    const items = content.items.filter(i => i.str && i.str.trim().length > 0 && i.transform);
    const withAngle = items.map(i => {
        const [a, b, , , e, f] = i.transform;
        const angle = (((Math.round(Math.atan2(b, a) / (Math.PI / 2)) * 90) % 360) + 360) % 360;
        return { i, a, b, e, f, angle };
    });
    const counts = {};
    for (const w of withAngle) counts[w.angle] = (counts[w.angle] || 0) + w.i.str.length;
    let best = 0, bestN = -1;
    for (const k of Object.keys(counts)) if (counts[k] > bestN) { bestN = counts[k]; best = +k; }
    const upright = (angle, x, y) => angle === 90 ? [y, -x] : angle === 270 ? [-y, x] : angle === 180 ? [-x, -y] : [x, y];
    const chunks = withAngle.filter(w => w.angle === best).map(w => {
        const [x, y] = upright(best, w.e, w.f);
        const size = Math.hypot(w.a, w.b);
        return { text: w.i.str, x, y, endX: x + (w.i.width || 0), size };
    });
    page.cleanup();
    return { rotation: best, chunks };
}

// Disegna una pagina e restituisce l'indirizzo (blob) dell'immagine: per l'anteprima e le miniature.
export async function renderPage(id, pageNumber, scale, rotation) {
    const doc = docs.get(id);
    if (!doc) throw new Error("PDF non aperto");
    const page = await doc.getPage(pageNumber);
    const rot = (((page.rotate || 0) + rotation) % 360 + 360) % 360;
    const viewport = page.getViewport({ scale, rotation: rot });
    const canvas = document.createElement("canvas");
    canvas.width = Math.ceil(viewport.width);
    canvas.height = Math.ceil(viewport.height);
    await page.render({ canvasContext: canvas.getContext("2d"), viewport }).promise;
    page.cleanup();
    const blob = await new Promise(r => canvas.toBlob(r, "image/jpeg", 0.85));
    return URL.createObjectURL(blob);
}

export function revoke(url) {
    URL.revokeObjectURL(url);
}

// Pagina disegnata e restituita come JPEG (per ricostruire un PDF da un file protetto).
export async function renderJpeg(id, pageNumber, scale, rotation = 0) {
    const doc = docs.get(id);
    if (!doc) throw new Error("PDF non aperto");
    const page = await doc.getPage(pageNumber);
    const viewport = page.getViewport({ scale, rotation: (((page.rotate || 0) + rotation) % 360 + 360) % 360 });
    const canvas = document.createElement("canvas");
    canvas.width = Math.ceil(viewport.width);
    canvas.height = Math.ceil(viewport.height);
    await page.render({ canvasContext: canvas.getContext("2d"), viewport }).promise;
    page.cleanup();
    const blob = await new Promise(r => canvas.toBlob(r, "image/jpeg", 0.9));
    return new Uint8Array(await blob.arrayBuffer());
}
