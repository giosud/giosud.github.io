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
