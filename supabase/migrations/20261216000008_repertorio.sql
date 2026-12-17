-- =====================================================================
-- BandApp - Repertorio: brani della banda, file PDF e sezioni per strumento.
-- Da eseguire nell'editor SQL di Supabase dopo gli script precedenti.
-- Lettura: permesso "repertoire" livello 1; modifica: livello 2.
-- =====================================================================

-- Brani
create table public.pieces (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    title       text not null check (length(trim(title)) > 0),
    composer    text,
    tags        text[] not null default '{}',
    youtube_url text,
    -- chi vede il brano: 'events' = solo se collegato a un evento a cui partecipa (regola da attivare con gli eventi),
    -- 'all' = tutti i membri, 'none' = solo chi gestisce il repertorio
    share_mode  text not null default 'events' check (share_mode in ('events', 'all', 'none')),
    created_by  uuid default auth.uid() references public.profiles (id) on delete set null,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);
create index pieces_band_idx on public.pieces (band_id, created_at desc);

-- File di un brano (per ora PDF interi nello Storage)
create table public.piece_files (
    id            uuid primary key default gen_random_uuid(),
    piece_id      uuid not null references public.pieces (id) on delete cascade,
    band_id       uuid not null references public.bands (id) on delete cascade,
    name          text not null,
    storage_path  text not null,
    size_bytes    bigint,
    created_at    timestamptz not null default now()
);
create index piece_files_piece_idx on public.piece_files (piece_id);

-- Sezioni: a ogni strumento della banda corrisponde un file e un intervallo di pagine
create table public.piece_parts (
    id            uuid primary key default gen_random_uuid(),
    piece_id      uuid not null references public.pieces (id) on delete cascade,
    band_id       uuid not null references public.bands (id) on delete cascade,
    instrument_id uuid not null references public.instruments (id) on delete cascade,
    file_id       uuid references public.piece_files (id) on delete set null,
    page_from     int check (page_from is null or page_from >= 1),
    page_to       int check (page_to is null or page_to >= 1),
    created_at    timestamptz not null default now(),
    unique (piece_id, instrument_id),
    check (page_from is null or page_to is null or page_to >= page_from)
);
create index piece_parts_piece_idx on public.piece_parts (piece_id);

-- La banda dei file e delle sezioni e' sempre quella del brano; aggiorna anche la data di modifica
create or replace function public.set_piece_child_band()
returns trigger language plpgsql set search_path = public as $$
begin
    select p.band_id into new.band_id from public.pieces p where p.id = new.piece_id;
    if new.band_id is null then raise exception 'Brano non trovato'; end if;
    return new;
end;
$$;

create trigger piece_files_band before insert or update of piece_id on public.piece_files
for each row execute function public.set_piece_child_band();
create trigger piece_parts_band before insert or update of piece_id on public.piece_parts
for each row execute function public.set_piece_child_band();

create or replace function public.touch_piece()
returns trigger language plpgsql set search_path = public as $$
begin
    new.updated_at := now();
    new.band_id := old.band_id;   -- un brano non cambia banda
    return new;
end;
$$;
create trigger pieces_touch before update on public.pieces
for each row execute function public.touch_piece();

-- Lo strumento di una sezione deve essere della stessa banda del brano
create or replace function public.check_part_instrument()
returns trigger language plpgsql set search_path = public as $$
begin
    if not exists (select 1 from public.instruments i where i.id = new.instrument_id and i.band_id = new.band_id) then
        raise exception 'Lo strumento non appartiene alla banda del brano';
    end if;
    if new.file_id is not null and not exists (select 1 from public.piece_files f where f.id = new.file_id and f.piece_id = new.piece_id) then
        raise exception 'Il file non appartiene al brano';
    end if;
    return new;
end;
$$;
create trigger piece_parts_check after insert or update on public.piece_parts
for each row execute function public.check_part_instrument();
-- (il trigger di banda sopra scatta per primo: l'ordine dei trigger e' alfabetico)

-- Permessi (RLS)
alter table public.pieces enable row level security;
alter table public.piece_files enable row level security;
alter table public.piece_parts enable row level security;

create policy pieces_select on public.pieces for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1));
create policy pieces_write on public.pieces for all to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));

create policy piece_files_select on public.piece_files for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1));
create policy piece_files_write on public.piece_files for all to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));

create policy piece_parts_select on public.piece_parts for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1));
create policy piece_parts_write on public.piece_parts for all to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));

grant select, insert, update, delete on public.pieces, public.piece_files, public.piece_parts to authenticated;

-- ---------------------------------------------------------------------
-- Storage: bucket privato "scores" (percorso: <id banda>/<id brano>/<file>.pdf), solo PDF, massimo 25 MB
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('scores', 'scores', false, 26214400, array['application/pdf'])
on conflict (id) do nothing;

create policy scores_select on storage.objects for select to authenticated
using (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 1));
create policy scores_insert on storage.objects for insert to authenticated
with check (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2));
create policy scores_update on storage.objects for update to authenticated
using (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2));
create policy scores_delete on storage.objects for delete to authenticated
using (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2));
