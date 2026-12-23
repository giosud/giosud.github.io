// Caution! Be sure you understand the caveats before publishing an application with
// offline support. See https://aka.ms/blazor-offline-considerations

self.importScripts('./service-worker-assets.js');
self.addEventListener('install', event => event.waitUntil(onInstall(event)));
self.addEventListener('activate', event => event.waitUntil(onActivate(event)));
self.addEventListener('fetch', event => event.respondWith(onFetch(event)));

const cacheNamePrefix = 'offline-cache-';
const cacheName = `${cacheNamePrefix}${self.assetsManifest.version}`;
const offlineAssetsInclude = [ /\.dll$/, /\.pdb$/, /\.wasm/, /\.html/, /\.js$/, /\.json$/, /\.css$/, /\.woff2?$/, /\.png$/, /\.jpe?g$/, /\.gif$/, /\.ico$/, /\.blat$/, /\.dat$/, /\.webmanifest$/ ];
const offlineAssetsExclude = [ /^service-worker\.js$/, /^ocr-lib\// ];

// Lettore PDF e OCR (circa 15 MB): non si scaricano con l'app, ma restano in questa cache dopo il primo uso.
// Se si aggiornano i file in ocr-lib va cambiato il nome della cache.
const ocrCacheName = 'ocr-lib-v1';

// Replace with your base path if you are hosting on a subfolder. Ensure there is a trailing '/'.
const base = "/";
const baseUrl = new URL(base, self.origin);
const manifestUrlList = self.assetsManifest.assets.map(asset => new URL(asset.url, baseUrl).href);

async function onInstall(event) {
    console.info('Service worker: Install');

    // Fetch and cache all matching items from the assets manifest
    const assetsRequests = self.assetsManifest.assets
        .filter(asset => offlineAssetsInclude.some(pattern => pattern.test(asset.url)))
        .filter(asset => !offlineAssetsExclude.some(pattern => pattern.test(asset.url)))
        .map(asset => new Request(asset.url, { integrity: asset.hash, cache: 'no-cache' }));
    await caches.open(cacheName).then(cache => cache.addAll(assetsRequests));
    // La nuova versione aspetta: la pagina mostra "È disponibile una nuova versione" e la attiva col tasto Aggiorna.
    // Solo se quella in uso è così vecchia da non avere l'avviso prende subito il suo posto, altrimenti resterebbe
    // in attesa finché l'app non viene chiusa del tutto.
    if (await vecchiaSenzaAvviso()) self.skipWaiting();
}

async function vecchiaSenzaAvviso() {
    let vecchia = false;
    for (const key of await caches.keys()) {
        if (!key.startsWith(cacheNamePrefix) || key === cacheName) continue;
        const cache = await caches.open(key);
        if (await cache.match('js/aggiornamenti.js')) return false;
        if (await cache.match('index.html')) vecchia = true;
    }
    return vecchia;
}

// Tasto "Aggiorna" dell'avviso (js/aggiornamenti.js)
self.addEventListener('message', event => {
    if (event.data?.type === 'SKIP_WAITING') self.skipWaiting();
});

async function onActivate(event) {
    console.info('Service worker: Activate');

    // Delete unused caches
    const cacheKeys = await caches.keys();
    await Promise.all(cacheKeys
        .filter(key => key.startsWith(cacheNamePrefix) && key !== cacheName)
        .map(key => caches.delete(key)));
    // Lingue dell'OCR della versione precedente (ora in ocr-lib/lang-fast): non servono più, si libera lo spazio.
    // Il resto della cache (motore OCR e lettore PDF) non è cambiato e non va riscaricato.
    try {
        const ocrCache = await caches.open(ocrCacheName);
        const oldLang = new URL('ocr-lib/lang/', baseUrl).href;
        for (const request of await ocrCache.keys())
            if (request.url.startsWith(oldLang)) await ocrCache.delete(request);
    } catch { }
    await self.clients.claim();
}

async function ocrLibFetch(request) {
    const cache = await caches.open(ocrCacheName);
    const cached = await cache.match(request);
    if (cached) return cached;
    const response = await fetch(request);
    if (response.ok) {
        // se lo spazio non basta il file si usa lo stesso, senza conservarlo
        try { await cache.put(request, response.clone()); } catch { }
    }
    return response;
}

async function onFetch(event) {
    if (event.request.method === 'GET' && event.request.mode !== 'navigate'
        && event.request.url.startsWith(new URL('ocr-lib/', baseUrl).href)) return ocrLibFetch(event.request);

    let cachedResponse = null;
    if (event.request.method === 'GET') {
        // For all navigation requests, try to serve index.html from cache,
        // unless that request is for an offline resource.
        // If you need some URLs to be server-rendered, edit the following check to exclude those URLs
        const shouldServeIndexHtml = event.request.mode === 'navigate'
            && !manifestUrlList.some(url => url === event.request.url);

        const request = shouldServeIndexHtml ? 'index.html' : event.request;
        const cache = await caches.open(cacheName);
        cachedResponse = await cache.match(request);
    }

    return cachedResponse || fetch(event.request);
}

// Notifiche push
self.addEventListener('push', event => {
    let data = {};
    try { data = event.data ? event.data.json() : {}; } catch { data = { title: 'diAPPason', body: event.data ? event.data.text() : '' }; }
    event.waitUntil(self.registration.showNotification(data.title || 'diAPPason', {
        body: data.body || '',
        icon: 'icon-192.png',
        badge: 'badge-96.png',
        data: { url: data.url || '' }
    }));
});

self.addEventListener('notificationclick', event => {
    event.notification.close();
    const target = new URL(event.notification.data?.url || '', self.registration.scope).href;
    event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(list => {
        for (const c of list) {
            if ('focus' in c) { c.navigate(target); return c.focus(); }
        }
        return self.clients.openWindow(target);
    }));
});
