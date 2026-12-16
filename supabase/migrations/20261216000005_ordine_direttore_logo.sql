-- =====================================================================
-- BandApp - Strumenti in un unico elenco ordinato, parti come voci separate
-- (es. Flauto 1, Flauto 2), direttore e logo della banda.
-- Da eseguire nell'editor SQL di Supabase dopo i quattro script precedenti.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Direttore nel catalogo, con l'icona della bacchetta
-- ---------------------------------------------------------------------
insert into public.instrument_catalog (name, family, aliases, icon, parts, sort_order, is_default)
values ('Direttore', 'altro', array['Dir.', 'Direttore musicale', 'Maestro', 'Conductor'], 'bacchetta', 1, 1, true)
on conflict (name) do nothing;

-- Nomi italiani piu' comuni come nomi alternativi
update public.instrument_catalog set aliases = aliases || array['Sassofono', 'Sassofono contralto'] where name = 'Sax contralto';
update public.instrument_catalog set aliases = aliases || array['Sassofono soprano'] where name = 'Sax soprano';
update public.instrument_catalog set aliases = aliases || array['Sassofono tenore'] where name = 'Sax tenore';
update public.instrument_catalog set aliases = aliases || array['Sassofono baritono'] where name = 'Sax baritono';
update public.instrument_catalog set aliases = aliases || array['Sassofono basso'] where name = 'Sax basso';

-- ---------------------------------------------------------------------
-- Le parti diventano strumenti separati: "Clarinetto" con 3 parti
-- diventa "Clarinetto 1", "Clarinetto 2", "Clarinetto 3".
-- I membri che avevano indicato una parte passano allo strumento corrispondente.
-- ---------------------------------------------------------------------
do $$
declare
    r  record;
    k  int;
    v_new uuid;
begin
    for r in select * from public.instruments where parts > 1 loop
        for k in 2 .. r.parts loop
            insert into public.instruments (band_id, name, family, aliases, icon, parts, sort_order)
            values (r.band_id, r.name || ' ' || k, r.family, r.aliases, r.icon, 1, r.sort_order)
            on conflict (band_id, name) do nothing
            returning id into v_new;

            if v_new is not null then
                update public.member_instruments
                   set instrument_id = v_new, part = null
                 where instrument_id = r.id and part = k
                   and not exists (select 1 from public.member_instruments x
                                    where x.member_id = member_instruments.member_id and x.instrument_id = v_new);
            end if;
        end loop;
        update public.instruments set name = r.name || ' 1', parts = 1 where id = r.id
            and not exists (select 1 from public.instruments x where x.band_id = r.band_id and x.name = r.name || ' 1');
    end loop;
    update public.member_instruments set part = null where part is not null;
    update public.instruments set parts = 1 where parts <> 1;
end;
$$;

-- Riassegna un ordine progressivo (10, 20, 30...) rispettando quello attuale
with ordered as (
    select id, row_number() over (partition by band_id order by sort_order, name) * 10 as pos
    from public.instruments
)
update public.instruments i set sort_order = o.pos from ordered o where o.id = i.id;

-- ---------------------------------------------------------------------
-- Valori dal catalogo anche per i nomi numerati ("Flauto 2" -> Flauto)
-- ---------------------------------------------------------------------
create or replace function public.set_instrument_defaults()
returns trigger
language plpgsql
set search_path = public
as $$
declare
    c public.instrument_catalog%rowtype;
begin
    -- "Flauto 2", "Clarinetto solista", "Eufonio 1" -> voce del catalogo (nome o nome alternativo)
    select c0.* into c
    from public.instrument_catalog c0
    cross join lateral unnest(array[c0.name] || c0.aliases) as a(n)
    where lower(new.name) = lower(a.n) or lower(new.name) like lower(a.n) || ' %'
    order by (lower(new.name) = lower(a.n)) desc, length(a.n) desc, c0.sort_order
    limit 1;

    if found then
        if tg_op = 'INSERT' then
            if new.family = 'altro' then new.family := c.family; end if;
            if coalesce(array_length(new.aliases, 1), 0) = 0 then new.aliases := c.aliases; end if;
        end if;
        if new.icon is null then new.icon := c.icon; end if;
    elsif new.icon is null then
        new.icon := 'generico';
    end if;

    -- Uno strumento nuovo senza posizione va in fondo all'elenco
    if tg_op = 'INSERT' and new.sort_order = 0 then
        select coalesce(max(sort_order), 0) + 10 into new.sort_order
        from public.instruments where band_id = new.band_id;
    end if;
    new.parts := 1;
    return new;
end;
$$;

-- Nuove bande: strumenti predefiniti del catalogo, con le parti numerate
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
    from unnest(array['band', 'members', 'events', 'attendance', 'board', 'repertoire']) as f;

    insert into public.profile_permissions (profile_id, feature, level)
    values (v_rinf, 'band', 1), (v_rinf, 'events', 1), (v_rinf, 'repertoire', 1);

    return new;
end;
$$;

-- ---------------------------------------------------------------------
-- RPC: salvare il nuovo ordine degli strumenti dopo il trascinamento
-- ---------------------------------------------------------------------
create or replace function public.reorder_instruments(p_band_id uuid, p_ids uuid[])
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.has_perm(p_band_id, 'band', 2) then
        raise exception 'Permesso negato';
    end if;
    update public.instruments i
       set sort_order = x.pos * 10
      from unnest(p_ids) with ordinality as x(id, pos)
     where i.id = x.id and i.band_id = p_band_id;
end;
$$;

revoke execute on function public.reorder_instruments(uuid, uuid[]) from public, anon;
grant execute on function public.reorder_instruments(uuid, uuid[]) to authenticated;

-- ---------------------------------------------------------------------
-- Logo della banda: cartella pubblica "band-logos", un file per banda
-- (percorso: <id banda>/logo-....png). Massimo 1 MB, solo immagini.
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('band-logos', 'band-logos', true, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

create policy band_logos_select on storage.objects for select to authenticated
using (bucket_id = 'band-logos');

create policy band_logos_insert on storage.objects for insert to authenticated
with check (
    bucket_id = 'band-logos'
    and public.has_perm(((storage.foldername(name))[1])::uuid, 'band', 2)
);

create policy band_logos_update on storage.objects for update to authenticated
using (
    bucket_id = 'band-logos'
    and public.has_perm(((storage.foldername(name))[1])::uuid, 'band', 2)
);

create policy band_logos_delete on storage.objects for delete to authenticated
using (
    bucket_id = 'band-logos'
    and public.has_perm(((storage.foldername(name))[1])::uuid, 'band', 2)
);

