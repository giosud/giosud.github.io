-- Rotazione delle pagine di un PDF, decisa nell'editor delle sezioni (o rilevata dal riconoscimento).
-- Mappa "numero pagina" -> gradi in senso orario (90, 180, 270); le pagine non indicate restano come sono.

alter table public.piece_files
    add column if not exists page_rotations jsonb not null default '{}'::jsonb;
