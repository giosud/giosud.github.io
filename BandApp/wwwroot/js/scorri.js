/** Porta in vista, in orizzontale, l'elemento attivo di una fila che scorre. */
export function showActive(row) {
    const on = row?.querySelector('.on');
    if (on) row.scrollLeft = on.offsetLeft - row.offsetLeft - (row.clientWidth - on.offsetWidth) / 2;
}
