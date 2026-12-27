// Estrazione di pagine da un PDF e download (singolo PDF o archivio .zip), tutto nel browser.
// Le librerie si scaricano solo la prima volta che servono.
import * as ocr from "./ocr.js";

const PDFLIB = "https://cdn.jsdelivr.net/npm/pdf-lib@1.17.1/dist/pdf-lib.esm.min.js";
const JSZIP = "https://cdn.jsdelivr.net/npm/jszip@3.10.1/+esm";

let pdfLib = null;
let jsZip = null;
const sources = new Map();
const zips = new Map();
let nextId = 1;

async function lib() { return pdfLib ??= await import(PDFLIB); }

/** Apre il PDF di origine e ne restituisce un identificativo. */
export async function openSource(bytes) {
    const L = await lib();
    const data = new Uint8Array(bytes).slice();
    const src = { data, doc: null, viewer: null };
    try {
        src.doc = await L.PDFDocument.load(data);
    } catch (e) {
        // file protetto (es. cifrato): si ricostruiscono le pagine come immagini
        src.viewer = await ocr.open(data);
    }
    const id = nextId++;
    sources.set(id, src);
    return id;
}

export function closeSource(id) {
    const s = sources.get(id);
    sources.delete(id);
    if (s?.viewer != null) ocr.close(s.viewer);
}

/** Un nuovo PDF con le sole pagine indicate (numerate da 1), nell'ordine dato. */
export async function extract(id, pages, rotations) {
    const L = await lib();
    const s = sources.get(id);
    if (!s) throw new Error("PDF non aperto");
    const out = await L.PDFDocument.create();
    if (s.doc) {
        const max = s.doc.getPageCount();
        const keep = pages.map((p, i) => ({ p, r: rotations?.[i] || 0 })).filter(x => x.p >= 1 && x.p <= max);
        const copied = await out.copyPages(s.doc, keep.map(x => x.p - 1));
        copied.forEach((page, i) => {
            out.addPage(page);
            if (keep[i].r) page.setRotation(L.degrees((page.getRotation().angle + keep[i].r) % 360));
        });
    } else {
        for (let i = 0; i < pages.length; i++) {
            const jpg = await out.embedJpg(await ocr.renderJpeg(s.viewer, pages[i], 2, rotations?.[i] || 0));
            const page = out.addPage([jpg.width / 2, jpg.height / 2]);
            page.drawImage(jpg, { x: 0, y: 0, width: jpg.width / 2, height: jpg.height / 2 });
        }
    }
    return await out.save();
}

function save(name, blob) {
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = name;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 60000);
}

export function downloadBytes(name, bytes) {
    save(name, new Blob([new Uint8Array(bytes)], { type: "application/pdf" }));
}

/** Un archivio nuovo, con un suo identificativo: due preparazioni insieme non si mescolano. */
export async function zipStart() {
    jsZip ??= (await import(JSZIP)).default;
    const id = nextId++;
    zips.set(id, new jsZip());
    return id;
}

export function zipAdd(id, name, bytes) {
    zips.get(id).file(name, new Uint8Array(bytes));
}

/** Scarica l'archivio e ne restituisce la dimensione in byte. */
export async function zipDownload(id, name) {
    const blob = await zips.get(id).generateAsync({ type: "blob", compression: "DEFLATE" });
    save(name, blob);
    return blob.size;
}

export function zipClose(id) { zips.delete(id); }
