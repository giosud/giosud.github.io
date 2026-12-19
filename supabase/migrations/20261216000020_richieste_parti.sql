-- =====================================================================
-- BandApp - Richiesta di parti mancanti.
-- Un membro o rinforzo che non ha la parte del suo strumento per un brano la puo' richiedere:
-- chi gestisce il repertorio (e l'amministratore) riceve una notifica e gestisce la richiesta;
-- quando la parte viene aggiunta (o la richiesta chiusa) chi l'ha chiesta viene avvisato.
-- Si puo' rieseguire senza problemi. Da eseguire dopo 20261216000019_brani_degli_eventi.sql.
-- =====================================================================

alter table public.notifications add column if not exists piece_id uuid references public.pieces (id) on delete cascade;

create table if not exists public.part_requests (
    id             uuid primary key default gen_random_uuid(),
    band_id        uuid not null references public.bands (id) on delete cascade,
    piece_id       uuid not null references public.pieces (id) on delete cascade,
    instrument_id  uuid not null references public.instruments (id) on delete cascade,
    member_id      uuid not null references public.band_members (id) on delete cascade,
    status         text not null default 'open' check (status in ('open', 'done', 'dismissed')),
    created_at     timestamptz not null default now(),
    resolved_at    timestamptz,
    resolved_by    uuid references public.profiles (id) on delete set null
);
-- una sola richiesta aperta per persona, brano e strumento
create unique index if not exists part_requests_open_uniq on public.part_requests (piece_id, instrument_id, member_id) where status = 'open';
create index if not exists part_requests_band_idx on public.part_requests (band_id, status);

-- Alla creazione: banda dal brano, richiedente = l'utente che scrive, solo per i propri strumenti
create or replace function public.part_request_before_insert()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_band uuid;
begin
    select band_id into v_band from public.pieces where id = new.piece_id;
    if v_band is null then raise exception 'Brano non trovato'; end if;
    new.band_id := v_band;
    new.member_id := public.my_member_id(v_band);
    if new.member_id is null then raise exception 'Non fai parte di questa banda'; end if;
    if not exists (select 1 from public.member_instruments mi where mi.member_id = new.member_id and mi.instrument_id = new.instrument_id) then
        raise exception 'Puoi richiedere solo le parti dei tuoi strumenti';
    end if;
    new.status := 'open'; new.resolved_at := null; new.resolved_by := null;
    return new;
end;
$$;
drop trigger if exists part_requests_bi on public.part_requests;
create trigger part_requests_bi before insert on public.part_requests
for each row execute function public.part_request_before_insert();

-- Chi gestisce il repertorio (amministratore compreso) riceve la notifica
create or replace function public.part_request_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_piece text; v_instr text; v_who text; v_user uuid;
begin
    select title into v_piece from public.pieces where id = new.piece_id;
    select name into v_instr from public.instruments where id = new.instrument_id;
    select p.full_name, bm.user_id into v_who, v_user
    from public.band_members bm join public.profiles p on p.id = bm.user_id where bm.id = new.member_id;
    insert into public.notifications (user_id, band_id, piece_id, title, body)
    select bm.user_id, new.band_id, new.piece_id, 'Richiesta di parte: ' || v_piece,
           coalesce(nullif(v_who, ''), 'Un membro') || ' chiede la parte di ' || v_instr
    from public.band_members bm
    where bm.band_id = new.band_id
      and public.member_level(bm.id, 'repertoire') >= 2
      and bm.user_id is distinct from v_user;
    return new;
end;
$$;
drop trigger if exists part_requests_ai on public.part_requests;
create trigger part_requests_ai after insert on public.part_requests
for each row execute function public.part_request_notify();

-- Quando una richiesta viene chiusa: data e autore, e avviso a chi l'aveva fatta
create or replace function public.part_request_before_update()
returns trigger language plpgsql set search_path = public as $$
begin
    if old.status = 'open' and new.status <> 'open' then
        new.resolved_at := now();
        new.resolved_by := auth.uid();
    end if;
    -- si cambia solo lo stato
    new.band_id := old.band_id; new.piece_id := old.piece_id; new.instrument_id := old.instrument_id;
    new.member_id := old.member_id; new.created_at := old.created_at;
    return new;
end;
$$;
drop trigger if exists part_requests_bu on public.part_requests;
create trigger part_requests_bu before update on public.part_requests
for each row execute function public.part_request_before_update();

create or replace function public.part_request_closed_notify()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_piece text; v_instr text; v_user uuid;
begin
    if old.status = 'open' and new.status <> 'open' then
        select title into v_piece from public.pieces where id = new.piece_id;
        select name into v_instr from public.instruments where id = new.instrument_id;
        select user_id into v_user from public.band_members where id = new.member_id;
        insert into public.notifications (user_id, band_id, piece_id, title, body)
        values (v_user, new.band_id, new.piece_id,
                case new.status when 'done' then 'Parte disponibile: ' || v_piece else 'Richiesta chiusa: ' || v_piece end,
                case new.status when 'done' then 'Ora puoi scaricare la parte di ' || v_instr
                                else 'La richiesta della parte di ' || v_instr || ' e'' stata chiusa senza aggiungerla' end);
    end if;
    return new;
end;
$$;
drop trigger if exists part_requests_au on public.part_requests;
create trigger part_requests_au after update on public.part_requests
for each row execute function public.part_request_closed_notify();

-- Quando una parte con pagine viene aggiunta, le richieste aperte per quello strumento si chiudono da sole
create or replace function public.part_added_close_requests()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.file_id is not null and new.page_from is not null then
        update public.part_requests set status = 'done'
        where piece_id = new.piece_id and instrument_id = new.instrument_id and status = 'open';
    end if;
    return new;
end;
$$;
drop trigger if exists piece_parts_close_requests on public.piece_parts;
create trigger piece_parts_close_requests after insert or update of file_id, page_from on public.piece_parts
for each row execute function public.part_added_close_requests();

alter table public.part_requests enable row level security;
drop policy if exists part_requests_select on public.part_requests;
create policy part_requests_select on public.part_requests for select to authenticated
using (member_id = public.my_member_id(band_id) or public.has_perm(band_id, 'repertoire', 2));
drop policy if exists part_requests_insert on public.part_requests;
create policy part_requests_insert on public.part_requests for insert to authenticated
with check (exists (select 1 from public.pieces p where p.id = piece_id));
drop policy if exists part_requests_update on public.part_requests;
create policy part_requests_update on public.part_requests for update to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));
drop policy if exists part_requests_delete on public.part_requests;
create policy part_requests_delete on public.part_requests for delete to authenticated
using (public.has_perm(band_id, 'repertoire', 2) or (member_id = public.my_member_id(band_id) and status = 'open'));

grant select, insert, update, delete on public.part_requests to authenticated;
