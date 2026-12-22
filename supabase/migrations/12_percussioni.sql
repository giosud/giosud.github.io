-- =====================================================================
-- diAPPason - Percussioni raggruppate (22 dicembre 2026)
-- Opzione della singola banda: i membri scelgono una sola voce, "Percussioni",
-- invece dei singoli strumenti (timpani, rullante, piatti...).
-- Da eseguire dopo 11_cancellazione_account.sql. Si puo' rieseguire senza danni.
--
-- Le pagine degli spartiti restano SEMPRE associate alla singola percussione:
-- accendere o spegnere l'opzione non le modifica. Cambiano solo la scelta dei membri
-- e la regola "chi suona le percussioni vede le parti di tutta la famiglia".
-- Allo spegnimento chi ha solo "Percussioni" riceve tutte le percussioni della banda;
-- chi aveva gia' scelto singole percussioni ritrova le sue.
-- =====================================================================

alter table public.bands add column if not exists group_percussion boolean not null default false;

-- La voce unica "Percussioni" e' una riga di instruments, creata alla prima accensione
alter table public.instruments add column if not exists is_group boolean not null default false;
create unique index if not exists instruments_one_group on public.instruments (band_id) where is_group;

-- Il nome resta unico tra gli strumenti veri: la voce unica puo' chiamarsi come uno strumento gia' presente
alter table public.instruments drop constraint if exists instruments_band_id_name_key;
create unique index if not exists instruments_band_name_uniq on public.instruments (band_id, name) where not is_group;

-- La voce unica non si elimina a mano (sparisce solo con la banda)
create or replace function public.protect_group_instrument()
returns trigger language plpgsql set search_path = public as $$
begin
    if old.is_group and exists (select 1 from public.bands b where b.id = old.band_id) then
        raise exception 'La voce "Percussioni" non si puo'' eliminare';
    end if;
    return old;
end;
$$;
drop trigger if exists instruments_protect_group on public.instruments;
create trigger instruments_protect_group before delete on public.instruments
for each row execute function public.protect_group_instrument();

-- ---------------------------------------------------------------------
-- Da "Percussioni" a tutte le singole percussioni, per un membro che non ne ha nessuna indicata
-- ---------------------------------------------------------------------
create or replace function public.expand_percussion(p_member_id uuid)
returns void
language plpgsql security definer set search_path = public as $$
declare v_band uuid; v_primary boolean;
begin
    select i.band_id, mi.is_primary into v_band, v_primary
    from public.member_instruments mi join public.instruments i on i.id = mi.instrument_id
    where mi.member_id = p_member_id and i.is_group;
    if not found then return; end if;

    -- nessuna percussione nella banda: non c'e' nulla da assegnare
    if not exists (select 1 from public.instruments where band_id = v_band and family = 'percussioni' and not is_group) then return; end if;

    delete from public.member_instruments mi using public.instruments i
    where i.id = mi.instrument_id and i.is_group and mi.member_id = p_member_id;

    if not exists (select 1 from public.member_instruments mi join public.instruments i on i.id = mi.instrument_id
                   where mi.member_id = p_member_id and i.family = 'percussioni') then
        insert into public.member_instruments (member_id, instrument_id)
        select p_member_id, i.id from public.instruments i
        where i.band_id = v_band and i.family = 'percussioni' and not i.is_group;
    end if;

    -- se lo strumento principale era "Percussioni" lo diventa una delle percussioni, di preferenza quella generica
    if v_primary then
        update public.member_instruments set is_primary = true
        where member_id = p_member_id and instrument_id = (
            select i.id from public.member_instruments mi join public.instruments i on i.id = mi.instrument_id
            where mi.member_id = p_member_id and i.family = 'percussioni'
            order by (i.name ilike 'percussioni%') desc, i.name limit 1);
    end if;
end;
$$;
revoke execute on function public.expand_percussion(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Accendere e spegnere l'opzione (solo l'amministratore)
-- ---------------------------------------------------------------------
create or replace function public.protect_group_percussion()
returns trigger language plpgsql set search_path = public as $$
begin
    if new.group_percussion is distinct from old.group_percussion
       and coalesce(current_setting('bandapp.group_percussion', true), '') <> 'si' then
        raise exception 'Questa impostazione si cambia dalla pagina Strumenti';
    end if;
    return new;
end;
$$;
drop trigger if exists bands_protect_group_percussion on public.bands;
create trigger bands_protect_group_percussion before update on public.bands
for each row execute function public.protect_group_percussion();

create or replace function public.set_group_percussion(p_band_id uuid, p_on boolean)
returns void
language plpgsql security definer set search_path = public as $$
declare r record;
begin
    if not public.is_band_admin(p_band_id) then
        raise exception 'Solo l''amministratore puo'' cambiare questa impostazione';
    end if;

    if p_on then
        insert into public.instruments (band_id, name, family, icon, is_group)
        select p_band_id, 'Percussioni', 'percussioni', 'tamburo', true
        where not exists (select 1 from public.instruments where band_id = p_band_id and is_group);
    end if;

    perform set_config('bandapp.group_percussion', 'si', true);
    update public.bands set group_percussion = p_on where id = p_band_id;
    perform set_config('bandapp.group_percussion', '', true);

    if not p_on then
        for r in select mi.member_id from public.member_instruments mi join public.instruments i on i.id = mi.instrument_id
                 where i.band_id = p_band_id and i.is_group loop
            perform public.expand_percussion(r.member_id);
        end loop;
    end if;
end;
$$;
revoke execute on function public.set_group_percussion(uuid, boolean) from public, anon;
grant execute on function public.set_group_percussion(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------------
-- Scelta degli strumenti: "Percussioni" non cancella le singole percussioni gia' indicate
-- ---------------------------------------------------------------------
create or replace function public.set_member_instruments(p_member_id uuid, p_items jsonb, p_primary_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_m       public.band_members%rowtype;
    v_locked  boolean;
    v_grouped boolean;
    v_group   uuid;
    v_primary uuid := p_primary_id;
begin
    select * into v_m from public.band_members where id = p_member_id;
    if not found then
        raise exception 'Membro non trovato';
    end if;

    select lock_member_instruments, group_percussion into v_locked, v_grouped from public.bands where id = v_m.band_id;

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

    -- "Percussioni" scelto da chi aveva gia' singole percussioni: si tengono quelle (tornano utili se l'opzione si spegne)
    select x.instrument_id into v_group from _items x join public.instruments i on i.id = x.instrument_id where i.is_group;
    if v_group is not null then
        insert into _items (instrument_id, part)
        select mi.instrument_id, mi.part from public.member_instruments mi join public.instruments i on i.id = mi.instrument_id
        where mi.member_id = p_member_id and i.family = 'percussioni' and not i.is_group
          and not exists (select 1 from _items x where x.instrument_id = mi.instrument_id);
        if exists (select 1 from _items x join public.instruments i on i.id = x.instrument_id where i.family = 'percussioni' and not i.is_group) then
            if v_primary = v_group then
                select i.id into v_primary
                from _items x join public.instruments i on i.id = x.instrument_id
                left join public.member_instruments mi on mi.member_id = p_member_id and mi.instrument_id = i.id
                where i.family = 'percussioni' and not i.is_group
                order by coalesce(mi.is_primary, false) desc, (i.name ilike 'percussioni%') desc, i.name limit 1;
            end if;
            delete from _items where instrument_id = v_group;
        end if;
    end if;

    delete from public.member_instruments where member_id = p_member_id;
    insert into public.member_instruments (member_id, instrument_id, is_primary, part)
    select p_member_id, x.instrument_id, x.instrument_id is not distinct from v_primary, x.part
    from _items x;

    -- opzione spenta mentre l'app mostrava ancora la voce unica
    if v_group is not null and not v_grouped then
        perform public.expand_percussion(p_member_id);
    end if;
end;
$$;

-- ---------------------------------------------------------------------
-- Visibilita': con l'opzione accesa chi suona una percussione (o "Percussioni") vede tutta la famiglia
-- (usata dalle regole di piece_parts e dai messaggi "nuova parte" della bacheca)
-- ---------------------------------------------------------------------
create or replace function public.is_my_instrument(p_instrument_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.member_instruments mi
                   join public.band_members m on m.id = mi.member_id
                   where mi.instrument_id = p_instrument_id and m.user_id = auth.uid())
        or exists (select 1 from public.instruments target
                   join public.bands b on b.id = target.band_id and b.group_percussion
                   join public.band_members m on m.band_id = b.id and m.user_id = auth.uid()
                   join public.member_instruments mi on mi.member_id = m.id
                   join public.instruments mine on mine.id = mi.instrument_id and mine.family = 'percussioni'
                   where target.id = p_instrument_id and target.family = 'percussioni');
$$;

-- ---------------------------------------------------------------------
-- Richieste di parti: si puo' chiedere "Percussioni", e basta una percussione qualsiasi per chiuderla
-- ---------------------------------------------------------------------
create or replace function public.part_request_before_insert()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_band uuid;
begin
    select band_id into v_band from public.pieces where id = new.piece_id;
    if v_band is null then raise exception 'Brano non trovato'; end if;
    new.band_id := v_band;
    new.member_id := public.my_member_id(v_band);
    if new.member_id is null then raise exception 'Non fai parte di questa banda'; end if;
    if not exists (select 1 from public.instruments i where i.id = new.instrument_id and i.band_id = v_band)
       or not public.is_my_instrument(new.instrument_id) then
        raise exception 'Puoi richiedere solo le parti dei tuoi strumenti';
    end if;
    new.status := 'open'; new.resolved_at := null; new.resolved_by := null;
    return new;
end;
$$;

create or replace function public.part_added_close_requests()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.file_id is not null and new.page_from is not null then
        update public.part_requests r set status = 'done'
        where r.piece_id = new.piece_id and r.status = 'open'
          and (r.instrument_id = new.instrument_id
               or (exists (select 1 from public.instruments g where g.id = r.instrument_id and g.is_group)
                   and exists (select 1 from public.instruments i where i.id = new.instrument_id and i.family = 'percussioni')));
    end if;
    return new;
end;
$$;

-- ---------------------------------------------------------------------
-- Bacheca: con l'opzione accesa un solo messaggio per tutte le percussioni del brano
-- ---------------------------------------------------------------------
create or replace function public.board_on_part()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_grouped boolean;
begin
    if new.file_id is null or new.page_from is null then return new; end if;
    select b.group_percussion and i.family = 'percussioni' into v_grouped
    from public.instruments i join public.bands b on b.id = i.band_id where i.id = new.instrument_id;
    if exists (select 1 from public.board_posts p join public.instruments i on i.id = p.instrument_id
               where p.band_id = new.band_id and p.kind = 'part_added' and p.piece_id = new.piece_id
                 and (p.instrument_id = new.instrument_id or (v_grouped and i.family = 'percussioni'))
                 and p.created_at > now() - interval '10 minutes') then
        return new;
    end if;
    insert into public.board_posts (band_id, kind, title, body, piece_id, instrument_id, audience)
    select new.band_id, 'part_added', pc.title,
           case when v_grouped then 'Caricate le parti di percussioni.' else 'Caricata la parte di ' || i.name || '.' end,
           new.piece_id, new.instrument_id, 'members'
    from public.pieces pc, public.instruments i
    where pc.id = new.piece_id and i.id = new.instrument_id;
    return new;
end;
$$;

-- ---------------------------------------------------------------------
-- Elenco dei membri: con l'opzione accesa le percussioni compaiono come una voce sola
-- ---------------------------------------------------------------------
create or replace view public.band_member_details with (security_invoker = true) as
select m.id, m.band_id, m.user_id, m.role, m.section, m.joined_at,
       p.full_name, p.phone,
       (select case when b.group_percussion and i.family = 'percussioni' then 'Percussioni'
                    else public.instrument_label(i.name, mi.part) end
          from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_instrument,
       (select string_agg(x.label, ', ' order by x.fam, x.base, x.num, x.part)
          from (select distinct public.instrument_family_rank(i.family) as fam,
                       case when g.on_ then 'Percussioni' else public.instrument_label(i.name, mi.part) end as label,
                       case when g.on_ then '' else lower(regexp_replace(i.name, '\s*\d+$', '')) end as base,
                       case when g.on_ then 0 else coalesce(substring(i.name from '(\d+)$')::int, 0) end as num,
                       case when g.on_ then null else mi.part end as part
                  from public.member_instruments mi
                  join public.instruments i on i.id = mi.instrument_id
                  cross join lateral (select b.group_percussion and i.family = 'percussioni' as on_) g
                 where mi.member_id = m.id) x) as instruments,
       (select case when b.group_percussion and i.family = 'percussioni' then 'tamburo' else i.icon end
          from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_icon,
       p.avatar_url
from public.band_members m
join public.bands b on b.id = m.band_id
join public.profiles p on p.id = m.user_id;

grant select on public.band_member_details to authenticated;
