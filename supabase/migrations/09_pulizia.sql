-- Pulizia del database (21 dicembre 2026)
-- Toglie la funzione reorder_instruments: serviva al trascinamento degli strumenti,
-- ormai sostituito dall'ordine automatico per famiglia e alfabetico. L'app non la usa piu'.
-- La colonna instruments.sort_order resta: la usano ancora viste, trigger e catalogo
-- (ordine delle parti negli elenchi di strumenti), e toglierla non porterebbe vantaggi.
-- Lo script si puo' rieseguire senza danni.
drop function if exists public.reorder_instruments(uuid, uuid[]);
