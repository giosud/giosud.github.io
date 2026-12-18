-- =====================================================================
-- BandApp - Fase 2, passo 1: eventi, partecipanti e scaletta.
-- Da eseguire nell'editor SQL di Supabase dopo gli script precedenti.
-- Permessi: "events" livello 1 = vede gli eventi a cui e' associato, livello 2 = li gestisce.
-- Alla creazione di un evento tutti i membri (non i rinforzi) ne diventano partecipanti.
-- =====================================================================

create table public.events (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    kind        text not null default 'rehearsal' check (kind in ('rehearsal', 'concert', 'service')),
    title       text not null check (length(trim(title)) > 0),
    starts_at   timestamptz not null,
    ends_at     timestamptz not null,
    location    text,
    notes       text,
    series_id   uuid,                      -- prove ricorrenti (passo 2)
    created_by  uuid default auth.uid() references public.profiles (id) on delete set null,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now(),
    check (ends_at > starts_at)
);
create index events_band_idx on public.events (band_id, starts_at);

-- Partecipanti all'evento: risposta prevista e, piu' avanti, presenza confermata dall'appello
create table public.event_members (
    event_id     uuid not null references public.events (id) on delete cascade,
    member_id    uuid not null references public.band_members (id) on delete cascade,
    band_id      uuid not null references public.bands (id) on delete cascade,
    response     text not null default 'going' check (response in ('going', 'declined')),
    attended     boolean,                  -- appello (passo 3)
    attended_at  timestamptz,
    check_in     text check (check_in in ('manual', 'qr')),
    marked_by    uuid references public.band_members (id) on delete set null,
    primary key (event_id, member_id)
);
create index event_members_member_idx on public.event_members (member_id);

-- Scaletta: brani del repertorio in ordine
create table public.event_pieces (
    event_id  uuid not null references public.events (id) on delete cascade,
    piece_id  uuid not null references public.pieces (id) on delete cascade,
    band_id   uuid not null references public.bands (id) on delete cascade,
    position  int not null default 0,
    primary key (event_id, piece_id)
);

-- Richieste di avvisare i membri (l'invio vero e proprio verra' gestito piu' avanti)
create table public.event_notices (
    id          uuid primary key default gen_random_uuid(),
    event_id    uuid not null references public.events (id) on delete cascade,
    band_id     uuid not null references public.bands (id) on delete cascade,
    kind        text not null check (kind in ('created', 'updated')),
    created_by  uuid default auth.uid() references public.profiles (id) on delete set null,
    created_at  timestamptz not null default now()
);

-- La banda dei figli e' sempre quella dell'evento; membro e brano devono essere della stessa banda
create or replace function public.set_event_child_band()
returns trigger language plpgsql set search_path = public as $$
begin
    select e.band_id into new.band_id from public.events e where e.id = new.event_id;
    if new.band_id is null then raise exception 'Evento non trovato'; end if;
    return new;
end;
$$;
create trigger event_members_band before insert or update of event_id on public.event_members
for each row execute function public.set_event_child_band();
create trigger event_pieces_band before insert or update of event_id on public.event_pieces
for each row execute function public.set_event_child_band();
create trigger event_notices_band before insert or update of event_id on public.event_notices
for each row execute function public.set_event_child_band();

create or replace function public.check_event_child()
returns trigger language plpgsql set search_path = public as $$
begin
    if tg_table_name = 'event_members' then
        if not exists (select 1 from public.band_members m where m.id = new.member_id and m.band_id = new.band_id) then
            raise exception 'Il membro non appartiene alla banda dell''evento';
        end if;
    else
        if not exists (select 1 from public.pieces p where p.id = new.piece_id and p.band_id = new.band_id) then
            raise exception 'Il brano non appartiene alla banda dell''evento';
        end if;
    end if;
    return new;
end;
$$;
create trigger event_members_check after insert or update on public.event_members
for each row execute function public.check_event_child();
create trigger event_pieces_check after insert or update on public.event_pieces
for each row execute function public.check_event_child();

create or replace function public.touch_event()
returns trigger language plpgsql set search_path = public as $$
begin
    new.updated_at := now();
    new.band_id := old.band_id;   -- un evento non cambia banda
    return new;
end;
$$;
create trigger events_touch before update on public.events
for each row execute function public.touch_event();

-- Nuovo evento: tutti i membri della banda (amministratore e membri, non i rinforzi) partecipano
create or replace function public.add_event_members()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    insert into public.event_members (event_id, member_id, band_id)
    select new.id, m.id, new.band_id from public.band_members m
    where m.band_id = new.band_id and m.role in ('admin', 'member')
    on conflict do nothing;
    return new;
end;
$$;
create trigger events_add_members after insert on public.events
for each row execute function public.add_event_members();

-- Nuovo membro (o rinforzo promosso a membro): partecipa agli eventi futuri
create or replace function public.join_future_events()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.role in ('admin', 'member') then
        insert into public.event_members (event_id, member_id, band_id)
        select e.id, new.id, new.band_id from public.events e
        where e.band_id = new.band_id and e.starts_at > now()
        on conflict do nothing;
    end if;
    return new;
end;
$$;
create trigger band_members_join_events after insert or update of role on public.band_members
for each row execute function public.join_future_events();

-- Ognuno puo' cambiare solo la propria risposta e solo prima dell'inizio dell'evento;
-- presenze e appello sono di chi gestisce eventi o presenze
create or replace function public.guard_event_member_update()
returns trigger language plpgsql set search_path = public as $$
begin
    if public.has_perm(old.band_id, 'events', 2) or public.has_perm(old.band_id, 'attendance', 2) then
        return new;
    end if;
    if (new.event_id, new.member_id, new.band_id, new.attended, new.attended_at, new.check_in, new.marked_by)
       is distinct from (old.event_id, old.member_id, old.band_id, old.attended, old.attended_at, old.check_in, old.marked_by) then
        raise exception 'Puoi cambiare solo la tua risposta';
    end if;
    if now() >= (select e.starts_at from public.events e where e.id = old.event_id) then
        raise exception 'L''evento e'' gia'' iniziato: la risposta non si puo'' piu'' cambiare';
    end if;
    return new;
end;
$$;
create trigger event_members_guard before update on public.event_members
for each row execute function public.guard_event_member_update();

-- Sono tra i partecipanti di questo evento? (funzione di servizio per le regole di lettura)
create or replace function public.i_am_invited(p_event_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.event_members em
                   join public.band_members m on m.id = em.member_id
                   where em.event_id = p_event_id and m.user_id = auth.uid());
$$;

-- Permessi (RLS)
alter table public.events enable row level security;
alter table public.event_members enable row level security;
alter table public.event_pieces enable row level security;
alter table public.event_notices enable row level security;

create policy events_select on public.events for select to authenticated
using (public.has_perm(band_id, 'events', 2)
       or public.has_perm(band_id, 'attendance', 2)
       or (public.has_perm(band_id, 'events', 1) and public.i_am_invited(id)));
create policy events_write on public.events for all to authenticated
using (public.has_perm(band_id, 'events', 2)) with check (public.has_perm(band_id, 'events', 2));

create policy event_members_select on public.event_members for select to authenticated
using (public.has_perm(band_id, 'events', 2)
       or public.has_perm(band_id, 'attendance', 2)
       or member_id = public.my_member_id(band_id)
       or (public.has_perm(band_id, 'events', 1) and public.i_am_invited(event_id)));
create policy event_members_insert on public.event_members for insert to authenticated
with check (public.has_perm(band_id, 'events', 2));
create policy event_members_update on public.event_members for update to authenticated
using (public.has_perm(band_id, 'events', 2)
       or public.has_perm(band_id, 'attendance', 2)
       or member_id = public.my_member_id(band_id))
with check (public.has_perm(band_id, 'events', 2)
       or public.has_perm(band_id, 'attendance', 2)
       or member_id = public.my_member_id(band_id));
create policy event_members_delete on public.event_members for delete to authenticated
using (public.has_perm(band_id, 'events', 2));

create policy event_pieces_select on public.event_pieces for select to authenticated
using (exists (select 1 from public.events e where e.id = event_id));
create policy event_pieces_write on public.event_pieces for all to authenticated
using (public.has_perm(band_id, 'events', 2)) with check (public.has_perm(band_id, 'events', 2));

create policy event_notices_select on public.event_notices for select to authenticated
using (public.has_perm(band_id, 'events', 2));
create policy event_notices_insert on public.event_notices for insert to authenticated
with check (public.has_perm(band_id, 'events', 2));

grant select, insert, update, delete on public.events, public.event_members, public.event_pieces to authenticated;
grant select, insert on public.event_notices to authenticated;
