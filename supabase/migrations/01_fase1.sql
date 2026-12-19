-- =====================================================================
-- BandApp - FASE 1: profili, bande, membri, strumenti, permessi, repertorio, sezioni dei brani
-- Per un NUOVO progetto Supabase: esegui questo file e poi 02_fase2.sql, nell'editor SQL (Dashboard > SQL Editor).
-- Se il database e' gia' aggiornato (script gia' eseguiti uno per uno) non serve rieseguirlo.
-- =====================================================================


-- ---------------------------------------------------------------------
-- Parte: fase1
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Parte: grants
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Permessi di accesso alle tabelle per gli utenti autenticati
-- I progetti Supabase recenti non danno piu' in automatico l'accesso alle
-- nuove tabelle: senza queste istruzioni compare "permission denied for table".
-- Chi puo' vedere o modificare cosa resta deciso dalle regole RLS.
-- =====================================================================

grant usage on schema public to authenticated;

grant select, insert, update, delete on
    public.profiles,
    public.bands,
    public.instruments,
    public.band_members,
    public.member_instruments,
    public.permission_profiles,
    public.profile_permissions,
    public.member_profiles,
    public.member_permissions
to authenticated;

grant select on
    public.band_codes,
    public.my_bands,
    public.band_member_details
to authenticated;

grant execute on function
    public.my_member_id(uuid),
    public.is_band_member(uuid),
    public.is_band_admin(uuid),
    public.member_level(uuid, text),
    public.has_perm(uuid, text, int)
to authenticated;

-- Gli utenti non autenticati non accedono a nulla
revoke all on all tables in schema public from anon;


-- ---------------------------------------------------------------------
-- Parte: strumenti inviti
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Parte: catalogo famiglie
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Catalogo degli strumenti per banda, diviso per famiglia
-- Da eseguire nell'editor SQL di Supabase dopo i tre script precedenti.
-- =====================================================================

-- Famiglie: legni, ottoni, percussioni, archi, altro (tastiere, chitarre, voce...)
create table public.instrument_catalog (
    name        text primary key,
    family      text not null check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'altro')),
    aliases     text[] not null default '{}',
    icon        text not null default 'generico',
    parts       smallint not null default 1 check (parts between 1 and 9),
    sort_order  int not null,
    is_default  boolean not null default false   -- incluso automaticamente nelle nuove bande
);

alter table public.instrument_catalog enable row level security;
create policy instrument_catalog_select on public.instrument_catalog for select to authenticated using (true);
grant select on public.instrument_catalog to authenticated;

insert into public.instrument_catalog (name, family, aliases, icon, parts, sort_order, is_default) values
    -- Legni
    ('Ottavino',               'legni', array['Picc.', 'Piccolo', 'Ott.'],                                      'ottavino',         1,  10, true),
    ('Flauto',                 'legni', array['Fl.', 'Flute', 'Flûte', 'Flauti'],                                'flauto',           2,  20, true),
    ('Flauto contralto',       'legni', array['Fl. c.', 'Alto Flute'],                                          'flauto',           1,  25, false),
    ('Oboe',                   'legni', array['Ob.', 'Oboi'],                                                    'oboe',             2,  30, true),
    ('Corno inglese',          'legni', array['C. ingl.', 'English Horn', 'Cor anglais'],                       'oboe',             1,  35, false),
    ('Fagotto',                'legni', array['Fg.', 'Fag.', 'Bassoon', 'Fagotti'],                              'fagotto',          2,  40, true),
    ('Controfagotto',          'legni', array['Cfg.', 'Contrabassoon'],                                          'fagotto',          1,  45, false),
    ('Clarinetto piccolo',     'legni', array['Cl. Mib', 'Clarinetto in Mib', 'Eb Clarinet', 'Quartino'],        'clarinetto',       1,  50, true),
    ('Clarinetto',             'legni', array['Cl.', 'Clar.', 'Clarinetto Sib', 'Bb Clarinet', 'Clarinetti'],    'clarinetto',       3,  60, true),
    ('Clarinetto contralto',   'legni', array['Cl. c.', 'Alto Clarinet', 'Clarinetto alto'],                    'clarinetto-basso', 1,  65, false),
    ('Clarinetto basso',       'legni', array['Cl. b.', 'Bass Clarinet', 'Cl. basso'],                           'clarinetto-basso', 1,  70, true),
    ('Clarinetto contrabbasso','legni', array['Cl. cb.', 'Contrabass Clarinet'],                                 'clarinetto-basso', 1,  75, false),
    ('Sax soprano',            'legni', array['Sax S.', 'Soprano Sax', 'Sax sop.'],                              'sax-soprano',      1,  80, true),
    ('Sax contralto',          'legni', array['Sax A.', 'Alto Sax', 'Sax alto', 'Sax c.'],                       'sax',              2,  90, true),
    ('Sax tenore',             'legni', array['Sax T.', 'Tenor Sax', 'Sax ten.'],                                'sax',              2, 100, true),
    ('Sax baritono',           'legni', array['Sax B.', 'Baritone Sax', 'Sax bar.'],                             'sax',              1, 110, true),
    ('Sax basso',              'legni', array['Bass Sax'],                                                       'sax',              1, 115, false),
    -- Ottoni
    ('Corno',                  'ottoni', array['Cor.', 'Horn', 'Corni', 'Horn in F'],                            'corno',            4, 120, true),
    ('Cornetta',               'ottoni', array['Cnt.', 'Cornet', 'Cornette'],                                    'tromba',           2, 125, false),
    ('Tromba',                 'ottoni', array['Tr.', 'Trp.', 'Trumpet', 'Trombe'],                              'tromba',           3, 130, true),
    ('Flicorno sopranino',     'ottoni', array['Flic. sopranino'],                                               'flicorno',         1, 135, false),
    ('Flicorno soprano',       'ottoni', array['Flic. sop.', 'Flugelhorn', 'Flicorno sop.'],                     'flicorno',         2, 140, true),
    ('Flicorno contralto',     'ottoni', array['Flic. c.', 'Genis', 'Alto Horn', 'Tenor Horn'],                  'euphonium',        2, 145, false),
    ('Flicorno tenore',        'ottoni', array['Flic. ten.', 'Flicorno ten.'],                                   'euphonium',        2, 150, true),
    ('Flicorno baritono',      'ottoni', array['Flic. bar.', 'Baritone', 'Flicorno bar.', 'Bombardino'],         'euphonium',        1, 160, true),
    ('Trombone',               'ottoni', array['Trb.', 'Tbn.', 'Tromboni'],                                      'trombone',         3, 170, true),
    ('Trombone basso',         'ottoni', array['Trb. b.', 'Bass Trombone'],                                      'trombone',         1, 175, false),
    ('Euphonium',              'ottoni', array['Euph.', 'Eufonio', 'Flicorno basso'],                            'euphonium',        1, 180, true),
    ('Basso tuba',             'ottoni', array['Tuba', 'Bassi', 'Basso', 'Tb.', 'Flicorno basso grave'],         'tuba',             1, 190, true),
    ('Sousaphone',             'ottoni', array['Sousafono', 'Souza'],                                            'tuba',             1, 195, false),
    -- Percussioni
    ('Timpani',                'percussioni', array['Timp.', 'Timpano'],                                         'timpani',          1, 300, true),
    ('Rullante',               'percussioni', array['Tamburo', 'Snare Drum', 'Tamb.', 'S.D.'],                   'tamburo',          1, 310, true),
    ('Tamburo imperiale',      'percussioni', array['Tenor Drum', 'Tamb. imp.'],                                 'tamburo',          1, 315, false),
    ('Grancassa',              'percussioni', array['G.C.', 'Gran cassa', 'Bass Drum', 'B.D.'],                  'grancassa',        1, 320, true),
    ('Piatti',                 'percussioni', array['Ptti.', 'Cymbals', 'Piatti a due'],                         'piatti',           1, 330, true),
    ('Batteria',               'percussioni', array['Drum Set', 'Drums', 'Batt.'],                               'tamburo',          1, 340, false),
    ('Percussioni',            'percussioni', array['Perc.', 'Percussion'],                                      'tamburo',          3, 350, true),
    ('Glockenspiel',           'percussioni', array['Glock.', 'Campanelli', 'Bells'],                            'glockenspiel',     1, 360, true),
    ('Xilofono',               'percussioni', array['Xil.', 'Xylophone'],                                        'glockenspiel',     1, 370, false),
    ('Vibrafono',              'percussioni', array['Vib.', 'Vibraphone'],                                       'glockenspiel',     1, 375, false),
    ('Marimba',                'percussioni', array['Mar.', 'Marimba'],                                          'glockenspiel',     1, 380, false),
    ('Campane tubolari',       'percussioni', array['Camp.', 'Chimes', 'Tubular Bells'],                         'glockenspiel',     1, 385, false),
    -- Archi
    ('Contrabbasso',           'archi', array['Cb.', 'Double Bass', 'String Bass'],                              'contrabbasso',     1, 400, true),
    ('Violoncello',            'archi', array['Vc.', 'Cello', 'Vlc.'],                                           'contrabbasso',     1, 405, false),
    ('Arpa',                   'archi', array['Hp.', 'Harp'],                                                    'arpa',             1, 410, false),
    -- Altro
    ('Pianoforte',             'altro', array['Pf.', 'Piano'],                                                   'pianoforte',       1, 500, false),
    ('Tastiera',               'altro', array['Keyboard', 'Synth', 'Tast.'],                                     'pianoforte',       1, 505, false),
    ('Chitarra',               'altro', array['Chit.', 'Guitar', 'Gtr.'],                                        'chitarra',         1, 510, false),
    ('Basso elettrico',        'altro', array['Bass', 'El. Bass', 'B. el.'],                                     'chitarra',         1, 515, false),
    ('Voce',                   'altro', array['Voice', 'Canto', 'Vocals'],                                       'voce',             1, 520, false);

-- Famiglia sugli strumenti delle bande
alter table public.instruments
    add column family text not null default 'altro'
        check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'altro'));

update public.instruments i
   set family = c.family,
       icon = case when i.icon is null or i.icon = 'generico' or (i.name = 'Percussioni') then c.icon else i.icon end,
       sort_order = c.sort_order
  from public.instrument_catalog c
 where c.name = i.name;

-- Gli strumenti nuovi prendono dal catalogo famiglia, icona, parti, nomi alternativi e posizione
create or replace function public.set_instrument_defaults()
returns trigger
language plpgsql
set search_path = public
as $$
declare
    c public.instrument_catalog%rowtype;
begin
    select * into c from public.instrument_catalog where name = new.name;
    if found then
        if tg_op = 'INSERT' then
            if new.family = 'altro' then new.family := c.family; end if;
            if new.parts = 1 then new.parts := c.parts; end if;
            if coalesce(array_length(new.aliases, 1), 0) = 0 then new.aliases := c.aliases; end if;
            if new.sort_order = 0 then new.sort_order := c.sort_order; end if;
        end if;
        if new.icon is null then new.icon := c.icon; end if;
    else
        if new.icon is null then new.icon := 'generico'; end if;
        if tg_op = 'INSERT' and new.sort_order = 0 then
            new.sort_order := 900;
        end if;
    end if;
    return new;
end;
$$;

-- Le nuove bande partono dagli strumenti "predefiniti" del catalogo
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
    select new.id, c.name, c.family, c.aliases, c.icon, c.parts, c.sort_order
    from public.instrument_catalog c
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
-- Parte: ordine direttore logo
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Parte: catalogo completo
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Catalogo completo degli strumenti (fiati, orchestra, banda, percussioni,
-- archi, tastiere), nuove famiglie e ordinamento alfabetico per famiglia.
-- Da eseguire nell'editor SQL di Supabase dopo i cinque script precedenti.
-- =====================================================================

-- Famiglie: legni, ottoni, percussioni, archi (e corde), tastiere, altro
alter table public.instrument_catalog drop constraint if exists instrument_catalog_family_check;
alter table public.instrument_catalog add constraint instrument_catalog_family_check
    check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'tastiere', 'altro'));
alter table public.instruments drop constraint if exists instruments_family_check;
alter table public.instruments add constraint instruments_family_check
    check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'tastiere', 'altro'));

-- Catalogo (aggiunge i nuovi strumenti e aggiorna famiglia, icona e nomi alternativi di quelli esistenti)
insert into public.instrument_catalog (name, family, aliases, icon, parts, sort_order, is_default) values
    ('Ottavino', 'legni', array['Picc.', 'Piccolo', 'Ott.'], 'ottavino', 1, 10, true),
    ('Flauto', 'legni', array['Fl.', 'Flute', 'Flûte', 'Flauto traverso', 'Flauti'], 'flauto', 2, 20, true),
    ('Flauto contralto', 'legni', array['Fl. c.', 'Alto Flute'], 'flauto', 1, 30, false),
    ('Flauto basso', 'legni', array['Fl. b.', 'Bass Flute'], 'flauto', 1, 40, false),
    ('Flauto dolce', 'legni', array['Recorder', 'Flauto diritto'], 'flauto-dolce', 1, 50, false),
    ('Oboe', 'legni', array['Ob.', 'Oboi'], 'oboe', 2, 60, true),
    ('Oboe d''amore', 'legni', array['Ob. d''am.', 'Oboe d''amour'], 'oboe', 1, 70, false),
    ('Corno inglese', 'legni', array['C. ingl.', 'English Horn', 'Cor anglais'], 'oboe', 1, 80, false),
    ('Fagotto', 'legni', array['Fg.', 'Fag.', 'Bassoon', 'Fagotti'], 'fagotto', 2, 90, true),
    ('Controfagotto', 'legni', array['Cfg.', 'Contrabassoon'], 'fagotto', 1, 100, false),
    ('Clarinetto piccolo', 'legni', array['Cl. Mib', 'Clarinetto in Mib', 'Eb Clarinet', 'Quartino'], 'clarinetto', 1, 110, true),
    ('Clarinetto', 'legni', array['Cl.', 'Clar.', 'Clarinetto Sib', 'Bb Clarinet', 'Clarinetti'], 'clarinetto', 3, 120, true),
    ('Clarinetto in La', 'legni', array['Cl. La', 'A Clarinet'], 'clarinetto', 1, 130, false),
    ('Clarinetto contralto', 'legni', array['Cl. c.', 'Alto Clarinet', 'Clarinetto alto'], 'clarinetto-basso', 1, 140, false),
    ('Clarinetto basso', 'legni', array['Cl. b.', 'Bass Clarinet', 'Cl. basso'], 'clarinetto-basso', 1, 150, true),
    ('Clarinetto contrabbasso', 'legni', array['Cl. cb.', 'Contrabass Clarinet'], 'clarinetto-basso', 1, 160, false),
    ('Corno di bassetto', 'legni', array['Basset Horn', 'Cor. bass.'], 'clarinetto-basso', 1, 170, false),
    ('Sax sopranino', 'legni', array['Sopranino Sax', 'Sax sopr.no'], 'sax-soprano', 1, 180, false),
    ('Sax soprano', 'legni', array['Sax S.', 'Soprano Sax', 'Sax sop.'], 'sax-soprano', 1, 190, true),
    ('Sax contralto', 'legni', array['Sax A.', 'Alto Sax', 'Sax alto', 'Sax c.', 'Sassofono', 'Sassofono contralto'], 'sax', 2, 200, true),
    ('Sax tenore', 'legni', array['Sax T.', 'Tenor Sax', 'Sax ten.', 'Sassofono tenore'], 'sax', 2, 210, true),
    ('Sax baritono', 'legni', array['Sax B.', 'Baritone Sax', 'Sax bar.', 'Sassofono baritono'], 'sax', 1, 220, true),
    ('Sax basso', 'legni', array['Bass Sax', 'Sassofono basso'], 'sax', 1, 230, false),
    ('Cornamusa', 'legni', array['Bagpipe', 'Zampogna', 'Piva'], 'cornamusa', 1, 240, false),
    ('Corno', 'ottoni', array['Cor.', 'Horn', 'Corni', 'Horn in F', 'Corno francese'], 'corno', 4, 250, true),
    ('Mellophone', 'ottoni', array['Mellofono', 'Mello.'], 'corno', 1, 260, false),
    ('Tuba wagneriana', 'ottoni', array['Wagner Tuba', 'Tuba Wagner'], 'corno', 1, 270, false),
    ('Cornetta', 'ottoni', array['Cnt.', 'Cornet', 'Cornette'], 'tromba', 2, 280, false),
    ('Tromba', 'ottoni', array['Tr.', 'Trp.', 'Trumpet', 'Trombe'], 'tromba', 3, 290, true),
    ('Tromba piccola', 'ottoni', array['Piccolo Trumpet', 'Tr. picc.'], 'tromba', 1, 300, false),
    ('Tromba bassa', 'ottoni', array['Bass Trumpet', 'Tr. b.'], 'tromba', 1, 310, false),
    ('Flicorno sopranino', 'ottoni', array['Flic. sopranino'], 'flicorno', 1, 320, false),
    ('Flicorno soprano', 'ottoni', array['Flic. sop.', 'Flugelhorn', 'Flicorno sop.'], 'flicorno', 2, 330, true),
    ('Flicorno contralto', 'ottoni', array['Flic. c.', 'Genis', 'Alto Horn', 'Tenor Horn'], 'euphonium', 2, 340, false),
    ('Flicorno tenore', 'ottoni', array['Flic. ten.', 'Flicorno ten.'], 'euphonium', 2, 350, true),
    ('Flicorno baritono', 'ottoni', array['Flic. bar.', 'Baritone', 'Flicorno bar.', 'Baritono'], 'euphonium', 1, 360, true),
    ('Flicorno basso', 'ottoni', array['Flic. basso', 'Flicorno basso Sib'], 'tuba', 1, 370, false),
    ('Flicorno basso grave', 'ottoni', array['Bombardone', 'Basso grave', 'Flic. basso grave'], 'tuba', 1, 380, false),
    ('Euphonium', 'ottoni', array['Euph.', 'Eufonio', 'Bombardino'], 'euphonium', 1, 390, true),
    ('Trombone', 'ottoni', array['Trb.', 'Tbn.', 'Tromboni'], 'trombone', 3, 400, true),
    ('Trombone basso', 'ottoni', array['Trb. b.', 'Bass Trombone'], 'trombone', 1, 410, false),
    ('Basso tuba', 'ottoni', array['Tuba', 'Bassi', 'Basso', 'Tb.', 'Flicorno basso grave'], 'tuba', 1, 420, true),
    ('Cimbasso', 'ottoni', array['Cimb.'], 'tuba', 1, 430, false),
    ('Sousaphone', 'ottoni', array['Sousafono', 'Souza'], 'tuba', 1, 440, false),
    ('Timpani', 'percussioni', array['Timp.', 'Timpano'], 'timpani', 1, 450, true),
    ('Rullante', 'percussioni', array['Tamburo', 'Snare Drum', 'Tamb.', 'S.D.'], 'tamburo', 1, 460, true),
    ('Tamburo imperiale', 'percussioni', array['Tenor Drum', 'Tamb. imp.'], 'tamburo', 1, 470, false),
    ('Grancassa', 'percussioni', array['G.C.', 'Gran cassa', 'Bass Drum', 'B.D.'], 'grancassa', 1, 480, true),
    ('Piatti', 'percussioni', array['Ptti.', 'Cymbals', 'Piatti a due'], 'piatti', 1, 490, true),
    ('Piatto sospeso', 'percussioni', array['Suspended Cymbal', 'Piatto'], 'piatti', 1, 500, false),
    ('Gong', 'percussioni', array['Tam-tam', 'Tamtam'], 'gong', 1, 510, false),
    ('Triangolo', 'percussioni', array['Trgl.', 'Triangle'], 'triangolo', 1, 520, false),
    ('Tamburello', 'percussioni', array['Tamb.o', 'Tambourine'], 'tamburello', 1, 530, false),
    ('Castagnette', 'percussioni', array['Cast.', 'Castanets'], 'castagnette', 1, 540, false),
    ('Maracas', 'percussioni', array['Maracas'], 'maracas', 1, 550, false),
    ('Claves', 'percussioni', array['Clav.'], 'claves', 1, 560, false),
    ('Woodblock', 'percussioni', array['Wood Block', 'Blocchetto di legno'], 'claves', 1, 570, false),
    ('Güiro', 'percussioni', array['Guiro'], 'claves', 1, 580, false),
    ('Campanaccio', 'percussioni', array['Campanacci', 'Cowbell'], 'campanaccio', 1, 590, false),
    ('Sonagli', 'percussioni', array['Sleigh Bells', 'Sleighbells'], 'campanaccio', 1, 600, false),
    ('Agogô', 'percussioni', array['Agogo'], 'campanaccio', 1, 610, false),
    ('Shaker', 'percussioni', array['Cabasa', 'Sonaglio'], 'maracas', 1, 620, false),
    ('Bongo', 'percussioni', array['Bongos'], 'bongo', 1, 630, false),
    ('Conga', 'percussioni', array['Congas'], 'bongo', 1, 640, false),
    ('Batteria', 'percussioni', array['Drum Set', 'Drums', 'Batt.'], 'batteria', 1, 650, false),
    ('Percussioni', 'percussioni', array['Perc.', 'Percussion'], 'tamburo', 3, 660, true),
    ('Glockenspiel', 'percussioni', array['Glock.', 'Campanelli', 'Bells'], 'glockenspiel', 1, 670, true),
    ('Xilofono', 'percussioni', array['Xil.', 'Xylophone'], 'xilofono', 1, 680, false),
    ('Vibrafono', 'percussioni', array['Vib.', 'Vibraphone'], 'vibrafono', 1, 690, false),
    ('Marimba', 'percussioni', array['Mar.'], 'xilofono', 1, 700, false),
    ('Campane tubolari', 'percussioni', array['Camp.', 'Chimes', 'Tubular Bells'], 'campane', 1, 710, false),
    ('Violino', 'archi', array['Vl.', 'Vln.', 'Violin', 'Violini'], 'violino', 2, 720, false),
    ('Viola', 'archi', array['Vla.', 'Viole'], 'viola', 1, 730, false),
    ('Violoncello', 'archi', array['Vc.', 'Cello', 'Vlc.', 'Violoncelli'], 'violoncello', 1, 740, false),
    ('Contrabbasso', 'archi', array['Cb.', 'Double Bass', 'String Bass'], 'contrabbasso', 1, 750, true),
    ('Arpa', 'archi', array['Hp.', 'Harp'], 'arpa', 1, 760, false),
    ('Chitarra', 'archi', array['Chit.', 'Guitar', 'Gtr.', 'Chitarra classica', 'Chitarra acustica'], 'chitarra', 1, 770, false),
    ('Chitarra elettrica', 'archi', array['El. Guitar', 'Gtr. el.'], 'chitarra-elettrica', 1, 780, false),
    ('Basso elettrico', 'archi', array['Bass', 'El. Bass', 'B. el.'], 'basso-elettrico', 1, 790, false),
    ('Mandolino', 'archi', array['Mand.', 'Mandolin'], 'mandolino', 1, 800, false),
    ('Bandurria', 'archi', array['Bandurria'], 'mandolino', 1, 810, false),
    ('Banjo', 'archi', array['Banjo'], 'banjo', 1, 820, false),
    ('Ukulele', 'archi', array['Uke'], 'mandolino', 1, 830, false),
    ('Liuto', 'archi', array['Lute'], 'mandolino', 1, 840, false),
    ('Pianoforte', 'tastiere', array['Pf.', 'Piano'], 'pianoforte', 1, 850, false),
    ('Tastiera', 'tastiere', array['Keyboard', 'Synth', 'Tast.', 'Sintetizzatore'], 'pianoforte', 1, 860, false),
    ('Organo', 'tastiere', array['Org.', 'Organ'], 'organo', 1, 870, false),
    ('Clavicembalo', 'tastiere', array['Cembalo', 'Harpsichord'], 'pianoforte', 1, 880, false),
    ('Celesta', 'tastiere', array['Cel.'], 'pianoforte', 1, 890, false),
    ('Fisarmonica', 'tastiere', array['Accordion', 'Fisa'], 'fisarmonica', 1, 900, false),
    ('Direttore', 'altro', array['Dir.', 'Direttore musicale', 'Maestro', 'Conductor'], 'bacchetta', 1, 910, true),
    ('Armonica a bocca', 'altro', array['Harmonica', 'Armonica'], 'armonica', 1, 920, false),
    ('Voce', 'altro', array['Voice', 'Canto', 'Vocals'], 'voce', 1, 930, false)
on conflict (name) do update
   set family = excluded.family,
       aliases = excluded.aliases,
       icon = excluded.icon,
       parts = excluded.parts,
       sort_order = excluded.sort_order,
       is_default = excluded.is_default;

-- Strumenti gia' presenti nelle bande: famiglia e icona dal catalogo
-- (solo se la famiglia era "altro" e l'icona generica, per non toccare le scelte fatte a mano)
update public.instruments i
   set family = c.family
  from public.instrument_catalog c
 where i.family = 'altro'
   and c.family <> 'altro'
   and (lower(i.name) = lower(c.name) or lower(regexp_replace(i.name, '\s+\d+$', '')) = lower(c.name));

update public.instruments i
   set icon = c.icon
  from public.instrument_catalog c
 where (i.icon is null or i.icon = 'generico')
   and (lower(i.name) = lower(c.name) or lower(regexp_replace(i.name, '\s+\d+$', '')) = lower(c.name));

-- Icone piu' precise per gli strumenti che prima usavano quella di un altro
update public.instruments set icon = 'violoncello' where lower(regexp_replace(name, '\s+\d+$', '')) = 'violoncello' and icon = 'contrabbasso';
update public.instruments set icon = 'xilofono' where lower(regexp_replace(name, '\s+\d+$', '')) in ('xilofono', 'marimba') and icon = 'glockenspiel';
update public.instruments set icon = 'vibrafono' where lower(regexp_replace(name, '\s+\d+$', '')) = 'vibrafono' and icon = 'glockenspiel';
update public.instruments set icon = 'campane' where lower(regexp_replace(name, '\s+\d+$', '')) = 'campane tubolari' and icon = 'glockenspiel';
update public.instruments set icon = 'batteria' where lower(regexp_replace(name, '\s+\d+$', '')) = 'batteria' and icon = 'tamburo';
update public.instruments set icon = 'basso-elettrico' where lower(regexp_replace(name, '\s+\d+$', '')) = 'basso elettrico' and icon = 'chitarra';

-- ---------------------------------------------------------------------
-- Ordine di visualizzazione: famiglia, poi nome in ordine alfabetico
-- ("Clarinetto 2" prima di "Clarinetto 10").
-- ---------------------------------------------------------------------
create or replace function public.instrument_family_rank(p_family text)
returns int
language sql immutable
as $$
    select case p_family when 'legni' then 1 when 'ottoni' then 2 when 'percussioni' then 3
                         when 'archi' then 4 when 'tastiere' then 5 else 6 end;
$$;

create or replace view public.band_member_details with (security_invoker = true) as
select m.id, m.band_id, m.user_id, m.role, m.section, m.joined_at,
       p.full_name, p.phone,
       (select public.instrument_label(i.name, mi.part) from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_instrument,
       (select string_agg(public.instrument_label(i.name, mi.part), ', '
                          order by public.instrument_family_rank(i.family),
                                   lower(regexp_replace(i.name, '\s*\d+$', '')),
                                   coalesce(substring(i.name from '(\d+)$')::int, 0),
                                   mi.part)
          from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id) as instruments,
       (select i.icon from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_icon
from public.band_members m
join public.profiles p on p.id = m.user_id;

grant select on public.band_member_details to authenticated;


-- ---------------------------------------------------------------------
-- Parte: scheda banda
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Scheda informazioni della banda: descrizione, Twitter/X e
-- coordinate dell'indirizzo (scelto da un elenco di indirizzi reali).
-- Da eseguire nell'editor SQL di Supabase dopo gli script precedenti.
-- =====================================================================
alter table public.bands add column if not exists description  text;
alter table public.bands add column if not exists twitter_url  text;
alter table public.bands add column if not exists address_lat  double precision;
alter table public.bands add column if not exists address_lon  double precision;


-- ---------------------------------------------------------------------
-- Parte: repertorio
-- ---------------------------------------------------------------------
-- =====================================================================
-- BandApp - Repertorio: brani della banda, file PDF e sezioni per strumento.
-- Da eseguire nell'editor SQL di Supabase dopo gli script precedenti.
-- Lettura: permesso "repertoire" livello 1; modifica: livello 2.
-- =====================================================================

-- Brani
create table public.pieces (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    title       text not null check (length(trim(title)) > 0),
    composer    text,
    tags        text[] not null default '{}',
    youtube_url text,
    -- chi vede il brano: 'events' = solo se collegato a un evento a cui partecipa (regola da attivare con gli eventi),
    -- 'all' = tutti i membri, 'none' = solo chi gestisce il repertorio
    share_mode  text not null default 'events' check (share_mode in ('events', 'all', 'none')),
    created_by  uuid default auth.uid() references public.profiles (id) on delete set null,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now()
);
create index pieces_band_idx on public.pieces (band_id, created_at desc);

-- File di un brano (per ora PDF interi nello Storage)
create table public.piece_files (
    id            uuid primary key default gen_random_uuid(),
    piece_id      uuid not null references public.pieces (id) on delete cascade,
    band_id       uuid not null references public.bands (id) on delete cascade,
    name          text not null,
    storage_path  text not null,
    size_bytes    bigint,
    created_at    timestamptz not null default now()
);
create index piece_files_piece_idx on public.piece_files (piece_id);

-- Sezioni: a ogni strumento della banda corrisponde un file e un intervallo di pagine
create table public.piece_parts (
    id            uuid primary key default gen_random_uuid(),
    piece_id      uuid not null references public.pieces (id) on delete cascade,
    band_id       uuid not null references public.bands (id) on delete cascade,
    instrument_id uuid not null references public.instruments (id) on delete cascade,
    file_id       uuid references public.piece_files (id) on delete set null,
    page_from     int check (page_from is null or page_from >= 1),
    page_to       int check (page_to is null or page_to >= 1),
    created_at    timestamptz not null default now(),
    unique (piece_id, instrument_id),
    check (page_from is null or page_to is null or page_to >= page_from)
);
create index piece_parts_piece_idx on public.piece_parts (piece_id);

-- La banda dei file e delle sezioni e' sempre quella del brano; aggiorna anche la data di modifica
create or replace function public.set_piece_child_band()
returns trigger language plpgsql set search_path = public as $$
begin
    select p.band_id into new.band_id from public.pieces p where p.id = new.piece_id;
    if new.band_id is null then raise exception 'Brano non trovato'; end if;
    return new;
end;
$$;

create trigger piece_files_band before insert or update of piece_id on public.piece_files
for each row execute function public.set_piece_child_band();
create trigger piece_parts_band before insert or update of piece_id on public.piece_parts
for each row execute function public.set_piece_child_band();

create or replace function public.touch_piece()
returns trigger language plpgsql set search_path = public as $$
begin
    new.updated_at := now();
    new.band_id := old.band_id;   -- un brano non cambia banda
    return new;
end;
$$;
create trigger pieces_touch before update on public.pieces
for each row execute function public.touch_piece();

-- Lo strumento di una sezione deve essere della stessa banda del brano
create or replace function public.check_part_instrument()
returns trigger language plpgsql set search_path = public as $$
begin
    if not exists (select 1 from public.instruments i where i.id = new.instrument_id and i.band_id = new.band_id) then
        raise exception 'Lo strumento non appartiene alla banda del brano';
    end if;
    if new.file_id is not null and not exists (select 1 from public.piece_files f where f.id = new.file_id and f.piece_id = new.piece_id) then
        raise exception 'Il file non appartiene al brano';
    end if;
    return new;
end;
$$;
create trigger piece_parts_check after insert or update on public.piece_parts
for each row execute function public.check_part_instrument();
-- (il trigger di banda sopra scatta per primo: l'ordine dei trigger e' alfabetico)

-- Permessi (RLS)
alter table public.pieces enable row level security;
alter table public.piece_files enable row level security;
alter table public.piece_parts enable row level security;

create policy pieces_select on public.pieces for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1));
create policy pieces_write on public.pieces for all to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));

create policy piece_files_select on public.piece_files for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1));
create policy piece_files_write on public.piece_files for all to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));

create policy piece_parts_select on public.piece_parts for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1));
create policy piece_parts_write on public.piece_parts for all to authenticated
using (public.has_perm(band_id, 'repertoire', 2)) with check (public.has_perm(band_id, 'repertoire', 2));

grant select, insert, update, delete on public.pieces, public.piece_files, public.piece_parts to authenticated;

-- ---------------------------------------------------------------------
-- Storage: bucket privato "scores" (percorso: <id banda>/<id brano>/<file>.pdf), solo PDF, massimo 25 MB
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('scores', 'scores', false, 26214400, array['application/pdf'])
on conflict (id) do nothing;

create policy scores_select on storage.objects for select to authenticated
using (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 1));
create policy scores_insert on storage.objects for insert to authenticated
with check (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2));
create policy scores_update on storage.objects for update to authenticated
using (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2));
create policy scores_delete on storage.objects for delete to authenticated
using (bucket_id = 'scores' and public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2));


-- ---------------------------------------------------------------------
-- Parte: sezioni per pagina
-- ---------------------------------------------------------------------
-- Sezioni per pagina: uno strumento può avere più gruppi di pagine nello stesso brano
-- (es. pagine 3-4 e 9-10 dello stesso PDF), perché l'assegnazione si fa pagina per pagina.
-- Resta unico lo stesso intervallo nello stesso file.

alter table public.piece_parts drop constraint if exists piece_parts_piece_id_instrument_id_key;

alter table public.piece_parts
    add constraint piece_parts_intervallo_unico unique (piece_id, instrument_id, file_id, page_from, page_to);


-- ---------------------------------------------------------------------
-- Parte: rotazione pagine
-- ---------------------------------------------------------------------
-- Rotazione delle pagine di un PDF, decisa nell'editor delle sezioni (o rilevata dal riconoscimento).
-- Mappa "numero pagina" -> gradi in senso orario (90, 180, 270); le pagine non indicate restano come sono.

alter table public.piece_files
    add column if not exists page_rotations jsonb not null default '{}'::jsonb;


-- ---------------------------------------------------------------------
-- Parte: permesso strumenti
-- ---------------------------------------------------------------------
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


-- ---------------------------------------------------------------------
-- Parte: foto profilo
-- ---------------------------------------------------------------------
-- Foto profilo: cartella pubblica "avatars", una cartella per utente
-- (percorso: <id utente>/foto-....png). Massimo 1 MB, solo immagini.
-- Ognuno modifica solo la propria cartella; la foto compare anche nell'elenco dei membri.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

create policy avatars_select on storage.objects for select to authenticated
using (bucket_id = 'avatars');

create policy avatars_insert on storage.objects for insert to authenticated
with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create policy avatars_update on storage.objects for update to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create policy avatars_delete on storage.objects for delete to authenticated
using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- la vista dei membri espone anche la foto (colonna aggiunta in fondo)
create or replace view public.band_member_details with (security_invoker = true) as
select m.id, m.band_id, m.user_id, m.role, m.section, m.joined_at,
       p.full_name, p.phone,
       (select public.instrument_label(i.name, mi.part) from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_instrument,
       (select string_agg(public.instrument_label(i.name, mi.part), ', '
                          order by public.instrument_family_rank(i.family),
                                   lower(regexp_replace(i.name, '\s*\d+$', '')),
                                   coalesce(substring(i.name from '(\d+)$')::int, 0),
                                   mi.part)
          from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id) as instruments,
       (select i.icon from public.member_instruments mi
          join public.instruments i on i.id = mi.instrument_id
         where mi.member_id = m.id and mi.is_primary) as primary_icon,
       p.avatar_url
from public.band_members m
join public.profiles p on p.id = m.user_id;

grant select on public.band_member_details to authenticated;
