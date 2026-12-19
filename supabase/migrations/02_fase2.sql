-- =====================================================================
-- BandApp - FASE 2: eventi, ricorrenze, appello, notifiche (app + push), parti, promemoria, visibilita'
-- Da eseguire dopo 01_fase1.sql, una sola volta (alcune parti creano tabelle senza 'if not exists').
-- Per cambiare funzioni o permessi gia' installati, rieseguire solo la parte interessata.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Parte: eventi
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Parte: ricorrenze
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Fase 2, passo 2: prove ricorrenti.
-- Da eseguire dopo 20261216000013_eventi.sql.
-- Una "ricorrenza" e' un giorno della settimana con orario di inizio e di fine (es. giovedi' 21:00-23:00);
-- piu' giorni sono piu' ricorrenze. Gli eventi vengono creati per il mese corrente e, negli ultimi
-- 7 giorni del mese, anche per il mese successivo. La creazione automatica gira ogni giorno con pg_cron.
-- =====================================================================

create table public.event_series (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    kind        text not null default 'rehearsal' check (kind in ('rehearsal', 'concert', 'service')),
    title       text not null check (length(trim(title)) > 0),
    location    text,
    notes       text,
    weekday     smallint not null check (weekday between 1 and 7),   -- 1 = lunedi' ... 7 = domenica
    start_time  time not null,
    end_time    time not null,
    tz          text not null default 'Europe/Rome',                 -- fuso orario in cui valgono gli orari
    active      boolean not null default true,
    created_by  uuid default auth.uid() references public.profiles (id) on delete set null,
    created_at  timestamptz not null default now()
);
create index event_series_band_idx on public.event_series (band_id);

-- Occorrenze cancellate a mano: non vanno ricreate dalla creazione automatica
create table public.event_series_skips (
    series_id  uuid not null references public.event_series (id) on delete cascade,
    day        date not null,
    primary key (series_id, day)
);

alter table public.events add column series_day date;   -- giorno previsto dalla ricorrenza
alter table public.events add constraint events_series_fk
    foreign key (series_id) references public.event_series (id) on delete set null;
create unique index events_series_day_idx on public.events (series_id, series_day) where series_id is not null;

-- Cancellando una singola occorrenza non viene ricreata
create or replace function public.skip_deleted_occurrence()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if old.series_id is not null and old.series_day is not null then
        begin
            insert into public.event_series_skips (series_id, day) values (old.series_id, old.series_day)
            on conflict do nothing;
        exception when foreign_key_violation then
            null;   -- la ricorrenza e' gia' stata eliminata
        end;
    end if;
    return old;
end;
$$;
create trigger events_skip_deleted before delete on public.events
for each row execute function public.skip_deleted_occurrence();

-- Crea gli eventi mancanti. Dall'app: solo per la ricorrenza indicata (serve la gestione Eventi).
-- Dalla pianificazione (nessun utente): per tutte le ricorrenze attive. Restituisce quanti eventi ha creato.
create or replace function public.generate_series_events(p_series_id uuid default null)
returns int
language plpgsql security definer set search_path = public as $$
declare
    s record; d date; n int := 0;
    v_today date; v_first date; v_last date; v_start timestamptz; v_end timestamptz;
begin
    if auth.uid() is not null then
        if p_series_id is null then raise exception 'Indica la ricorrenza'; end if;
        if not exists (select 1 from public.event_series x where x.id = p_series_id and public.has_perm(x.band_id, 'events', 2)) then
            raise exception 'Non hai il permesso di gestire gli eventi';
        end if;
    end if;

    for s in select * from public.event_series x where x.active and (p_series_id is null or x.id = p_series_id) loop
        v_today := (now() at time zone s.tz)::date;
        v_first := date_trunc('month', v_today)::date;
        v_last := (v_first + interval '1 month' - interval '1 day')::date;
        -- ultima settimana del mese: si preparano anche le prove del mese successivo
        if v_today >= v_last - 6 then v_last := (v_first + interval '2 month' - interval '1 day')::date; end if;

        for d in select g::date from generate_series(v_today, v_last, interval '1 day') g
                 where extract(isodow from g) = s.weekday loop
            if exists (select 1 from public.events e where e.series_id = s.id and e.series_day = d)
               or exists (select 1 from public.event_series_skips k where k.series_id = s.id and k.day = d) then
                continue;
            end if;
            v_start := (d + s.start_time) at time zone s.tz;
            v_end := (d + s.end_time) at time zone s.tz;
            if v_end <= v_start then v_end := v_end + interval '1 day'; end if;
            insert into public.events (band_id, kind, title, starts_at, ends_at, location, notes, series_id, series_day, created_by)
            values (s.band_id, s.kind, s.title, v_start, v_end, s.location, s.notes, s.id, d, s.created_by);
            n := n + 1;
        end loop;
    end loop;
    return n;
end;
$$;
revoke execute on function public.generate_series_events(uuid) from public, anon;
grant execute on function public.generate_series_events(uuid) to authenticated;

-- Permessi (RLS): le ricorrenze le vede e le gestisce chi gestisce gli eventi
alter table public.event_series enable row level security;
alter table public.event_series_skips enable row level security;

create policy event_series_all on public.event_series for all to authenticated
using (public.has_perm(band_id, 'events', 2)) with check (public.has_perm(band_id, 'events', 2));

create policy event_series_skips_all on public.event_series_skips for all to authenticated
using (exists (select 1 from public.event_series x where x.id = series_id and public.has_perm(x.band_id, 'events', 2)))
with check (exists (select 1 from public.event_series x where x.id = series_id and public.has_perm(x.band_id, 'events', 2)));

grant select, insert, update, delete on public.event_series, public.event_series_skips to authenticated;

-- Pianificazione giornaliera (ogni giorno alle 03:00 UTC). Richiede l'estensione pg_cron:
-- se non e' attiva, abilitala da Database > Extensions e riesegui il blocco qui sotto.
do $$
begin
    create extension if not exists pg_cron;
    perform cron.unschedule('bandapp-ricorrenze') where exists (select 1 from cron.job where jobname = 'bandapp-ricorrenze');
    perform cron.schedule('bandapp-ricorrenze', '0 3 * * *', 'select public.generate_series_events()');
exception when others then
    raise notice 'pg_cron non disponibile (%): le prove si creano comunque quando un gestore apre le ricorrenze.', sqlerrm;
end;
$$;


-- ---------------------------------------------------------------------
-- Parte: appello
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Fase 2, passo 3: appello (presenze effettive) con QR code.
-- Da eseguire dopo 20261216000014_ricorrenze.sql.
-- Permesso "attendance" (Presenze): livello 1 = vede le presenze, livello 2 = fa l'appello
-- (segna a mano, mostra/stampa il QR code, scarica l'elenco in Excel).
-- Il QR code non e' legato a un evento: scansionandolo ogni membro conferma la presenza
-- all'evento piu' vicino. Si puo' rigenerare in qualsiasi momento (il vecchio smette di funzionare).
-- =====================================================================

create table public.band_checkin (
    band_id     uuid primary key references public.bands (id) on delete cascade,
    token       text not null unique default replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''),
    updated_at  timestamptz not null default now()
);
alter table public.band_checkin enable row level security;
-- nessuna regola per gli utenti: il codice si legge e si rigenera solo con le funzioni qui sotto

-- Il codice per il QR della banda (lo crea se manca). Solo chi gestisce le presenze.
create or replace function public.get_checkin_token(p_band_id uuid)
returns text
language plpgsql security definer set search_path = public as $$
declare v_token text;
begin
    if not public.has_perm(p_band_id, 'attendance', 2) then raise exception 'Non hai il permesso di fare l''appello'; end if;
    insert into public.band_checkin (band_id) values (p_band_id) on conflict do nothing;
    select token into v_token from public.band_checkin where band_id = p_band_id;
    return v_token;
end;
$$;

-- Nuovo codice: il QR gia' stampato o mostrato non vale piu'
create or replace function public.regenerate_checkin_token(p_band_id uuid)
returns text
language plpgsql security definer set search_path = public as $$
declare v_token text;
begin
    if not public.has_perm(p_band_id, 'attendance', 2) then raise exception 'Non hai il permesso di fare l''appello'; end if;
    insert into public.band_checkin (band_id) values (p_band_id)
    on conflict (band_id) do update
        set token = replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''), updated_at = now()
    returning token into v_token;
    return v_token;
end;
$$;

-- Presenza con QR: conferma la presenza dell'utente all'evento piu' vicino
-- (iniziato da meno di una giornata o che inizia entro 3 ore; dopo la fine ci sono 2 ore di tolleranza).
create or replace function public.check_in(p_token text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
    v_band uuid; v_member uuid; v_event public.events;
begin
    if auth.uid() is null then raise exception 'Accedi per confermare la presenza'; end if;
    select band_id into v_band from public.band_checkin where token = p_token;
    if v_band is null then raise exception 'Codice non valido o scaduto: chiedi di scansionare il codice aggiornato'; end if;
    v_member := public.my_member_id(v_band);
    if v_member is null then raise exception 'Non fai parte di questa banda'; end if;

    select e.* into v_event
    from public.events e
    join public.event_members em on em.event_id = e.id and em.member_id = v_member
    where e.band_id = v_band
      and now() >= e.starts_at - interval '3 hours'
      and now() <= e.ends_at + interval '2 hours'
    order by abs(extract(epoch from (e.starts_at - now()))) limit 1;
    if v_event.id is null then raise exception 'Nessun evento in corso o imminente a cui partecipi'; end if;

    perform set_config('app.checkin', '1', true);
    update public.event_members
       set attended = true, attended_at = coalesce(attended_at, now()), check_in = 'qr', marked_by = null
     where event_id = v_event.id and member_id = v_member;
    return jsonb_build_object('event_id', v_event.id, 'title', v_event.title, 'starts_at', v_event.starts_at,
                              'band_id', v_band);
end;
$$;

revoke execute on function public.get_checkin_token(uuid), public.regenerate_checkin_token(uuid), public.check_in(text) from public, anon;
grant execute on function public.get_checkin_token(uuid), public.regenerate_checkin_token(uuid), public.check_in(text) to authenticated;

-- Il controllo sulle modifiche ai partecipanti lascia passare la conferma con QR (impostata dalla funzione check_in)
create or replace function public.guard_event_member_update()
returns trigger language plpgsql set search_path = public as $$
begin
    if current_setting('app.checkin', true) = '1' then return new; end if;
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


-- ---------------------------------------------------------------------
-- Parte: notifiche
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Notifiche nell'app (livello 1).
-- Da eseguire dopo 20261216000015_appello.sql.
-- Quando chi gestisce gli eventi chiede di avvisare i membri (event_notices), ogni partecipante
-- dell'evento (tranne chi ha fatto la modifica) riceve una notifica che vede nell'app (campanella).
-- =====================================================================

create table public.notifications (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references public.profiles (id) on delete cascade,
    band_id     uuid not null references public.bands (id) on delete cascade,
    event_id    uuid references public.events (id) on delete cascade,
    title       text not null,
    body        text,
    created_at  timestamptz not null default now(),
    read_at     timestamptz
);
create index notifications_user_idx on public.notifications (user_id, created_at desc);

alter table public.notifications enable row level security;
create policy notifications_select on public.notifications for select to authenticated using (user_id = auth.uid());
create policy notifications_update on public.notifications for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy notifications_delete on public.notifications for delete to authenticated using (user_id = auth.uid());
grant select, update, delete on public.notifications to authenticated;

-- Un avviso richiesto da chi gestisce gli eventi diventa una notifica per ogni partecipante
create or replace function public.notify_event_members()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_event public.events; v_band text; v_when text; v_title text;
begin
    select * into v_event from public.events where id = new.event_id;
    if v_event.id is null then return new; end if;
    select name into v_band from public.bands where id = v_event.band_id;
    v_when := to_char(v_event.starts_at at time zone 'Europe/Rome', 'DD/MM/YYYY "alle" HH24:MI');
    v_title := case new.kind when 'created' then 'Nuovo evento: ' else 'Evento modificato: ' end || v_event.title;
    insert into public.notifications (user_id, band_id, event_id, title, body)
    select bm.user_id, v_event.band_id, v_event.id, v_title, v_band || ' · ' || v_when
    from public.event_members em
    join public.band_members bm on bm.id = em.member_id
    where em.event_id = v_event.id
      and bm.user_id is distinct from new.created_by;
    return new;
end;
$$;
create trigger event_notices_notify after insert on public.event_notices
for each row execute function public.notify_event_members();


-- ---------------------------------------------------------------------
-- Parte: push
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Notifiche push sul telefono (livello 2).
-- Da eseguire dopo 20261216000016_notifiche.sql.
-- Qui si salvano solo le iscrizioni dei dispositivi; l'invio lo fa la funzione
-- supabase/functions/send-push (vedi il README nella stessa cartella).
-- =====================================================================

create table public.push_subscriptions (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references public.profiles (id) on delete cascade,
    endpoint    text not null unique,
    p256dh      text not null,
    auth        text not null,
    created_at  timestamptz not null default now()
);
create index push_subscriptions_user_idx on public.push_subscriptions (user_id);

alter table public.push_subscriptions enable row level security;
create policy push_select on public.push_subscriptions for select to authenticated using (user_id = auth.uid());
create policy push_delete on public.push_subscriptions for delete to authenticated using (user_id = auth.uid());
grant select, delete on public.push_subscriptions to authenticated;
-- la funzione di invio (send-push) legge e ripulisce le iscrizioni con il ruolo service_role
grant select, delete on public.push_subscriptions to service_role;

-- Iscrive il dispositivo corrente per l'utente che ha fatto l'accesso
-- (se lo stesso dispositivo era iscritto per un altro utente, passa a quello attuale)
create or replace function public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth text)
returns void
language plpgsql security definer set search_path = public as $$
begin
    if auth.uid() is null then raise exception 'Accedi per attivare le notifiche'; end if;
    insert into public.push_subscriptions (user_id, endpoint, p256dh, auth)
    values (auth.uid(), p_endpoint, p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth;
end;
$$;
revoke execute on function public.save_push_subscription(text, text, text) from public, anon;
grant execute on function public.save_push_subscription(text, text, text) to authenticated;


-- ---------------------------------------------------------------------
-- Parte: notifiche modifiche
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Le notifiche dicono cosa e' cambiato (luogo, orario, scaletta...)
-- e le modifiche all'elenco dei partecipanti avvisano solo chi e' coinvolto
-- (aggiunti e rimossi). Si puo' rieseguire senza problemi.
-- Da eseguire dopo 20261216000017_push.sql.
-- =====================================================================

alter table public.event_notices add column if not exists changes text;
alter table public.event_notices add column if not exists audience text not null default 'all' check (audience in ('all', 'added', 'removed'));
alter table public.event_notices add column if not exists target_members uuid[];

create or replace function public.notify_event_members()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_event public.events; v_band text; v_when text; v_title text; v_body text;
begin
    select * into v_event from public.events where id = new.event_id;
    if v_event.id is null then return new; end if;
    select name into v_band from public.bands where id = v_event.band_id;
    v_when := to_char(v_event.starts_at at time zone 'Europe/Rome', 'DD/MM/YYYY "alle" HH24:MI');

    if new.audience = 'all' then
        v_title := case new.kind when 'created' then 'Nuovo evento: ' else 'Evento modificato: ' end || v_event.title;
        v_body := case when coalesce(new.changes, '') = '' then '' else 'Cambiato: ' || new.changes || ' · ' end
                  || v_band || ' · ' || v_when;
        insert into public.notifications (user_id, band_id, event_id, title, body)
        select bm.user_id, v_event.band_id, v_event.id, v_title, v_body
        from public.event_members em
        join public.band_members bm on bm.id = em.member_id
        where em.event_id = v_event.id
          and bm.user_id is distinct from new.created_by;
    else
        -- solo le persone indicate: chi e' stato aggiunto o chi e' stato tolto dai partecipanti
        v_title := case new.audience when 'added' then 'Sei stato convocato: ' else 'Non sei piu'' convocato: ' end || v_event.title;
        v_body := v_band || ' · ' || v_when;
        insert into public.notifications (user_id, band_id, event_id, title, body)
        select bm.user_id, v_event.band_id,
               case new.audience when 'added' then v_event.id else null end,   -- chi e' stato tolto non puo' piu' aprire l'evento
               v_title, v_body
        from public.band_members bm
        where bm.id = any (coalesce(new.target_members, '{}'))
          and bm.band_id = v_event.band_id
          and bm.user_id is distinct from new.created_by;
    end if;
    return new;
end;
$$;


-- ---------------------------------------------------------------------
-- Parte: brani degli eventi
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Chi e' convocato a un evento vede i brani della sua scaletta
-- (anche senza il permesso Repertorio): titolo, file e sezioni, in sola lettura.
-- Si puo' rieseguire senza problemi. Da eseguire dopo 20261216000018_notifiche_modifiche.sql.
-- =====================================================================

-- Il brano e' nella scaletta di un evento a cui partecipo (e posso leggere gli eventi)
create or replace function public.piece_in_my_event(p_piece_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
    select exists (
        select 1
        from public.event_pieces ep
        join public.event_members em on em.event_id = ep.event_id
        join public.band_members bm on bm.id = em.member_id
        join public.pieces p on p.id = ep.piece_id
        where ep.piece_id = p_piece_id
          and bm.user_id = auth.uid()
          and public.has_perm(p.band_id, 'events', 1)
    );
$$;
revoke execute on function public.piece_in_my_event(uuid) from public, anon;
grant execute on function public.piece_in_my_event(uuid) to authenticated;

drop policy if exists pieces_select on public.pieces;
create policy pieces_select on public.pieces for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(id));

drop policy if exists piece_files_select on public.piece_files;
create policy piece_files_select on public.piece_files for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(piece_id));

drop policy if exists piece_parts_select on public.piece_parts;
create policy piece_parts_select on public.piece_parts for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(piece_id));

-- percorso dei PDF: <id banda>/<id brano>/<file>.pdf
drop policy if exists scores_select on storage.objects;
create policy scores_select on storage.objects for select to authenticated
using (bucket_id = 'scores' and (
    public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 1)
    or public.piece_in_my_event(((storage.foldername(name))[2])::uuid)));


-- ---------------------------------------------------------------------
-- Parte: richieste parti
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Parte: promemoria eventi
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Promemoria automatici degli eventi (notifica nell'app + push).
-- Da eseguire dopo 20261216000020_richieste_parti.sql. Si puo' rieseguire.
-- Chi gestisce l'evento sceglie uno o piu' anticipi (2 settimane, 1 settimana, 3 giorni, 1 giorno,
-- 12, 6, 3, 1 ora). Ogni 5 minuti una funzione (pg_cron) crea la notifica per i partecipanti che non hanno
-- rifiutato; la push parte da sola perche' e' collegata all'inserimento delle notifiche.
-- =====================================================================

alter table public.events       add column if not exists reminders int[] not null default '{}';
alter table public.event_series add column if not exists reminders int[] not null default '{}';

-- Anticipi ammessi, in minuti: 2 sett., 1 sett., 3 gg, 1 gg, 12 h, 6 h, 3 h, 1 h
alter table public.events drop constraint if exists events_reminders_chk;
alter table public.events add constraint events_reminders_chk
    check (reminders <@ array[20160, 10080, 4320, 1440, 720, 360, 180, 60]);
alter table public.event_series drop constraint if exists event_series_reminders_chk;
alter table public.event_series add constraint event_series_reminders_chk
    check (reminders <@ array[20160, 10080, 4320, 1440, 720, 360, 180, 60]);

-- Promemoria gia' inviati (evita i doppioni). Solo la funzione li usa.
create table if not exists public.event_reminders_sent (
    event_id    uuid not null references public.events (id) on delete cascade,
    offset_min  int  not null,
    sent_at     timestamptz not null default now(),
    primary key (event_id, offset_min)
);
alter table public.event_reminders_sent enable row level security;

-- Se l'evento cambia orario, i promemoria si riarmano
create or replace function public.reset_event_reminders()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.starts_at is distinct from old.starts_at then
        delete from public.event_reminders_sent where event_id = new.id;
    end if;
    return new;
end;
$$;
drop trigger if exists events_reset_reminders on public.events;
create trigger events_reset_reminders after update on public.events
for each row execute function public.reset_event_reminders();

create or replace function public.reminder_label(p_min int)
returns text language sql immutable as $$
    select case p_min
        when 20160 then '2 settimane' when 10080 then '1 settimana' when 4320 then '3 giorni' when 1440 then '1 giorno'
        when 720 then '12 ore' when 360 then '6 ore' when 180 then '3 ore' when 60 then '1 ora'
        else p_min || ' minuti' end;
$$;

-- Invia i promemoria scaduti. Un promemoria in ritardo di oltre 30 minuti (evento creato a ridosso,
-- o servizio fermo) non si manda: si segna come gia' trattato.
create or replace function public.send_due_reminders()
returns int
language plpgsql security definer set search_path = public as $$
declare
    r record; v_band text; v_when text; n int := 0; v_due timestamptz;
begin
    for r in
        select e.*, o as offset_min
        from public.events e, unnest(e.reminders) o
        where e.starts_at > now()
          and e.starts_at - make_interval(mins => o) <= now()
          and not exists (select 1 from public.event_reminders_sent s where s.event_id = e.id and s.offset_min = o)
    loop
        insert into public.event_reminders_sent (event_id, offset_min) values (r.id, r.offset_min) on conflict do nothing;
        v_due := r.starts_at - make_interval(mins => r.offset_min);
        if now() - v_due > interval '30 minutes' then continue; end if;

        select name into v_band from public.bands where id = r.band_id;
        v_when := to_char(r.starts_at at time zone 'Europe/Rome', 'DD/MM/YYYY "alle" HH24:MI');
        insert into public.notifications (user_id, band_id, event_id, title, body)
        select bm.user_id, r.band_id, r.id,
               'Promemoria: ' || r.title,
               'Tra ' || public.reminder_label(r.offset_min) || ' · ' || v_band || ' · ' || v_when
                   || coalesce(' · ' || nullif(trim(r.location), ''), '')
        from public.event_members em
        join public.band_members bm on bm.id = em.member_id
        where em.event_id = r.id and em.response <> 'declined' and bm.user_id is not null;
        n := n + 1;
    end loop;
    return n;
end;
$$;
revoke execute on function public.send_due_reminders() from public, anon, authenticated;

-- Le prove ricorrenti ereditano i promemoria della ricorrenza
create or replace function public.generate_series_events(p_series_id uuid default null)
returns int
language plpgsql security definer set search_path = public as $$
declare
    s record; d date; n int := 0;
    v_today date; v_first date; v_last date; v_start timestamptz; v_end timestamptz;
begin
    if auth.uid() is not null then
        if p_series_id is null then raise exception 'Indica la ricorrenza'; end if;
        if not exists (select 1 from public.event_series x where x.id = p_series_id and public.has_perm(x.band_id, 'events', 2)) then
            raise exception 'Non hai il permesso di gestire gli eventi';
        end if;
    end if;

    for s in select * from public.event_series x where x.active and (p_series_id is null or x.id = p_series_id) loop
        v_today := (now() at time zone s.tz)::date;
        v_first := date_trunc('month', v_today)::date;
        v_last := (v_first + interval '1 month' - interval '1 day')::date;
        if v_today >= v_last - 6 then v_last := (v_first + interval '2 month' - interval '1 day')::date; end if;

        for d in select g::date from generate_series(v_today, v_last, interval '1 day') g
                 where extract(isodow from g) = s.weekday loop
            if exists (select 1 from public.events e where e.series_id = s.id and e.series_day = d)
               or exists (select 1 from public.event_series_skips k where k.series_id = s.id and k.day = d) then
                continue;
            end if;
            v_start := (d + s.start_time) at time zone s.tz;
            v_end := (d + s.end_time) at time zone s.tz;
            if v_end <= v_start then v_end := v_end + interval '1 day'; end if;
            insert into public.events (band_id, kind, title, starts_at, ends_at, location, notes, series_id, series_day, created_by, reminders)
            values (s.band_id, s.kind, s.title, v_start, v_end, s.location, s.notes, s.id, d, s.created_by, s.reminders);
            n := n + 1;
        end loop;
    end loop;
    return n;
end;
$$;
revoke execute on function public.generate_series_events(uuid) from public, anon;
grant execute on function public.generate_series_events(uuid) to authenticated;

-- Pianificazione ogni 5 minuti (pg_cron)
do $$
begin
    create extension if not exists pg_cron;
    perform cron.unschedule('bandapp-promemoria') where exists (select 1 from cron.job where jobname = 'bandapp-promemoria');
    perform cron.schedule('bandapp-promemoria', '*/5 * * * *', 'select public.send_due_reminders()');
exception when others then
    raise notice 'pg_cron non disponibile (%): i promemoria non partiranno finche'' non e'' attivo.', sqlerrm;
end;
$$;


-- ---------------------------------------------------------------------
-- Parte: blocco visibilita
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Blocco a livello di database della visibilita'.
-- Da eseguire dopo 20261216000021_promemoria_eventi.sql. Si puo' rieseguire.
--  1) Chi e' convocato a un evento (membro o rinforzo senza gestione eventi) vede solo la propria riga di
--     partecipazione, non quelle degli altri.
--  2) Chi non gestisce il repertorio vede, nelle parti di un brano, solo quelle dei propri strumenti.
-- Nota: il file PDF del brano contiene tutte le parti e resta scaricabile da chi vede il brano
-- (l'app ne estrae le pagine del proprio strumento): non si puo' limitare per pagina nello Storage.
-- =====================================================================

drop policy if exists event_members_select on public.event_members;
create policy event_members_select on public.event_members for select to authenticated
using (public.has_perm(band_id, 'events', 2)
       or public.has_perm(band_id, 'attendance', 2)
       or member_id = public.my_member_id(band_id));

-- Uno dei miei strumenti nella banda
create or replace function public.is_my_instrument(p_instrument_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.member_instruments mi
                   join public.band_members m on m.id = mi.member_id
                   where mi.instrument_id = p_instrument_id and m.user_id = auth.uid());
$$;

drop policy if exists piece_parts_select on public.piece_parts;
create policy piece_parts_select on public.piece_parts for select to authenticated
using (public.has_perm(band_id, 'repertoire', 2)
       or ((public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(piece_id))
           and public.is_my_instrument(instrument_id)));
