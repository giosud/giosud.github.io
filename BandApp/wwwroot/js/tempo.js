// Fuso orario del browser: il codice .NET in WebAssembly non lo conosce, quindi le conversioni si fanno qui.
const pad = n => String(n).padStart(2, '0');
const local = d => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}:${pad(d.getSeconds())}`;

// Date ISO (UTC) -> date locali "aaaa-mm-ggThh:mm:ss"
export function toLocal(isoList) { return isoList.map(s => local(new Date(s))); }

// Data locale "aaaa-mm-ggThh:mm" -> ISO UTC
export function fromLocal(text) { return new Date(text).toISOString(); }

export function now() { return local(new Date()); }

export function timeZone() { return Intl.DateTimeFormat().resolvedOptions().timeZone || "Europe/Rome"; }
