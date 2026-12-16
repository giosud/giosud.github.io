-- =====================================================================
-- BandApp - Strumenti bloccati, icone, parti (1, 2, 3...) e info invito
-- Da eseguire nell'editor SQL di Supabase dopo i due script precedenti.
-- =====================================================================

-- Se attivo, solo l'amministratore imposta gli strumenti dei membri
alter table public.bands
    add column lock_member_instruments boolean not null default false;

-- Icona e numero di parti (es. Clarinetto con 3 parti: 1, 2, 3)
alter table public.instruments
    add column icon  text,
    add column parts smallint not null default 1 check (parts between 1 and 9);

-- Parte suonata dal membro per quello strumento (null = non indicata)
alter table public.member_instruments
    add column part smallint check (part between 1 and 9);

-- Icone e parti predefinite per gli strumenti gia' creati
update public.instruments set icon = case name
    when 'Ottavino'           then 'ottavino'
    when 'Flauto'             then 'flauto'
    when 'Oboe'               then 'oboe'
    when 'Fagotto'            then 'fagotto'
    when 'Clarinetto piccolo' then 'clarinetto'
    when 'Clarinetto'         then 'clarinetto'
    when 'Clarinetto basso'   then 'clarinetto-basso'
    when 'Sax soprano'        then 'sax-soprano'
    when 'Sax contralto'      then 'sax'
    when 'Sax tenore'         then 'sax'
    when 'Sax baritono'       then 'sax'
    when 'Corno'              then 'corno'
    when 'Tromba'             then 'tromba'
    when 'Flicorno soprano'   then 'flicorno'
    when 'Flicorno tenore'    then 'euphonium'
    when 'Flicorno baritono'  then 'euphonium'
    when 'Trombone'           then 'trombone'
    when 'Euphonium'          then 'euphonium'
    when 'Basso tuba'         then 'tuba'
    when 'Contrabbasso'       then 'contrabbasso'
    when 'Timpani'            then 'timpani'
    when 'Percussioni'        then 'tamburo'
    when 'Glockenspiel'       then 'glockenspiel'
    else 'generico' end
where icon is null;

update public.instruments set parts = case name
    when 'Flauto'           then 2
    when 'Clarinetto'       then 3
    when 'Sax contralto'    then 2
    when 'Corno'            then 2
    when 'Tromba'           then 3
    when 'Flicorno soprano' then 2
    when 'Trombone'         then 3
    else 1 end;

-- Le nuove bande ricevono gia' icone e parti
create or replace function public.set_instrument_defaults()
returns trigger
language plpgsql
set search_path = public
as $$
begin
    if new.icon is null then
        new.icon := case new.name
            when 'Ottavino' then 'ottavino' when 'Flauto' then 'flauto' when 'Oboe' then 'oboe'
            when 'Fagotto' then 'fagotto' when 'Clarinetto piccolo' then 'clarinetto' when 'Clarinetto' then 'clarinetto'
            when 'Clarinetto basso' then 'clarinetto-basso' when 'Sax soprano' then 'sax-soprano'
            when 'Sax contralto' then 'sax' when 'Sax tenore' then 'sax' when 'Sax baritono' then 'sax'
            when 'Corno' then 'corno' when 'Tromba' then 'tromba' when 'Flicorno soprano' then 'flicorno'
            when 'Flicorno tenore' then 'euphonium' when 'Flicorno baritono' then 'euphonium'
            when 'Trombone' then 'trombone' when 'Euphonium' then 'euphonium' when 'Basso tuba' then 'tuba'
            when 'Contrabbasso' then 'contrabbasso' when 'Timpani' then 'timpani' when 'Percussioni' then 'tamburo'
            when 'Glockenspiel' then 'glockenspiel' else 'generico' end;
    end if;
    if tg_op = 'INSERT' and new.parts = 1 then
        new.parts := case new.name
            when 'Flauto' then 2 when 'Clarinetto' then 3 when 'Sax contralto' then 2 when 'Corno' then 2
            when 'Tromba' then 3 when 'Flicorno soprano' then 2 when 'Trombone' then 3 else 1 end;
    end if;
    return new;
end;
$$;

create trigger instruments_defaults
    before insert on public.instruments
    for each row execute function public.set_instrument_defaults();

-- Se uno strumento ha meno parti di prima, la parte del membro oltre il limite si azzera
create or replace function public.clamp_member_parts()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    if new.parts < old.parts then
        update public.member_instruments set part = null
         where instrument_id = new.id and part > new.parts;
    end if;
    return new;
end;
$$;

create trigger instruments_clamp_parts
    after update of parts on public.instruments
    for each row execute function public.clamp_member_parts();

-- Impostare gli strumenti di un membro: p_items = [{"instrument_id": "...", "part": 2}, ...]
drop function if exists public.set_member_instruments(uuid, uuid[], uuid);

create or replace function public.set_member_instruments(p_member_id uuid, p_items jsonb, p_primary_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_m      public.band_members%rowtype;
    v_locked boolean;
begin
    select * into v_m from public.band_members where id = p_member_id;
    if not found then
        raise exception 'Membro non trovato';
    end if;

    select lock_member_instruments into v_locked from public.bands where id = v_m.band_id;

    if not public.is_band_admin(v_m.band_id) then
        if v_locked then
            raise exception 'In questa banda solo l''amministratore puo'' impostare gli strumenti';
        end if;
        if v_m.user_id <> auth.uid() and not public.has_perm(v_m.band_id, 'members', 2) then
            raise exception 'Permesso negato';
        end if;
    end if;

    drop table if exists _items;
    create temp table _items on commit drop as
    select distinct on (instrument_id) instrument_id, part
    from jsonb_to_recordset(coalesce(p_items, '[]'::jsonb)) as x(instrument_id uuid, part smallint);

    if exists (select 1 from _items x
               where not exists (select 1 from public.instruments i
                                 where i.id = x.instrument_id and i.band_id = v_m.band_id)) then
        raise exception 'Strumento non appartenente alla banda';
    end if;
    if exists (select 1 from _items x join public.instruments i on i.id = x.instrument_id
               where x.part is not null and x.part > i.parts) then
        raise exception 'Parte non prevista per lo strumento';
    end if;
    if p_primary_id is not null and not exists (select 1 from _items where instrument_id = p_primary_id) then
        raise exception 'Lo strumento principale deve essere tra quelli selezionati';
    end if;

    delete from public.member_instruments where member_id = p_member_id;
    insert into public.member_instruments (member_id, instrument_id, is_primary, part)
    select p_member_id, x.instrument_id, x.instrument_id = p_primary_id, x.part
    from _items x;
end;
$$;

revoke execute on function public.set_member_instruments(uuid, jsonb, uuid) from public, anon;
grant execute on function public.set_member_instruments(uuid, jsonb, uuid) to authenticated;

-- Nome dello strumento con la parte, es. "Clarinetto 2"
create or replace function public.instrument_label(p_name text, p_part smallint)
returns text
language sql immutable
as $$
    select case when p_part is null then p_name else p_name || ' ' || p_part end;
$$;

create or replace view public.band_member_details with (security_invoker = true) as
select m.id, m.band_id, m.user_id, m.role, m.section, m.joined_at,
       p.full_name, p.phone,
       (select public.instrument_label(i.name, mi.part) from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_instrument,
       (select string_agg(public.instrument_label(i.name, mi.part), ', ' order by i.sort_order, mi.part)
          from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id) as instruments,
       (select i.icon from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_icon
from public.band_members m
join public.profiles p on p.id = m.user_id;

grant select on public.band_member_details to authenticated;

-- Nome della banda a partire dal codice invito (mostrato nella pagina dell'invito, anche prima del login)
create or replace function public.invite_info(p_code text)
returns table (band_name text, role public.band_role)
language sql stable security definer set search_path = public
as $$
    select b.name,
           case when c.member_code = upper(trim(p_code)) then 'member'::public.band_role
                else 'reinforcement'::public.band_role end
    from public.band_codes c
    join public.bands b on b.id = c.band_id
    where c.member_code = upper(trim(p_code)) or c.reinforcement_code = upper(trim(p_code));
$$;

revoke execute on function public.invite_info(text) from public;
grant execute on function public.invite_info(text) to anon, authenticated;

-- Il blocco degli strumenti lo cambia solo l'amministratore
create or replace function public.protect_instrument_lock()
returns trigger
language plpgsql
set search_path = public
as $$
begin
    if new.lock_member_instruments is distinct from old.lock_member_instruments
       and not public.is_band_admin(new.id) then
        raise exception 'Solo l''amministratore puo'' cambiare questa impostazione';
    end if;
    return new;
end;
$$;

create trigger bands_protect_instrument_lock
    before update on public.bands
    for each row execute function public.protect_instrument_lock();
