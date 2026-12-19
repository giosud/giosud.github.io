// Notifiche push del browser (Web Push). La chiave pubblica VAPID arriva da appsettings.json.
export function supported() {
    return "serviceWorker" in navigator && "PushManager" in window && "Notification" in window;
}

export function permission() {
    return "Notification" in window ? Notification.permission : "unsupported";
}

const asObject = s => { const j = s.toJSON(); return { endpoint: j.endpoint, p256dh: j.keys.p256dh, auth: j.keys.auth }; };

const urlB64 = base64 => {
    const pad = "=".repeat((4 - base64.length % 4) % 4);
    const raw = atob((base64 + pad).replace(/-/g, "+").replace(/_/g, "/"));
    return Uint8Array.from(raw, c => c.charCodeAt(0));
};

export async function current() {
    if (!supported()) return null;
    const reg = await navigator.serviceWorker.ready;
    const s = await reg.pushManager.getSubscription();
    return s ? asObject(s) : null;
}

/** Chiede il permesso e iscrive il dispositivo; null se il permesso e' negato. */
export async function subscribe(publicKey) {
    if (await Notification.requestPermission() !== "granted") return null;
    const reg = await navigator.serviceWorker.ready;
    const old = await reg.pushManager.getSubscription();
    if (old) await old.unsubscribe();
    return asObject(await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: urlB64(publicKey) }));
}

/** Disiscrive il dispositivo e restituisce il suo endpoint (o null). */
export async function unsubscribe() {
    const reg = await navigator.serviceWorker.ready;
    const s = await reg.pushManager.getSubscription();
    if (!s) return null;
    const endpoint = s.endpoint;
    await s.unsubscribe();
    return endpoint;
}

// Preferenze sul dispositivo: "off" = l'utente ha disattivato a mano, "later" = ha detto «Non ora»
export function getFlag(name) { return localStorage.getItem("push-" + name); }
export function setFlag(name, value) { value ? localStorage.setItem("push-" + name, value) : localStorage.removeItem("push-" + name); }
