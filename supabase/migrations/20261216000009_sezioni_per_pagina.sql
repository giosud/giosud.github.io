-- Sezioni per pagina: uno strumento può avere più gruppi di pagine nello stesso brano
-- (es. pagine 3-4 e 9-10 dello stesso PDF), perché l'assegnazione si fa pagina per pagina.
-- Resta unico lo stesso intervallo nello stesso file.

alter table public.piece_parts drop constraint if exists piece_parts_piece_id_instrument_id_key;

alter table public.piece_parts
    add constraint piece_parts_intervallo_unico unique (piece_id, instrument_id, file_id, page_from, page_to);
