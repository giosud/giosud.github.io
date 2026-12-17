-- Permessi allineati alle funzioni dell'app:
--  * nuova funzionalita' "Strumenti" (gestione degli strumenti della banda), per default solo l'amministratore
--  * "Scheda banda" diventa "Informazioni" (cambia solo il nome mostrato, la chiave resta "band")
--  * la prima scelta degli strumenti all'ingresso in banda non dipende dal blocco "solo l'amministratore"

alter table public.profile_permissions drop constraint if exists profile_permissions_feature_check;
alter table public.profile_permissions add constraint profile_permissions_feature_check
    check (feature in ('band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire'));

alter table public.member_permissions drop constraint if exists member_permissions_feature_check;
alter table public.member_permissions add constraint member_permissions_feature_check
    check (feature in ('band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire'));

-- Banda esistenti: chi gestiva gli strumenti tramite "Informazioni" continua a farlo (poi l'amministratore puo' cambiarlo);
-- i profili predefiniti di membri e rinforzi leggono soltanto
insert into public.profile_permissions (profile_id, feature, level)
select p.id, 'instruments',
       case when p.default_for_role is not null then 1 else coalesce(pp.level, 1) end
from public.permission_profiles p
left join public.profile_permissions pp on pp.profile_id = p.id and pp.feature = 'band'
on conflict (profile_id, feature) do nothing;

insert into public.member_permissions (member_id, feature, level)
select member_id, 'instruments', level
from public.member_permissions
where feature = 'band'
on conflict (member_id, feature) do nothing;

create or replace function public.my_permissions(p_band_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(public.my_member_id(p_band_id), f.feature)
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire']) as f(feature)
    where public.is_band_member(p_band_id);
$$;

create or replace function public.member_effective_permissions(p_member_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(p_member_id, f.feature)
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire']) as f(feature)
    where exists (select 1 from public.band_members m
                  where m.id = p_member_id
                    and (m.user_id = auth.uid() or public.is_band_admin(m.band_id)));
$$;

-- Gli strumenti della banda li gestisce chi ha il permesso "Strumenti"
drop policy if exists instruments_write on public.instruments;
create policy instruments_write on public.instruments for all to authenticated
using (public.has_perm(band_id, 'instruments', 2)) with check (public.has_perm(band_id, 'instruments', 2));

create or replace function public.reorder_instruments(p_band_id uuid, p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.has_perm(p_band_id, 'instruments', 2) then
        raise exception 'Permesso negato';
    end if;
    update public.instruments i
       set sort_order = x.pos * 10
      from unnest(p_ids) with ordinality as x(id, pos)
     where i.id = x.id and i.band_id = p_band_id;
end;
$$;

-- Nuove bande: membri e rinforzi leggono gli strumenti, non li gestiscono
create or replace function public.handle_new_band()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_member  uuid;
    v_rinf    uuid;
begin
    insert into public.band_members (band_id, user_id, role)
    values (new.id, new.created_by, 'admin');

    insert into public.band_codes (band_id) values (new.id);

    insert into public.instruments (band_id, name, family, aliases, icon, parts, sort_order)
    select new.id,
           case when c.parts > 1 then c.name || ' ' || k else c.name end,
           c.family, c.aliases, c.icon, 1,
           (row_number() over (order by c.sort_order, k)) * 10
    from public.instrument_catalog c
    cross join lateral generate_series(1, c.parts) as k
    where c.is_default;

    insert into public.permission_profiles (band_id, name, description, default_for_role)
    values (new.id, 'Membro', 'Profilo predefinito dei membri', 'member')
    returning id into v_member;

    insert into public.permission_profiles (band_id, name, description, default_for_role)
    values (new.id, 'Rinforzo', 'Profilo predefinito dei rinforzi', 'reinforcement')
    returning id into v_rinf;

    insert into public.profile_permissions (profile_id, feature, level)
    select v_member, f, 1
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire']) as f;

    insert into public.profile_permissions (profile_id, feature, level)
    values (v_rinf, 'band', 1), (v_rinf, 'instruments', 1), (v_rinf, 'events', 1), (v_rinf, 'repertoire', 1);

    return new;
end;
$$;

-- Impostare gli strumenti di un membro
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
        -- la prima scelta dei propri strumenti (all'ingresso nella banda) non dipende dal blocco
        if v_locked and not (v_m.user_id = auth.uid()
                             and not exists (select 1 from public.member_instruments where member_id = p_member_id)) then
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
