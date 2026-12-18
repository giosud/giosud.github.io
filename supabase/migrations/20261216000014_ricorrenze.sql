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
