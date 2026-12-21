// Registra il service worker e avvisa quando è pronta una nuova versione dell'app.
// La nuova versione resta in attesa finché non si tocca "Aggiorna" (o l'app viene chiusa del tutto).
(() => {
    if (!('serviceWorker' in navigator)) return;

    const OGNI = 60 * 60 * 1000;
    const sw = navigator.serviceWorker;
    const avviso = document.getElementById('nuova-versione');
    const tasto = avviso?.querySelector('[data-aggiorna]');
    let registrazione = null;
    let controllata = !!sw.controller;   // al primo utilizzo non c'è una versione precedente da sostituire
    let ricaricata = false;

    const ricarica = () => {
        if (ricaricata) return;
        ricaricata = true;
        location.reload();
    };

    const mostraSePronta = () => {
        if (!avviso || !registrazione?.waiting || !sw.controller) return;
        tasto.disabled = false;
        avviso.hidden = false;
    };

    const segui = worker => worker?.addEventListener('statechange', () => {
        if (worker.state === 'installed') mostraSePronta();
    });

    const controlla = async () => {
        if (!registrazione) return;
        try { await registrazione.update(); } catch { /* senza rete: si riprova al prossimo controllo */ }
        mostraSePronta();
    };

    tasto?.addEventListener('click', () => {
        tasto.disabled = true;
        // se è già stata attivata da un'altra scheda basta ricaricare
        if (registrazione?.waiting) registrazione.waiting.postMessage({ type: 'SKIP_WAITING' });
        else ricarica();
    });
    avviso?.querySelector('[data-chiudi]').addEventListener('click', () => { avviso.hidden = true; });

    sw.addEventListener('controllerchange', () => {
        if (controllata) ricarica();
        controllata = true;
    });

    document.addEventListener('visibilitychange', () => { if (document.visibilityState === 'visible') controlla(); });
    setInterval(controlla, OGNI);

    sw.register('service-worker.js', { updateViaCache: 'none' }).then(r => {
        registrazione = r;
        r.addEventListener('updatefound', () => segui(r.installing));
        segui(r.installing);
        mostraSePronta();
    }).catch(e => console.warn('Service worker non registrato:', e));
})();
