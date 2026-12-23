// OCR delle pagine di un PDF nel browser: pdf.js disegna la pagina, Tesseract.js legge il testo.
// Le librerie si scaricano solo la prima volta che serve (e il browser le tiene in cache).
//
// Memoria (smartphone): si disegna solo la fascia della pagina che serve (non la pagina intera), un lettore OCR alla volta
// disegna la sua pagina (le altre aspettano senza immagini in memoria), le immagini si liberano subito dopo l'uso e,
// finito il riconoscimento, i lettori OCR si chiudono.
// lettore PDF e OCR ospitati sul sito dell'app (cartella ocr-lib), scaricati solo quando servono; se mancano si usa il CDN
const LIB = new URL("../ocr-lib/", import.meta.url).href;
const CDN = {
    pdfjs: "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.min.mjs",
    pdfjsWorker: "https://cdn.jsdelivr.net/npm/pdfjs-dist@4.10.38/build/pdf.worker.min.mjs",
    tesseract: "https://cdn.jsdelivr.net/npm/tesseract.js@5.1.1/dist/tesseract.esm.min.js",
};
const LOCAL = {
    pdfjs: LIB + "pdfjs/pdf.min.mjs",
    pdfjsWorker: LIB + "pdfjs/pdf.worker.min.mjs",
    tesseract: LIB + "tesseract/tesseract.esm.min.js",
    workerOptions: {
        workerPath: LIB + "tesseract/worker.min.js",
        corePath: LIB + "core",
        // italiano e inglese in versione "fast" (tessdata_fast): più leggera e veloce di quella normale
        langPath: LIB + "lang-fast",
        // Tesseract.js conserva le lingue nel browser sotto questo nome: diverso da prima, altrimenti chi ha già
        // usato il riconoscimento continuerebbe con i file vecchi (più lenti)
        cachePath: "fast",
        workerBlobURL: false,
    },
};

let pdfjs = null;
let pool = null;
const waiting = [];
const docs = new Map();
let nextId = 1;

// Quanti lettori OCR in parallelo: ognuno tiene in memoria il motore e la lingua (oltre 100 MB sul telefono).
function poolSize() {
    const cores = navigator.hardwareConcurrency || 2;
    const mem = navigator.deviceMemory || 0;   // solo Chrome/Android; su iPhone non c'è
    const mobile = /Android|iPhone|iPad|iPod|Mobile/i.test(navigator.userAgent) || (navigator.maxTouchPoints > 1 && /Macintosh/.test(navigator.userAgent));
    if (mobile) return mem && mem <= 3 ? 1 : 2;
    return Math.max(2, Math.min(4, cores));
}

async function loadPdfjs() {
    if (!pdfjs) {
        try {
            pdfjs = await import(LOCAL.pdfjs);
            pdfjs.GlobalWorkerOptions.workerSrc = LOCAL.pdfjsWorker;
        } catch {
            pdfjs = await import(CDN.pdfjs);
            pdfjs.GlobalWorkerOptions.workerSrc = CDN.pdfjsWorker;
        }
    }
    return pdfjs;
}

async function loadPool() {
    if (!pool) {
        pool = (async () => {
            let mod, options = LOCAL.workerOptions;
            try { mod = await import(LOCAL.tesseract); }
            catch { mod = await import(CDN.tesseract); options = {}; }
            const createWorker = mod.createWorker || (mod.default && mod.default.createWorker);
            const make = async () => {
                try { return await createWorker("ita+eng", 1, options); }
                catch (e) {
                    if (options === LOCAL.workerOptions) { options = {}; return await createWorker("ita+eng", 1); }
                    throw e;
                }
            };
            const first = await make();   // il primo scarica i componenti, gli altri li trovano già in cache
            const rest = await Promise.all(Array.from({ length: poolSize() - 1 }, make));
            const workers = await Promise.all([first, ...rest].map(async w => {
                // testo sparso: titolo ed etichetta dello strumento sono scritte in punti diversi della fascia, tra i righi
                await w.setParameters({ tessedit_pageseg_mode: "11" });
                return w;
            }));
            return workers.map(w => ({ w, busy: false }));
        })();
        pool.catch(() => { pool = null; });
    }
    return pool;
}

async function acquire() {
    const slots = await loadPool();
    let slot = slots.find(s => !s.busy);
    if (!slot) slot = await new Promise(res => waiting.push(res));
    slot.busy = true;
    return slot;
}

function release(slot) {
    slot.busy = false;
    const next = waiting.shift();
    if (next) { slot.busy = true; next(slot); }
}

function free(canvas) {
    // su iOS la memoria delle immagini si libera solo azzerando le dimensioni
    if (canvas) { canvas.width = 0; canvas.height = 0; }
}

// Disegna solo il rettangolo [x, y, w, h] (frazioni della pagina già ruotata) alla scala data.
async function renderRegion(page, scale, rotation, fx, fy, fw, fh) {
    const viewport = page.getViewport({ scale, rotation });
    const x = Math.floor(viewport.width * fx), y = Math.floor(viewport.height * fy);
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.ceil(viewport.width * fw));
    canvas.height = Math.max(1, Math.ceil(viewport.height * fh));
    const ctx = canvas.getContext("2d", { willReadFrequently: true });
    ctx.fillStyle = "#fff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    await page.render({ canvasContext: ctx, viewport, transform: [1, 0, 0, 1, -x, -y] }).promise;
    return canvas;
}

export async function open(bytes) {
    const lib = await loadPdfjs();
    const doc = await lib.getDocument({ data: new Uint8Array(bytes).slice(), isEvalSupported: false }).promise;
    const id = nextId++;
    docs.set(id, doc);
    return id;
}

// fasce della pagina (dopo la rotazione): x, y, larghezza, altezza
const REGIONS = {
    Header: [0, 0, 1, 0.3],
    // sotto il titolo, a sinistra: l'etichetta dello strumento (piccola) è qui
    Label: [0, 0.07, 0.6, 0.15],
    FullPage: [0, 0, 1, 1],
};

export async function recognize(id, pageNumber, rotation, region) {
    const doc = docs.get(id);
    if (!doc) throw new Error("PDF non aperto");
    // prima il lettore libero, poi il disegno: chi aspetta non tiene immagini in memoria
    const slot = await acquire();
    let canvas = null;
    try {
        const page = await doc.getPage(pageNumber);
        const rot = (((page.rotate || 0) + rotation) % 360 + 360) % 360;
        const base = page.getViewport({ scale: 1, rotation: rot });
        // circa 1500 px di larghezza bastano per i titoli; le etichette degli strumenti sono piccole (circa 10 pt) e servono più punti
        const target = region === "Label" ? 2600 : region === "Header" ? 1500 : 1000;
        const scale = Math.min(3, Math.max(1, target / base.width));
        const [fx, fy, fw, fh] = REGIONS[region] || REGIONS.FullPage;
        canvas = await renderRegion(page, scale, rot, fx, fy, fw, fh);
        page.cleanup();
        const data = (await slot.w.recognize(canvas)).data;
        return { text: data.text || "", confidence: data.confidence || 0 };
    } finally {
        free(canvas);
        release(slot);
    }
}

// Direzione dei righi del pentagramma, da un'immagine piccola (circa 1000 px sul lato lungo, in bianco e nero):
// le righe del pentagramma sono lunghe linee scure che attraversano quasi tutta la pagina.
// Restituisce "Horizontal", "Vertical" o "Unknown". Costa pochi millisecondi, contro i secondi dell'OCR.
export async function staffOrientation(id, pageNumber) {
    const doc = docs.get(id);
    if (!doc) throw new Error("PDF non aperto");
    const page = await doc.getPage(pageNumber);
    const rot = ((page.rotate || 0) % 360 + 360) % 360;
    const base = page.getViewport({ scale: 1, rotation: rot });
    const scale = 1000 / Math.max(base.width, base.height);
    let canvas = null;
    try {
        canvas = await renderRegion(page, scale, rot, 0, 0, 1, 1);
        // niente page.cleanup(): l'immagine già decodificata serve subito dopo alla lettura del testo; poi la libera trim()
        const w = canvas.width, h = canvas.height;
        const px = canvas.getContext("2d", { willReadFrequently: true }).getImageData(0, 0, w, h).data;
        const dark = new Uint8Array(w * h);
        for (let i = 0, j = 0; i < dark.length; i++, j += 4)
            dark[i] = (px[j] * 0.299 + px[j + 1] * 0.587 + px[j + 2] * 0.114) < 160 ? 1 : 0;
        const hs = lineScore(dark, w, h, false), vs = lineScore(dark, w, h, true);
        if (hs >= 8 && hs >= 3 * vs) return "Horizontal";
        if (vs >= 8 && vs >= 3 * hs) return "Vertical";
        return "Unknown";
    } finally {
        free(canvas);
    }
}

// Conta le "bande" di 3 righe (o colonne) scure per oltre il 60% in almeno 3 quarti su 4 della loro lunghezza:
// la tolleranza serve per le scansioni un po' storte.
function lineScore(dark, w, h, transpose) {
    const len = transpose ? h : w, count = transpose ? w : h;
    const q = Math.floor(len / 4);
    let score = 0;
    for (let b = 0; b + 3 <= count; b += 3) {
        let full = 0;
        for (let s = 0; s < 4; s++) {
            let n = 0;
            for (let k = s * q; k < (s + 1) * q; k++) {
                let any = 0;
                for (let r = b; r < b + 3; r++) {
                    if (transpose ? dark[k * w + r] : dark[r * w + k]) { any = 1; break; }
                }
                n += any;
            }
            if (n > 0.6 * q) full++;
        }
        if (full >= 3) score++;
    }
    return score;
}

// Libera la cache di pdf.js (immagini delle pagine già lette): si chiama tra un gruppo di pagine e l'altro.
export async function trim(id) {
    const doc = docs.get(id);
    if (doc) { try { await doc.cleanup(); } catch { /* disegno in corso: si riprova al prossimo gruppo */ } }
}

// Chiude i lettori OCR (finito il riconoscimento): sul telefono restituisce centinaia di MB.
export async function releaseOcr() {
    const p = pool;
    pool = null;
    if (!p) return;
    try {
        const slots = await p;
        await Promise.all(slots.map(s => s.w.terminate().catch(() => { })));
    } catch { /* mai partiti */ }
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
// I simboli dei font musicali (area privata Unicode) non sono testo e si tolgono.
// "rotation" è di quanti gradi, in senso orario, girare la pagina come appare perché il testo sia dritto.
const UNREADABLE = /[\uE000-\uF8FF\u0000-\u001F]/g;
export async function textChunks(id, pageNumber) {
    const page = await docs.get(id).getPage(pageNumber);
    const content = await page.getTextContent();
    const items = content.items
        .map(i => i.str ? { ...i, str: i.str.replace(UNREADABLE, "") } : i)
        .filter(i => i.str && i.str.trim().length > 0 && i.transform);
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
    // l'angolo del testo è nel riferimento del PDF; la pagina si vede già girata del suo /Rotate (in senso orario)
    const rotation = (((best - (page.rotate || 0)) % 360) + 360) % 360;
    page.cleanup();
    return { rotation, chunks };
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
    try {
        await page.render({ canvasContext: canvas.getContext("2d"), viewport }).promise;
        page.cleanup();
        const blob = await new Promise(r => canvas.toBlob(r, "image/jpeg", 0.85));
        return URL.createObjectURL(blob);
    } finally {
        free(canvas);
    }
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
    try {
        await page.render({ canvasContext: canvas.getContext("2d"), viewport }).promise;
        page.cleanup();
        const blob = await new Promise(r => canvas.toBlob(r, "image/jpeg", 0.9));
        return new Uint8Array(await blob.arrayBuffer());
    } finally {
        free(canvas);
    }
}
