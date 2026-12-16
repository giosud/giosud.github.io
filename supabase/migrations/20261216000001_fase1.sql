-- =====================================================================
-- BandApp - Fase 1: profili, bande, membri, strumenti, permessi
-- Da eseguire una sola volta nell'editor SQL di Supabase
-- (Dashboard > SQL Editor > New query > incolla > Run).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Tipi
-- ---------------------------------------------------------------------
create type public.band_role as enum ('admin', 'member', 'reinforcement');

-- Funzionalita' principali soggette a permesso:
--   band       = scheda banda (dati, social, sala prove, recapiti, strumenti)
--   members    = membri e rinforzi
--   events     = eventi (fase 2)
--   attendance = presenze (fase 2)
--   board      = bacheca (fase 3)
--   repertoire = repertorio e spartiti (fase 3)
-- Livelli: 0 = nessuno, 1 = lettura, 2 = gestione completa.

-- ---------------------------------------------------------------------
-- Profili utente (uno per ogni utente di Supabase Auth)
-- ---------------------------------------------------------------------
create table public.profiles (
    id          uuid primary key references auth.users (id) on delete cascade,
    full_name   text not null default '',
    phone       text,
    avatar_url  text,
    created_at  timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    insert into public.profiles (id, full_name)
    values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''));
    return new;
end;
$$;

create trigger on_auth_user_created
    after insert on auth.users
    for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------
-- Bande
-- ---------------------------------------------------------------------
create table public.bands (
    id                  uuid primary key default gen_random_uuid(),
    name                text not null check (length(trim(name)) > 0),
    logo_url            text,
    created_by          uuid not null default auth.uid() references public.profiles (id),
    youtube_url         text,
    instagram_url       text,
    facebook_url        text,
    website_url         text,
    rehearsal_address   text,
    email               text,
    phone               text,
    created_at          timestamptz not null default now()
);

-- Codici invito, separati perche' visibili solo a chi gestisce i membri
create table public.band_codes (
    band_id             uuid primary key references public.bands (id) on delete cascade,
    member_code         text not null unique default upper(substr(md5(gen_random_uuid()::text), 1, 8)),
    reinforcement_code  text not null unique default upper(substr(md5(gen_random_uuid()::text), 1, 8))
);

-- ---------------------------------------------------------------------
-- Strumenti della banda
-- ---------------------------------------------------------------------
create table public.instruments (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    name        text not null check (length(trim(name)) > 0),
    aliases     text[] not null default '{}',   -- abbreviazioni/varianti per il riconoscimento negli spartiti
    sort_order  int not null default 0,
    unique (band_id, name)
);

-- ---------------------------------------------------------------------
-- Membri della banda
-- ---------------------------------------------------------------------
create table public.band_members (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    user_id     uuid not null references public.profiles (id) on delete cascade,
    role        public.band_role not null default 'member',
    section     text,
    joined_at   timestamptz not null default now(),
    unique (band_id, user_id)
);

-- Un solo amministratore per banda
create unique index band_members_one_admin on public.band_members (band_id) where role = 'admin';

create table public.member_instruments (
    member_id      uuid not null references public.band_members (id) on delete cascade,
    instrument_id  uuid not null references public.instruments (id) on delete cascade,
    is_primary     boolean not null default false,
    primary key (member_id, instrument_id)
);

-- Un solo strumento principale per membro
create unique index member_instruments_one_primary on public.member_instruments (member_id) where is_primary;

-- ---------------------------------------------------------------------
-- Permessi
-- ---------------------------------------------------------------------
create table public.permission_profiles (
    id                uuid primary key default gen_random_uuid(),
    band_id           uuid not null references public.bands (id) on delete cascade,
    name              text not null check (length(trim(name)) > 0),
    description       text,
    default_for_role  public.band_role check (default_for_role is null or default_for_role <> 'admin'),
    unique (band_id, name)
);

-- Un solo profilo predefinito per ruolo e banda
create unique index permission_profiles_one_default
    on public.permission_profiles (band_id, default_for_role) where default_for_role is not null;

create table public.profile_permissions (
    profile_id  uuid not null references public.permission_profiles (id) on delete cascade,
    feature     text not null check (feature in ('band', 'members', 'events', 'attendance', 'board', 'repertoire')),
    level       smallint not null check (level between 0 and 2),
    primary key (profile_id, feature)
);

-- Profili assegnati in aggiunta al profilo predefinito del ruolo
create table public.member_profiles (
    member_id   uuid not null references public.band_members (id) on delete cascade,
    profile_id  uuid not null references public.permission_profiles (id) on delete cascade,
    primary key (member_id, profile_id)
);

-- Eccezioni per il singolo membro: sostituiscono il risultato dei profili
create table public.member_permissions (
    member_id  uuid not null references public.band_members (id) on delete cascade,
    feature    text not null check (feature in ('band', 'members', 'events', 'attendance', 'board', 'repertoire')),
    level      smallint not null check (level between 0 and 2),
    primary key (member_id, feature)
);

-- ---------------------------------------------------------------------
-- Funzioni di supporto (security definer: leggono senza passare dalle RLS)
-- ---------------------------------------------------------------------
create or replace function public.my_member_id(p_band_id uuid)
returns uuid
language sql stable security definer set search_path = public
as $$
    select id from public.band_members where band_id = p_band_id and user_id = auth.uid();
$$;

create or replace function public.is_band_member(p_band_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.band_members where band_id = p_band_id and user_id = auth.uid());
$$;

create or replace function public.is_band_admin(p_band_id uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.band_members
                   where band_id = p_band_id and user_id = auth.uid() and role = 'admin');
$$;

-- Livello effettivo (0, 1, 2) di un membro per una funzionalita'
create or replace function public.member_level(p_member_id uuid, p_feature text)
returns smallint
language sql stable security definer set search_path = public
as $$
    select case
        when m.role = 'admin' then 2::smallint
        else coalesce(
            (select mp.level from public.member_permissions mp
              where mp.member_id = m.id and mp.feature = p_feature),
            (select max(pp.level) from public.profile_permissions pp
               join public.permission_profiles pr on pr.id = pp.profile_id
              where pp.feature = p_feature
                and pr.band_id = m.band_id
                and (pr.default_for_role = m.role
                     or pr.id in (select profile_id from public.member_profiles where member_id = m.id))),
            0::smallint)
    end
    from public.band_members m
    where m.id = p_member_id;
$$;

create or replace function public.has_perm(p_band_id uuid, p_feature text, p_min_level int)
returns boolean
language sql stable security definer set search_path = public
as $$
    select coalesce(public.member_level(public.my_member_id(p_band_id), p_feature) >= p_min_level, false);
$$;

-- Permessi effettivi dell'utente corrente in una banda (usata dall'app)
create or replace function public.my_permissions(p_band_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(public.my_member_id(p_band_id), f.feature)
    from unnest(array['band', 'members', 'events', 'attendance', 'board', 'repertoire']) as f(feature)
    where public.is_band_member(p_band_id);
$$;

-- Permessi effettivi di un membro (visibili all'amministratore e al membro stesso)
create or replace function public.member_effective_permissions(p_member_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(p_member_id, f.feature)
    from unnest(array['band', 'members', 'events', 'attendance', 'board', 'repertoire']) as f(feature)
    where exists (select 1 from public.band_members m
                  where m.id = p_member_id
                    and (m.user_id = auth.uid() or public.is_band_admin(m.band_id)));
$$;

-- ---------------------------------------------------------------------
-- Alla creazione di una banda: amministratore, strumenti e profili predefiniti
-- ---------------------------------------------------------------------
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

    insert into public.instruments (band_id, name, aliases, sort_order)
    select new.id, i.name, i.aliases, i.ord
    from (values
        ('Ottavino',            array['Picc.', 'Piccolo', 'Ott.'],                        10),
        ('Flauto',              array['Fl.', 'Flute', 'Flûte', 'Flauti'],                  20),
        ('Oboe',                array['Ob.', 'Oboi'],                                      30),
        ('Fagotto',             array['Fg.', 'Fag.', 'Bassoon', 'Fagotti'],                40),
        ('Clarinetto piccolo',  array['Cl. Mib', 'Clarinetto in Mib', 'Eb Clarinet'],      50),
        ('Clarinetto',          array['Cl.', 'Clar.', 'Clarinetto Sib', 'Bb Clarinet', 'Clarinetti'], 60),
        ('Clarinetto basso',    array['Cl. b.', 'Bass Clarinet', 'Cl. basso'],             70),
        ('Sax soprano',         array['Sax S.', 'Soprano Sax', 'Sax sop.'],                80),
        ('Sax contralto',       array['Sax A.', 'Alto Sax', 'Sax alto', 'Sax c.'],         90),
        ('Sax tenore',          array['Sax T.', 'Tenor Sax', 'Sax ten.'],                 100),
        ('Sax baritono',        array['Sax B.', 'Baritone Sax', 'Sax bar.'],              110),
        ('Corno',               array['Cor.', 'Horn', 'Corni', 'Horn in F'],              120),
        ('Tromba',              array['Tr.', 'Trp.', 'Trumpet', 'Trombe'],                130),
        ('Flicorno soprano',    array['Flic. sop.', 'Flugelhorn', 'Flicorno sop.'],       140),
        ('Flicorno tenore',     array['Flic. ten.', 'Flicorno ten.'],                     150),
        ('Flicorno baritono',   array['Flic. bar.', 'Baritone', 'Flicorno bar.'],         160),
        ('Trombone',            array['Trb.', 'Tbn.', 'Tromboni'],                        170),
        ('Euphonium',           array['Euph.', 'Eufonio'],                                180),
        ('Basso tuba',          array['Tuba', 'Bassi', 'Basso', 'Tb.'],                   190),
        ('Contrabbasso',        array['Cb.', 'Double Bass', 'String Bass'],               200),
        ('Timpani',             array['Timp.', 'Timpano'],                                210),
        ('Percussioni',         array['Perc.', 'Percussion', 'Batteria', 'Drums'],        220),
        ('Glockenspiel',        array['Glock.', 'Campanelli', 'Bells'],                   230)
    ) as i(name, aliases, ord);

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

create trigger on_band_created
    after insert on public.bands
    for each row execute function public.handle_new_band();

-- Il ruolo di amministratore non si assegna e non si toglie da app
create or replace function public.protect_admin_role()
returns trigger
language plpgsql
set search_path = public
as $$
begin
    if (old.role = 'admin') <> (new.role = 'admin') then
        raise exception 'Il ruolo di amministratore non puo'' essere modificato';
    end if;
    if new.band_id <> old.band_id or new.user_id <> old.user_id then
        raise exception 'Banda e utente di un membro non possono essere modificati';
    end if;
    return new;
end;
$$;

create trigger band_members_protect_admin
    before update on public.band_members
    for each row execute function public.protect_admin_role();

-- ---------------------------------------------------------------------
-- RPC: entrare in una banda con un codice invito
-- ---------------------------------------------------------------------
create or replace function public.join_band(p_code text)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
    v_code  public.band_codes%rowtype;
    v_role  public.band_role;
begin
    if auth.uid() is null then
        raise exception 'Devi effettuare l''accesso';
    end if;

    select * into v_code from public.band_codes
    where member_code = upper(trim(p_code)) or reinforcement_code = upper(trim(p_code));

    if not found then
        raise exception 'Codice invito non valido';
    end if;

    v_role := case when v_code.member_code = upper(trim(p_code)) then 'member' else 'reinforcement' end;

    insert into public.band_members (band_id, user_id, role)
    values (v_code.band_id, auth.uid(), v_role)
    on conflict (band_id, user_id) do nothing;

    return v_code.band_id;
end;
$$;

-- RPC: rigenerare i codici invito (amministratore o gestione membri)
create or replace function public.regenerate_band_codes(p_band_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
    if not public.has_perm(p_band_id, 'members', 2) then
        raise exception 'Permesso negato';
    end if;
    update public.band_codes
       set member_code        = upper(substr(md5(gen_random_uuid()::text), 1, 8)),
           reinforcement_code = upper(substr(md5(gen_random_uuid()::text), 1, 8))
     where band_id = p_band_id;
end;
$$;

-- RPC: impostare gli strumenti di un membro in un colpo solo
create or replace function public.set_member_instruments(p_member_id uuid, p_instrument_ids uuid[], p_primary_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_m public.band_members%rowtype;
begin
    select * into v_m from public.band_members where id = p_member_id;
    if not found then
        raise exception 'Membro non trovato';
    end if;
    if v_m.user_id <> auth.uid() and not public.has_perm(v_m.band_id, 'members', 2) then
        raise exception 'Permesso negato';
    end if;
    if exists (select 1 from unnest(coalesce(p_instrument_ids, '{}')) as x(id)
               where not exists (select 1 from public.instruments i where i.id = x.id and i.band_id = v_m.band_id)) then
        raise exception 'Strumento non appartenente alla banda';
    end if;
    if p_primary_id is not null and not (p_primary_id = any (coalesce(p_instrument_ids, '{}'))) then
        raise exception 'Lo strumento principale deve essere tra quelli selezionati';
    end if;

    delete from public.member_instruments where member_id = p_member_id;
    insert into public.member_instruments (member_id, instrument_id, is_primary)
    select p_member_id, x.id, x.id = p_primary_id
    from (select distinct unnest(coalesce(p_instrument_ids, '{}')) as id) x;
end;
$$;

-- ---------------------------------------------------------------------
-- Row Level Security
-- ---------------------------------------------------------------------
alter table public.profiles            enable row level security;
alter table public.bands               enable row level security;
alter table public.band_codes          enable row level security;
alter table public.instruments         enable row level security;
alter table public.band_members        enable row level security;
alter table public.member_instruments  enable row level security;
alter table public.permission_profiles enable row level security;
alter table public.profile_permissions enable row level security;
alter table public.member_profiles     enable row level security;
alter table public.member_permissions  enable row level security;

-- profiles: il proprio, e quelli dei membri delle bande in cui si puo' leggere l'anagrafica
create policy profiles_select on public.profiles for select to authenticated
using (
    id = auth.uid()
    or exists (select 1 from public.band_members b
               where b.user_id = profiles.id and public.has_perm(b.band_id, 'members', 1))
);
create policy profiles_update on public.profiles for update to authenticated
using (id = auth.uid()) with check (id = auth.uid());

-- bands
create policy bands_select on public.bands for select to authenticated
using (created_by = auth.uid() or public.is_band_member(id));
create policy bands_insert on public.bands for insert to authenticated
with check (created_by = auth.uid());
create policy bands_update on public.bands for update to authenticated
using (public.has_perm(id, 'band', 2)) with check (public.has_perm(id, 'band', 2));
create policy bands_delete on public.bands for delete to authenticated
using (public.is_band_admin(id));

-- band_codes: solo lettura per chi gestisce i membri (si rigenerano con regenerate_band_codes)
create policy band_codes_select on public.band_codes for select to authenticated
using (public.has_perm(band_id, 'members', 2));

-- instruments
create policy instruments_select on public.instruments for select to authenticated
using (public.is_band_member(band_id));
create policy instruments_write on public.instruments for all to authenticated
using (public.has_perm(band_id, 'band', 2)) with check (public.has_perm(band_id, 'band', 2));

-- band_members (l'ingresso avviene solo tramite join_band o il trigger di creazione)
create policy band_members_select on public.band_members for select to authenticated
using (user_id = auth.uid() or public.has_perm(band_id, 'members', 1));
create policy band_members_update on public.band_members for update to authenticated
using (public.has_perm(band_id, 'members', 2)) with check (public.has_perm(band_id, 'members', 2));
create policy band_members_delete on public.band_members for delete to authenticated
using (role <> 'admin' and (user_id = auth.uid() or public.has_perm(band_id, 'members', 2)));

-- member_instruments (scrittura tramite set_member_instruments)
create policy member_instruments_select on public.member_instruments for select to authenticated
using (exists (select 1 from public.band_members m
               where m.id = member_instruments.member_id
                 and (m.user_id = auth.uid() or public.has_perm(m.band_id, 'members', 1))));

-- permessi: lettura per i membri della banda, scrittura solo per l'amministratore
create policy permission_profiles_select on public.permission_profiles for select to authenticated
using (public.is_band_member(band_id));
create policy permission_profiles_write on public.permission_profiles for all to authenticated
using (public.is_band_admin(band_id)) with check (public.is_band_admin(band_id));

create policy profile_permissions_select on public.profile_permissions for select to authenticated
using (exists (select 1 from public.permission_profiles p
               where p.id = profile_permissions.profile_id and public.is_band_member(p.band_id)));
create policy profile_permissions_write on public.profile_permissions for all to authenticated
using (exists (select 1 from public.permission_profiles p
               where p.id = profile_permissions.profile_id and public.is_band_admin(p.band_id)))
with check (exists (select 1 from public.permission_profiles p
                    where p.id = profile_permissions.profile_id and public.is_band_admin(p.band_id)));

create policy member_profiles_select on public.member_profiles for select to authenticated
using (exists (select 1 from public.band_members m
               where m.id = member_profiles.member_id
                 and (m.user_id = auth.uid() or public.is_band_admin(m.band_id))));
create policy member_profiles_write on public.member_profiles for all to authenticated
using (exists (select 1 from public.band_members m
               where m.id = member_profiles.member_id and public.is_band_admin(m.band_id)))
with check (exists (select 1 from public.band_members m
                    join public.permission_profiles p on p.id = member_profiles.profile_id
                    where m.id = member_profiles.member_id
                      and p.band_id = m.band_id
                      and public.is_band_admin(m.band_id)));

create policy member_permissions_select on public.member_permissions for select to authenticated
using (exists (select 1 from public.band_members m
               where m.id = member_permissions.member_id
                 and (m.user_id = auth.uid() or public.is_band_admin(m.band_id))));
create policy member_permissions_write on public.member_permissions for all to authenticated
using (exists (select 1 from public.band_members m
               where m.id = member_permissions.member_id and public.is_band_admin(m.band_id)))
with check (exists (select 1 from public.band_members m
                    where m.id = member_permissions.member_id and public.is_band_admin(m.band_id)));

-- ---------------------------------------------------------------------
-- Viste per l'app (security_invoker: rispettano le RLS di chi interroga)
-- ---------------------------------------------------------------------
create view public.my_bands with (security_invoker = true) as
select b.id, b.name, b.logo_url, m.id as member_id, m.role
from public.bands b
join public.band_members m on m.band_id = b.id and m.user_id = auth.uid();

create view public.band_member_details with (security_invoker = true) as
select m.id, m.band_id, m.user_id, m.role, m.section, m.joined_at,
       p.full_name, p.phone,
       (select i.name from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_instrument,
       (select string_agg(i.name, ', ' order by i.sort_order) from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id) as instruments
from public.band_members m
join public.profiles p on p.id = m.user_id;

grant select on public.my_bands to authenticated;
grant select on public.band_member_details to authenticated;

-- Le funzioni RPC sono eseguibili solo dagli utenti autenticati
revoke execute on function public.join_band(text) from public, anon;
revoke execute on function public.regenerate_band_codes(uuid) from public, anon;
revoke execute on function public.set_member_instruments(uuid, uuid[], uuid) from public, anon;
revoke execute on function public.my_permissions(uuid) from public, anon;
revoke execute on function public.member_effective_permissions(uuid) from public, anon;
grant execute on function public.join_band(text) to authenticated;
grant execute on function public.regenerate_band_codes(uuid) to authenticated;
grant execute on function public.set_member_instruments(uuid, uuid[], uuid) to authenticated;
grant execute on function public.my_permissions(uuid) to authenticated;
grant execute on function public.member_effective_permissions(uuid) to authenticated;
