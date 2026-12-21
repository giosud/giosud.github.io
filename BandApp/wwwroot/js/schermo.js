/** Avvisa il componente quando la larghezza dello schermo supera (o scende sotto) una soglia. */
export function watch(ref, query) {
    const m = window.matchMedia(query);
    m.addEventListener('change', e => ref.invokeMethodAsync('WideChanged', e.matches));
    return m.matches;
}
