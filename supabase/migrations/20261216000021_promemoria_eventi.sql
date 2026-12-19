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
