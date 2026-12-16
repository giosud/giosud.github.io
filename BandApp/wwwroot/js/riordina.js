// Riordino di un elenco trascinando la maniglia (funziona con mouse e dita).
// Il DOM viene rimesso com'era alla fine: è Blazor a ridisegnare il nuovo ordine.
export function init(list, dotnet) {
    list.addEventListener('pointerdown', e => {
        const handle = e.target.closest('[data-handle]');
        if (!handle || !list.contains(handle)) return;
        const item = handle.closest('[data-id]');
        if (!item) return;
        e.preventDefault();
        const original = [...list.querySelectorAll(':scope > [data-id]')];
        const startOrder = original.map(x => x.dataset.id).join();
        try { handle.setPointerCapture(e.pointerId); } catch { }
        item.classList.add('dragging');

        const move = ev => {
            const y = ev.clientY;
            const others = [...list.querySelectorAll(':scope > [data-id]:not(.dragging)')];
            const before = others.find(o => { const r = o.getBoundingClientRect(); return y < r.top + r.height / 2; });
            if (before) { if (item.nextElementSibling !== before) list.insertBefore(item, before); }
            else if (list.lastElementChild !== item) list.appendChild(item);
            const box = list.getBoundingClientRect();
            if (y < box.top + 40) list.scrollTop -= 12;
            else if (y > box.bottom - 40) list.scrollTop += 12;
        };
        const end = () => {
            window.removeEventListener('pointermove', move);
            window.removeEventListener('pointerup', end);
            window.removeEventListener('pointercancel', end);
            item.classList.remove('dragging');
            const ids = [...list.querySelectorAll(':scope > [data-id]')].map(x => x.dataset.id);
            original.forEach(x => list.appendChild(x));
            if (ids.join() !== startOrder) dotnet.invokeMethodAsync('OnReordered', ids);
        };
        window.addEventListener('pointermove', move);
        window.addEventListener('pointerup', end);
        window.addEventListener('pointercancel', end);
    });
}
