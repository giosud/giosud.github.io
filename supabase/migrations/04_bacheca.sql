-- =====================================================================
-- BandApp - BACHECA: avvisi alla banda e messaggi automatici.
-- Da eseguire dopo 03_fase3.sql. Si puo' rieseguire senza problemi.
-- Permesso "board" (Bacheca): livello 1 = vede la bacheca, livello 2 = scrive gli avvisi,
-- li modifica o elimina e vede chi li ha letti. L'amministratore ha sempre tutto.
-- Ogni messaggio ha un pubblico: tutti, i convocati di un evento, una sezione o persone precise.
-- I rinforzi vedono solo i messaggi dei propri eventi, quelli rivolti a loro e il benvenuto.
-- Le notifiche esistenti non cambiano: qui si aggiungono solo quelle degli avvisi con "push".
-- =====================================================================

-- ---------------------------------------------------------------------
-- Permesso: Lettura per i profili predefiniti Membro e Rinforzo delle bande gia' create.
-- Solo la prima volta, cosi' rieseguendo lo script non si annullano le scelte fatte poi dall'amministratore.
-- ---------------------------------------------------------------------
do $$
begin
    if to_regclass('public.board_posts') is null then
        insert into public.profile_permissions (profile_id, feature, level)
        select p.id, 'board', 1 from public.permission_profiles p
        where p.default_for_role in ('member', 'reinforcement')
        on conflict do nothing;
    end if;
end;
$$;

-- Bande nuove: anche i rinforzi partono con la Bacheca in Lettura (i membri ce l'hanno gia', vedi handle_new_band)
create or replace function public.board_permission_for_reinforcements()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    insert into public.profile_permissions (profile_id, feature, level) values (new.id, 'board', 1) on conflict do nothing;
    return new;
end;
$$;
drop trigger if exists permission_profiles_board on public.permission_profiles;
create trigger permission_profiles_board after insert on public.permission_profiles
for each row when (new.default_for_role = 'reinforcement') execute function public.board_permission_for_reinforcements();

-- ---------------------------------------------------------------------
-- Tabelle
-- ---------------------------------------------------------------------
create table if not exists public.board_posts (
    id                uuid primary key default gen_random_uuid(),
    band_id           uuid not null references public.bands (id) on delete cascade,
    kind              text not null default 'notice'
                      check (kind in ('notice', 'event_new', 'event_updated', 'part_added', 'part_request_done', 'welcome')),
    author_member_id  uuid references public.band_members (id) on delete set null,   -- vuoto per i messaggi automatici
    title             text,
    body              text not null default '' check (char_length(body) <= 4000),
    event_id          uuid references public.events (id) on delete set null,
    piece_id          uuid references public.pieces (id) on delete cascade,
    instrument_id     uuid references public.instruments (id) on delete cascade,
    audience          text not null default 'all' check (audience in ('all', 'event', 'section', 'members')),
    audience_section  text,
    target_members    uuid[],
    pinned_until      timestamptz,
    push              boolean not null default false,
    created_at        timestamptz not null default now()
);
create index if not exists board_posts_band_idx on public.board_posts (band_id, created_at desc);
create index if not exists board_posts_event_idx on public.board_posts (event_id);

create table if not exists public.board_post_reads (
    post_id    uuid not null references public.board_posts (id) on delete cascade,
    member_id  uuid not null references public.band_members (id) on delete cascade,
    read_at    timestamptz not null default now(),
    primary key (post_id, member_id)
);
create index if not exists board_post_reads_member_idx on public.board_post_reads (member_id);

-- Le notifiche degli avvisi portano al messaggio della bacheca
alter table public.notifications add column if not exists post_id uuid references public.board_posts (id) on delete cascade;

-- ---------------------------------------------------------------------
-- Chi vede un messaggio
-- ---------------------------------------------------------------------
create or replace function public.board_post_visible(p public.board_posts)
returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_me public.band_members;
begin
    select * into v_me from public.band_members where band_id = p.band_id and user_id = auth.uid();
    if v_me.id is null or public.member_level(v_me.id, 'board') < 1 then return false; end if;

    -- gli avvisi li vede sempre chi li scrive e chi gestisce la bacheca
    if p.kind = 'notice' and (p.author_member_id = v_me.id or public.member_level(v_me.id, 'board') >= 2) then return true; end if;

    -- nuova parte: a chi suona quello strumento, se vede il brano e se la parte c'e' ancora
    if p.kind = 'part_added' then
        return public.is_my_instrument(p.instrument_id) and public.can_see_piece(p.piece_id)
           and exists (select 1 from public.piece_parts x
                       where x.piece_id = p.piece_id and x.instrument_id = p.instrument_id and x.page_from is not null);
    end if;

    if not coalesce(case p.audience
        when 'all'     then v_me.role <> 'reinforcement' or (p.event_id is not null and public.i_am_invited(p.event_id))
        when 'event'   then public.i_am_invited(p.event_id)
        when 'section' then lower(trim(v_me.section)) = lower(trim(p.audience_section))
        when 'members' then v_me.id = any (p.target_members)
    end, false) then return false; end if;

    -- messaggi su un brano: stesse regole di visibilita' del repertorio
    if p.piece_id is not null and not public.can_see_piece(p.piece_id) then return false; end if;
    return true;
end;
$$;
revoke execute on function public.board_post_visible(public.board_posts) from public, anon;
grant execute on function public.board_post_visible(public.board_posts) to authenticated;

-- A chi e' rivolto un avviso (tranne chi lo ha scritto). Uso interno: conteggi, push e "Ricorda".
create or replace function public.board_post_recipients(p_post_id uuid)
returns table (member_id uuid)
language sql stable security definer set search_path = public as $$
    select m.id
    from public.board_posts p
    join public.band_members m on m.band_id = p.band_id
    where p.id = p_post_id
      and m.id is distinct from p.author_member_id
      and case p.audience
            when 'all'     then m.role <> 'reinforcement'
                                or exists (select 1 from public.event_members em where em.event_id = p.event_id and em.member_id = m.id)
            when 'event'   then exists (select 1 from public.event_members em where em.event_id = p.event_id and em.member_id = m.id)
            when 'section' then lower(trim(m.section)) = lower(trim(p.audience_section))
            when 'members' then m.id = any (p.target_members)
          end
      and public.member_level(m.id, 'board') >= 1;
$$;
revoke execute on function public.board_post_recipients(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
-- Controlli sugli avvisi scritti dall'app
-- ---------------------------------------------------------------------
create or replace function public.board_post_before_write()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if tg_op = 'UPDATE' then
        -- si cambiano testo, pubblico, evento collegato ed evidenza: il resto rimane com'era
        new.band_id := old.band_id; new.kind := old.kind; new.push := old.push; new.created_at := old.created_at;
        if new.author_member_id is not null then new.author_member_id := old.author_member_id; end if;
    elsif new.kind = 'notice' and auth.uid() is not null then
        new.author_member_id := public.my_member_id(new.band_id);
        new.created_at := now();
    end if;
    if new.kind = 'notice' then
        if trim(new.body) = '' then raise exception 'Scrivi il testo dell''avviso'; end if;
        if new.event_id is not null and not exists (select 1 from public.events e where e.id = new.event_id and e.band_id = new.band_id) then
            raise exception 'L''evento non e'' di questa banda';
        end if;
        if new.audience = 'event' and new.event_id is null then raise exception 'Scegli l''evento dei convocati'; end if;
        if new.audience = 'section' and coalesce(trim(new.audience_section), '') = '' then raise exception 'Scegli la sezione'; end if;
    end if;
    return new;
end;
$$;
drop trigger if exists board_posts_bw on public.board_posts;
create trigger board_posts_bw before insert or update on public.board_posts
for each row execute function public.board_post_before_write();

-- Avviso con "Notifica sul telefono": una notifica per ogni destinatario (la push parte dal webhook esistente)
create or replace function public.board_post_notify()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    insert into public.notifications (user_id, band_id, event_id, post_id, title, body)
    select m.user_id, new.band_id, case when public.member_level(m.id, 'events') >= 1 then new.event_id end, new.id,
           'Avviso: ' || b.name, left(new.body, 180)
    from public.board_post_recipients(new.id) r
    join public.band_members m on m.id = r.member_id
    join public.bands b on b.id = new.band_id;
    return new;
end;
$$;
drop trigger if exists board_posts_notify on public.board_posts;
create trigger board_posts_notify after insert on public.board_posts
for each row when (new.kind = 'notice' and new.push) execute function public.board_post_notify();

-- ---------------------------------------------------------------------
-- Messaggi automatici
-- ---------------------------------------------------------------------

-- Nuovo evento. Per le prove ricorrenti, create tutte insieme, basta un messaggio solo (sulla prima).
create or replace function public.board_on_event()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.ends_at <= now() then return new; end if;
    if new.series_id is not null and exists (
        select 1 from public.board_posts p join public.events e on e.id = p.event_id
        where p.band_id = new.band_id and p.kind = 'event_new' and e.series_id = new.series_id and p.created_at > now() - interval '1 hour') then
        return new;
    end if;
    insert into public.board_posts (band_id, kind, title, body, event_id, audience)
    values (new.band_id, 'event_new', new.title,
            case when new.series_id is null then 'Nuovo evento in calendario.' else 'Nuove date in calendario: si ripete ogni settimana, le trovi tutte in Agenda.' end,
            new.id, 'event');
    return new;
end;
$$;
drop trigger if exists events_board on public.events;
create trigger events_board after insert on public.events
for each row execute function public.board_on_event();

-- Evento modificato con "Avvisa i membri": stesso pubblico dell'avviso (la creazione ha gia' il suo messaggio)
create or replace function public.board_on_event_notice()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_event public.events;
begin
    if new.kind <> 'updated' then return new; end if;
    select * into v_event from public.events where id = new.event_id;
    if v_event.id is null then return new; end if;
    insert into public.board_posts (band_id, kind, title, body, event_id, audience, target_members)
    values (v_event.band_id, 'event_updated', v_event.title,
            case new.audience
                when 'added'   then 'Sei tra i convocati.'
                when 'removed' then 'Non sei piu'' tra i convocati a "' || v_event.title || '" del '
                                    || to_char(v_event.starts_at at time zone 'Europe/Rome', 'DD/MM/YYYY') || '.'
                else case when coalesce(new.changes, '') = '' then 'L''evento e'' stato modificato.' else 'Cambiato: ' || new.changes || '.' end
            end,
            case when new.audience = 'removed' then null else v_event.id end,   -- chi e' stato tolto non puo' aprire l'evento
            case when new.audience = 'all' then 'event' else 'members' end,
            case when new.audience = 'all' then null else new.target_members end);
    return new;
end;
$$;
drop trigger if exists event_notices_board on public.event_notices;
create trigger event_notices_board after insert on public.event_notices
for each row execute function public.board_on_event_notice();

-- Evento eliminato: spariscono i suoi messaggi automatici; gli avvisi scritti a mano restano a chi era convocato
create or replace function public.board_on_event_delete()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    delete from public.board_posts where event_id = old.id and kind <> 'notice';
    update public.board_posts
       set audience = 'members', event_id = null,
           target_members = array(select em.member_id from public.event_members em where em.event_id = old.id)
     where event_id = old.id and audience = 'event';
    return old;
end;
$$;
drop trigger if exists events_board_delete on public.events;
create trigger events_board_delete before delete on public.events
for each row execute function public.board_on_event_delete();

-- Nuove pagine per uno strumento: un solo messaggio per brano e strumento ogni 10 minuti
create or replace function public.board_on_part()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.file_id is null or new.page_from is null then return new; end if;
    if exists (select 1 from public.board_posts p
               where p.band_id = new.band_id and p.kind = 'part_added' and p.piece_id = new.piece_id
                 and p.instrument_id = new.instrument_id and p.created_at > now() - interval '10 minutes') then
        return new;
    end if;
    insert into public.board_posts (band_id, kind, title, body, piece_id, instrument_id, audience)
    select new.band_id, 'part_added', pc.title, 'Caricata la parte di ' || i.name || '.', new.piece_id, new.instrument_id, 'members'
    from public.pieces pc, public.instruments i
    where pc.id = new.piece_id and i.id = new.instrument_id;
    return new;
end;
$$;
drop trigger if exists piece_parts_board on public.piece_parts;
create trigger piece_parts_board after insert on public.piece_parts
for each row execute function public.board_on_part();

-- Richiesta di parte chiusa a mano con "Fatto": messaggio a chi l'aveva fatta.
-- Se invece la parte e' stata caricata c'e' gia' il messaggio qui sopra.
create or replace function public.board_on_part_request()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if old.status = 'open' and new.status = 'done' and not exists (
        select 1 from public.piece_parts x where x.piece_id = new.piece_id and x.instrument_id = new.instrument_id and x.page_from is not null) then
        insert into public.board_posts (band_id, kind, title, body, piece_id, instrument_id, audience, target_members)
        select new.band_id, 'part_request_done', pc.title, 'La tua richiesta per ' || i.name || ' e'' stata gestita.',
               new.piece_id, new.instrument_id, 'members', array[new.member_id]
        from public.pieces pc, public.instruments i
        where pc.id = new.piece_id and i.id = new.instrument_id;
    end if;
    return new;
end;
$$;
drop trigger if exists part_requests_board on public.part_requests;
create trigger part_requests_board after update on public.part_requests
for each row execute function public.board_on_part_request();

-- Benvenuto a chi entra nella banda (non a chi la crea)
create or replace function public.board_on_member()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.role = 'admin' then return new; end if;
    insert into public.board_posts (band_id, kind, title, body, audience, target_members)
    select new.band_id, 'welcome', 'Benvenuto in ' || b.name || '!',
           case when new.role = 'reinforcement'
                then 'Qui trovi gli eventi a cui sei convocato, le tue parti e gli avvisi.'
                else 'Qui trovi gli avvisi della banda, i prossimi eventi e le tue parti. Controlla i tuoi strumenti nel profilo.' end,
           'members', array[new.id]
    from public.bands b where b.id = new.band_id;
    return new;
end;
$$;
drop trigger if exists band_members_board on public.band_members;
create trigger band_members_board after insert on public.band_members
for each row execute function public.board_on_member();

-- ---------------------------------------------------------------------
-- Permessi (RLS)
-- ---------------------------------------------------------------------
alter table public.board_posts enable row level security;
alter table public.board_post_reads enable row level security;

drop policy if exists board_posts_select on public.board_posts;
create policy board_posts_select on public.board_posts for select to authenticated
using (public.board_post_visible(board_posts));

drop policy if exists board_posts_insert on public.board_posts;
create policy board_posts_insert on public.board_posts for insert to authenticated
with check (kind = 'notice' and public.has_perm(band_id, 'board', 2) and author_member_id = public.my_member_id(band_id));

drop policy if exists board_posts_update on public.board_posts;
create policy board_posts_update on public.board_posts for update to authenticated
using (kind = 'notice' and public.has_perm(band_id, 'board', 2))
with check (kind = 'notice' and public.has_perm(band_id, 'board', 2));

drop policy if exists board_posts_delete on public.board_posts;
create policy board_posts_delete on public.board_posts for delete to authenticated
using (kind = 'notice' and public.has_perm(band_id, 'board', 2));

drop policy if exists board_post_reads_select on public.board_post_reads;
create policy board_post_reads_select on public.board_post_reads for select to authenticated
using (exists (select 1 from public.band_members m where m.id = member_id
               and (m.user_id = auth.uid() or public.has_perm(m.band_id, 'board', 2))));

-- ognuno registra solo le proprie letture, e solo dei messaggi che vede
drop policy if exists board_post_reads_insert on public.board_post_reads;
create policy board_post_reads_insert on public.board_post_reads for insert to authenticated
with check (exists (select 1 from public.board_posts p where p.id = post_id and public.my_member_id(p.band_id) = member_id));

grant select, insert, update, delete on public.board_posts to authenticated;
grant select, insert on public.board_post_reads to authenticated;

-- ---------------------------------------------------------------------
-- Funzioni usate dall'app
-- ---------------------------------------------------------------------

-- La bacheca: prima gli avvisi in evidenza, poi i piu' recenti, con autore, evento e (per chi gestisce) le letture
create or replace function public.board_feed(p_band_id uuid, p_limit int default 20, p_offset int default 0, p_post_id uuid default null)
returns table (
    id uuid, band_id uuid, kind text, title text, body text, created_at timestamptz,
    pinned boolean, pinned_until timestamptz, push boolean,
    audience text, audience_section text,
    author_member_id uuid, author_name text, author_role text, author_avatar text,
    event_id uuid, event_title text, event_starts_at timestamptz, event_ends_at timestamptz, event_location text, my_response text,
    piece_id uuid, piece_title text, instrument_id uuid, instrument_name text,
    is_read boolean, recipients int, readers int)
language sql stable security definer set search_path = public as $$
    with me as (select public.my_member_id(p_band_id) as id, public.has_perm(p_band_id, 'board', 2) as manager),
    posts as (
        select p.*, coalesce(p.pinned_until > now(), false) as is_pinned
        from public.board_posts p
        where p.band_id = p_band_id
          and (p_post_id is null or p.id = p_post_id)
          and public.board_post_visible(p)
        order by coalesce(p.pinned_until > now(), false) desc, p.created_at desc
        limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)
    )
    select p.id, p.band_id, p.kind, p.title, p.body, p.created_at, p.is_pinned, p.pinned_until, p.push,
           p.audience, p.audience_section,
           p.author_member_id, pr.full_name, am.role::text, pr.avatar_url,
           e.id, e.title, e.starts_at, e.ends_at, e.location,
           (select em.response from public.event_members em where em.event_id = e.id and em.member_id = me.id),
           p.piece_id, pc.title, p.instrument_id, i.name,
           exists (select 1 from public.board_post_reads r where r.post_id = p.id and r.member_id = me.id),
           case when me.manager and p.kind = 'notice' then c.total end,
           case when me.manager and p.kind = 'notice' then c.seen end
    from posts p
    cross join me
    left join public.band_members am on am.id = p.author_member_id
    left join public.profiles pr on pr.id = am.user_id
    left join public.events e on e.id = p.event_id
    left join public.pieces pc on pc.id = p.piece_id
    left join public.instruments i on i.id = p.instrument_id
    left join lateral (
        select count(*)::int as total, count(r.member_id)::int as seen
        from public.board_post_recipients(p.id) t
        left join public.board_post_reads r on r.post_id = p.id and r.member_id = t.member_id
        where me.manager and p.kind = 'notice') c on true
    order by p.is_pinned desc, p.created_at desc;
$$;
revoke execute on function public.board_feed(uuid, int, int, uuid) from public, anon;
grant execute on function public.board_feed(uuid, int, int, uuid) to authenticated;

-- Registra come letti i messaggi comparsi sullo schermo
create or replace function public.mark_board_read(p_post_ids uuid[])
returns void
language sql security definer set search_path = public as $$
    insert into public.board_post_reads (post_id, member_id)
    select p.id, public.my_member_id(p.band_id)
    from public.board_posts p
    where p.id = any (p_post_ids) and public.board_post_visible(p)
    on conflict do nothing;
$$;
revoke execute on function public.mark_board_read(uuid[]) from public, anon;
grant execute on function public.mark_board_read(uuid[]) to authenticated;

-- Chi ha visto l'avviso e chi non ancora (solo per chi gestisce la bacheca)
create or replace function public.board_post_readers(p_post_id uuid)
returns table (member_id uuid, full_name text, avatar_url text, read_at timestamptz)
language sql stable security definer set search_path = public as $$
    select m.id, pr.full_name, pr.avatar_url, r.read_at
    from public.board_posts p
    cross join lateral public.board_post_recipients(p.id) t
    join public.band_members m on m.id = t.member_id
    join public.profiles pr on pr.id = m.user_id
    left join public.board_post_reads r on r.post_id = p.id and r.member_id = m.id
    where p.id = p_post_id and p.kind = 'notice' and public.has_perm(p.band_id, 'board', 2)
    order by (r.read_at is null), r.read_at desc, lower(pr.full_name);
$$;
revoke execute on function public.board_post_readers(uuid) from public, anon;
grant execute on function public.board_post_readers(uuid) to authenticated;

-- "Ricorda": nuova notifica (con push) a chi non ha ancora letto. Restituisce a quante persone e' andata.
create or replace function public.remind_board_post(p_post_id uuid)
returns int
language plpgsql security definer set search_path = public as $$
declare v_post public.board_posts; n int;
begin
    select * into v_post from public.board_posts where id = p_post_id and kind = 'notice';
    if v_post.id is null or not public.has_perm(v_post.band_id, 'board', 2) then
        raise exception 'Non hai il permesso di gestire la bacheca';
    end if;
    insert into public.notifications (user_id, band_id, event_id, post_id, title, body)
    select m.user_id, v_post.band_id, case when public.member_level(m.id, 'events') >= 1 then v_post.event_id end, v_post.id,
           'Da leggere: avviso di ' || b.name, left(v_post.body, 180)
    from public.board_post_recipients(p_post_id) t
    join public.band_members m on m.id = t.member_id
    join public.bands b on b.id = v_post.band_id
    where not exists (select 1 from public.board_post_reads r where r.post_id = p_post_id and r.member_id = t.member_id);
    get diagnostics n = row_count;
    return n;
end;
$$;
revoke execute on function public.remind_board_post(uuid) from public, anon;
grant execute on function public.remind_board_post(uuid) to authenticated;
