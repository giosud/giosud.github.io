// Bacheca e Home: segnala i messaggi comparsi sullo schermo e mostra il biglietto ridotto quando quello grande esce dalla vista.

const SEEN_MS = 900;   // quanto deve restare visibile un messaggio per contare come letto

/** Osserva i messaggi non letti (data-unread) dentro root; chiama OnSeen(ids) sul componente. */
export function watchPosts(root, component) {
    const timers = new Map();
    let batch = [], flush = 0;
    const send = () => {
        flush = 0;
        const ids = batch; batch = [];
        if (ids.length) component.invokeMethodAsync('OnSeen', ids).catch(() => { });
    };
    const io = new IntersectionObserver(entries => {
        for (const e of entries) {
            const id = e.target.dataset.unread;
            const tall = e.target.offsetHeight > innerHeight * 0.6;
            if (e.isIntersecting && (tall || e.intersectionRatio >= 0.6)) {
                if (!timers.has(id)) timers.set(id, setTimeout(() => {
                    io.unobserve(e.target);
                    batch.push(id);
                    flush ||= setTimeout(send, 300);
                }, SEEN_MS));
            } else { clearTimeout(timers.get(id)); timers.delete(id); }
        }
    }, { threshold: [0, 0.6] });
    const known = new WeakSet();
    const scan = () => root.querySelectorAll('[data-unread]').forEach(el => { if (!known.has(el)) { known.add(el); io.observe(el); } });
    scan();
    const mo = new MutationObserver(scan);
    mo.observe(root, { childList: true, subtree: true });
    return { dispose() { io.disconnect(); mo.disconnect(); timers.forEach(clearTimeout); clearTimeout(flush); } };
}

/** Mostra slot quando ticket non è più visibile sotto la barra superiore. */
export function watchTicket(ticket, slot) {
    const io = new IntersectionObserver(([e]) => { slot.dataset.show = e.isIntersecting ? '0' : '1'; }, { rootMargin: '-70px 0px 0px 0px' });
    io.observe(ticket);
    return { dispose() { io.disconnect(); } };
}
