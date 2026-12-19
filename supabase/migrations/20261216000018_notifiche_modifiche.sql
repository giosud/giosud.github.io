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
