-- =====================================================================
-- BandApp - SONDAGGI: domande alla banda con risposte da scegliere.
-- Da eseguire dopo 05_divise.sql. Si puo' rieseguire senza problemi.
-- I sondaggi sono solo per l'amministratore e i MEMBRI: i rinforzi non li vedono.
-- Permesso "polls" (Sondaggi): livello 1 = vede e risponde, livello 2 = crea, chiude, elimina
-- e vede sempre i risultati. Ogni sondaggio ha un flag: se "results_visible" e' falso i risultati
-- li vedono solo l'amministratore e chi ha il permesso in Gestione.
-- Risposte: si scrivono solo con la funzione cast_vote; i risultati si leggono con poll_results,
-- cosi' un sondaggio anonimo non mostra mai chi ha scelto cosa.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Permesso: il nuovo valore "polls" per profili ed eccezioni
-- ---------------------------------------------------------------------
alter table public.profile_permissions drop constraint if exists profile_permissions_feature_check;
alter table public.profile_permissions add constraint profile_permissions_feature_check
    check (feature in ('band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory'));

alter table public.member_permissions drop constraint if exists member_permissions_feature_check;
alter table public.member_permissions add constraint member_permissions_feature_check
    check (feature in ('band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory'));

create or replace function public.my_permissions(p_band_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(public.my_member_id(p_band_id), f.feature)
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory']) as f(feature)
    where public.is_band_member(p_band_id);
$$;

create or replace function public.member_effective_permissions(p_member_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(p_member_id, f.feature)
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory']) as f(feature)
    where exists (select 1 from public.band_members m
                  where m.id = p_member_id
                    and (m.user_id = auth.uid() or public.is_band_admin(m.band_id)));
$$;

-- Lettura per il profilo predefinito Membro delle bande gia' create (i rinforzi non hanno i sondaggi).
-- Solo la prima volta, cosi' rieseguendo lo script non si annullano le scelte fatte poi dall'amministratore.
do $$
begin
    if to_regclass('public.polls') is null then
        insert into public.profile_permissions (profile_id, feature, level)
        select p.id, 'polls', 1 from public.permission_profiles p
        where p.default_for_role = 'member'
        on conflict do nothing;
    end if;
end;
$$;

-- Bande nuove: il profilo Membro parte con i Sondaggi in Lettura
create or replace function public.polls_permission_for_member_profile()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    insert into public.profile_permissions (profile_id, feature, level) values (new.id, 'polls', 1) on conflict do nothing;
    return new;
end;
$$;
drop trigger if exists permission_profiles_polls on public.permission_profiles;
create trigger permission_profiles_polls after insert on public.permission_profiles
for each row when (new.default_for_role = 'member') execute function public.polls_permission_for_member_profile();

-- ---------------------------------------------------------------------
-- Chi puo' vedere e chi puo' gestire i sondaggi (mai i rinforzi, qualunque permesso abbiano)
-- ---------------------------------------------------------------------
create or replace function public.can_see_polls(p_band_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (select 1 from public.band_members m
                   where m.band_id = p_band_id and m.user_id = auth.uid()
                     and m.role in ('admin', 'member')
                     and public.member_level(m.id, 'polls') >= 1);
$$;

create or replace function public.can_manage_polls(p_band_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
    select exists (select 1 from public.band_members m
                   where m.band_id = p_band_id and m.user_id = auth.uid()
                     and m.role in ('admin', 'member')
                     and public.member_level(m.id, 'polls') >= 2);
$$;

-- ---------------------------------------------------------------------
-- Tabelle
-- ---------------------------------------------------------------------
create table if not exists public.polls (
    id                uuid primary key default gen_random_uuid(),
    band_id           uuid not null references public.bands (id) on delete cascade,
    question          text not null check (char_length(btrim(question)) between 1 and 300),
    multiple          boolean not null default false,     -- piu' risposte possibili
    anonymous         boolean not null default false,     -- nessuno vede chi ha scelto cosa
    results_visible   boolean not null default false,     -- i membri vedono i risultati
    closes_at         timestamptz,                        -- scadenza facoltativa
    closed_at         timestamptz,                        -- chiuso a mano
    author_member_id  uuid references public.band_members (id) on delete set null,
    created_at        timestamptz not null default now()
);
create index if not exists polls_band_idx on public.polls (band_id, created_at desc);

create table if not exists public.poll_options (
    id        uuid primary key default gen_random_uuid(),
    poll_id   uuid not null references public.polls (id) on delete cascade,
    band_id   uuid not null references public.bands (id) on delete cascade,
    label     text not null check (char_length(btrim(label)) between 1 and 150),
    position  int not null default 0
);
create index if not exists poll_options_poll_idx on public.poll_options (poll_id, position);

create table if not exists public.poll_votes (
    poll_id    uuid not null references public.polls (id) on delete cascade,
    option_id  uuid not null references public.poll_options (id) on delete cascade,
    member_id  uuid not null references public.band_members (id) on delete cascade,
    band_id    uuid not null references public.bands (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (option_id, member_id)
);
create index if not exists poll_votes_member_idx on public.poll_votes (poll_id, member_id);

-- Le notifiche dei sondaggi portano alla pagina del sondaggio
alter table public.notifications add column if not exists poll_id uuid references public.polls (id) on delete cascade;

-- ---------------------------------------------------------------------
-- Sicurezza a livello di riga
-- ---------------------------------------------------------------------
alter table public.polls enable row level security;
alter table public.poll_options enable row level security;
alter table public.poll_votes enable row level security;

drop policy if exists polls_select on public.polls;
create policy polls_select on public.polls for select to authenticated using (public.can_see_polls(band_id));
drop policy if exists polls_insert on public.polls;
create policy polls_insert on public.polls for insert to authenticated
with check (public.can_manage_polls(band_id) and author_member_id = public.my_member_id(band_id));
drop policy if exists polls_update on public.polls;
create policy polls_update on public.polls for update to authenticated
using (public.can_manage_polls(band_id)) with check (public.can_manage_polls(band_id));
drop policy if exists polls_delete on public.polls;
create policy polls_delete on public.polls for delete to authenticated using (public.can_manage_polls(band_id));

drop policy if exists poll_options_select on public.poll_options;
create policy poll_options_select on public.poll_options for select to authenticated using (public.can_see_polls(band_id));
drop policy if exists poll_options_insert on public.poll_options;
create policy poll_options_insert on public.poll_options for insert to authenticated
with check (public.can_manage_polls(band_id)
            and exists (select 1 from public.polls p where p.id = poll_id and p.band_id = poll_options.band_id));
drop policy if exists poll_options_update on public.poll_options;
create policy poll_options_update on public.poll_options for update to authenticated
using (public.can_manage_polls(band_id)) with check (public.can_manage_polls(band_id));
drop policy if exists poll_options_delete on public.poll_options;
create policy poll_options_delete on public.poll_options for delete to authenticated using (public.can_manage_polls(band_id));

-- Ognuno legge solo le proprie risposte; le risposte si scrivono solo con cast_vote
drop policy if exists poll_votes_select on public.poll_votes;
create policy poll_votes_select on public.poll_votes for select to authenticated
using (member_id = public.my_member_id(band_id) and public.can_see_polls(band_id));

grant select, insert, update, delete on public.polls to authenticated;
grant select, insert, update, delete on public.poll_options to authenticated;
grant select on public.poll_votes to authenticated;

-- ---------------------------------------------------------------------
-- Rispondere: sostituisce le risposte precedenti, finche' il sondaggio e' aperto
-- ---------------------------------------------------------------------
create or replace function public.cast_vote(p_poll_id uuid, p_option_ids uuid[])
returns void language plpgsql security definer set search_path = public as $$
declare
    v_poll   public.polls;
    v_member uuid;
    v_ids    uuid[];
begin
    select * into v_poll from public.polls where id = p_poll_id;
    if v_poll.id is null or not public.can_see_polls(v_poll.band_id) then
        raise exception 'Sondaggio non disponibile';
    end if;
    if v_poll.closed_at is not null or (v_poll.closes_at is not null and v_poll.closes_at <= now()) then
        raise exception 'Il sondaggio e'' chiuso';
    end if;
    select array(select distinct x from unnest(coalesce(p_option_ids, '{}')) as x) into v_ids;
    if cardinality(v_ids) = 0 then raise exception 'Scegli almeno una risposta'; end if;
    if not v_poll.multiple and cardinality(v_ids) > 1 then raise exception 'Scegli una sola risposta'; end if;
    if exists (select 1 from unnest(v_ids) as x
               where not exists (select 1 from public.poll_options o where o.id = x and o.poll_id = p_poll_id)) then
        raise exception 'Risposta non valida';
    end if;
    v_member := public.my_member_id(v_poll.band_id);
    delete from public.poll_votes where poll_id = p_poll_id and member_id = v_member;
    insert into public.poll_votes (poll_id, option_id, member_id, band_id)
    select p_poll_id, x, v_member, v_poll.band_id from unnest(v_ids) as x;
end;
$$;

-- ---------------------------------------------------------------------
-- Risultati: per risposta il numero di voti e, se il sondaggio non e' anonimo, i nomi
-- ---------------------------------------------------------------------
create or replace function public.poll_results(p_poll_id uuid)
returns table (option_id uuid, votes int, voters text[])
language plpgsql stable security definer set search_path = public as $$
declare v_poll public.polls;
begin
    select * into v_poll from public.polls where id = p_poll_id;
    if v_poll.id is null or not public.can_see_polls(v_poll.band_id) then
        raise exception 'Sondaggio non disponibile';
    end if;
    if not (v_poll.results_visible or public.can_manage_polls(v_poll.band_id)) then
        raise exception 'I risultati non sono visibili';
    end if;
    return query
    select o.id,
           count(v.member_id)::int,
           case when v_poll.anonymous then null
                else array_agg(coalesce(nullif(btrim(pr.full_name), ''), 'Membro') order by pr.full_name) filter (where v.member_id is not null) end
    from public.poll_options o
    left join public.poll_votes v on v.option_id = o.id
    left join public.band_members m on m.id = v.member_id
    left join public.profiles pr on pr.id = m.user_id
    where o.poll_id = p_poll_id
    group by o.id, o.position
    order by o.position;
end;
$$;

-- Quanti hanno risposto, per i sondaggi di cui l'utente puo' vedere i risultati
create or replace function public.poll_stats(p_band_id uuid)
returns table (poll_id uuid, eligible int, voted int)
language sql stable security definer set search_path = public as $$
    select p.id,
           (select count(*)::int from public.band_members m
             where m.band_id = p.band_id and m.role in ('admin', 'member') and public.member_level(m.id, 'polls') >= 1),
           (select count(distinct v.member_id)::int from public.poll_votes v where v.poll_id = p.id)
    from public.polls p
    where p.band_id = p_band_id
      and public.can_see_polls(p.band_id)
      and (p.results_visible or public.can_manage_polls(p.band_id));
$$;

-- Chi non ha ancora risposto: solo per chi gestisce e mai nei sondaggi anonimi
create or replace function public.poll_missing(p_poll_id uuid)
returns table (member_id uuid, full_name text)
language plpgsql stable security definer set search_path = public as $$
declare v_poll public.polls;
begin
    select * into v_poll from public.polls where id = p_poll_id;
    if v_poll.id is null or not public.can_manage_polls(v_poll.band_id) then
        raise exception 'Non hai il permesso';
    end if;
    if v_poll.anonymous then return; end if;
    return query
    select m.id, coalesce(nullif(btrim(pr.full_name), ''), 'Membro')
    from public.band_members m
    left join public.profiles pr on pr.id = m.user_id
    where m.band_id = v_poll.band_id and m.role in ('admin', 'member') and public.member_level(m.id, 'polls') >= 1
      and not exists (select 1 from public.poll_votes v where v.poll_id = p_poll_id and v.member_id = m.id)
    order by 2;
end;
$$;

-- Avvisa la banda del nuovo sondaggio (p_only_missing = false) o ricorda a chi non ha risposto (true).
-- Ritorna quante persone sono state avvisate.
create or replace function public.poll_notify(p_poll_id uuid, p_only_missing boolean default false)
returns int language plpgsql security definer set search_path = public as $$
declare
    v_poll public.polls;
    v_n    int;
begin
    select * into v_poll from public.polls where id = p_poll_id;
    if v_poll.id is null or not public.can_manage_polls(v_poll.band_id) then
        raise exception 'Non hai il permesso';
    end if;
    if v_poll.closed_at is not null or (v_poll.closes_at is not null and v_poll.closes_at <= now()) then
        raise exception 'Il sondaggio e'' chiuso';
    end if;
    insert into public.notifications (user_id, band_id, poll_id, title, body)
    select m.user_id, v_poll.band_id, v_poll.id,
           case when p_only_missing then 'Ricordati di rispondere al sondaggio' else 'Nuovo sondaggio' end,
           v_poll.question
    from public.band_members m
    where m.band_id = v_poll.band_id and m.role in ('admin', 'member') and public.member_level(m.id, 'polls') >= 1
      and m.id is distinct from (case when p_only_missing then null else v_poll.author_member_id end)
      and (not p_only_missing or not exists (select 1 from public.poll_votes v where v.poll_id = p_poll_id and v.member_id = m.id));
    get diagnostics v_n = row_count;
    return v_n;
end;
$$;

revoke execute on function public.cast_vote(uuid, uuid[]) from public, anon;
revoke execute on function public.poll_results(uuid) from public, anon;
revoke execute on function public.poll_stats(uuid) from public, anon;
revoke execute on function public.poll_missing(uuid) from public, anon;
revoke execute on function public.poll_notify(uuid, boolean) from public, anon;
revoke execute on function public.can_see_polls(uuid) from public, anon;
revoke execute on function public.can_manage_polls(uuid) from public, anon;
grant execute on function public.cast_vote(uuid, uuid[]) to authenticated;
grant execute on function public.poll_results(uuid) to authenticated;
grant execute on function public.poll_stats(uuid) to authenticated;
grant execute on function public.poll_missing(uuid) to authenticated;
grant execute on function public.poll_notify(uuid, boolean) to authenticated;
grant execute on function public.can_see_polls(uuid) to authenticated;
grant execute on function public.can_manage_polls(uuid) to authenticated;
