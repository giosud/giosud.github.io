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
