-- Conteggi delle presenze e piu' amministratori per banda (31 dicembre 2026)
-- Da eseguire nell'editor SQL di Supabase prima di pubblicare la versione 1.1.3.
-- Lo script si puo' rieseguire senza danni e non modifica i dati esistenti.

-- 1. L'app legge a pagine le presenze di una banda: l'indice le trova subito e gia' in ordine
create index if not exists event_members_band_idx on public.event_members (band_id, event_id, member_id);

-- 2. Una banda puo' avere piu' amministratori
drop index if exists public.band_members_one_admin;
-- prima stesura di questo script: il ruolo si cedeva invece di condividerlo
drop function if exists public.transfer_band_admin(uuid, uuid);

-- Il ruolo di amministratore cambia solo con promote_band_admin, demote_band_admin e leave_band_admin.
-- Le funzioni girano come proprietario del database: dall'app (utente "authenticated") la modifica diretta resta vietata.
create or replace function public.protect_admin_role()
returns trigger
language plpgsql
set search_path = public
as $$
begin
    if (old.role = 'admin') <> (new.role = 'admin')
       and (current_user in ('authenticated', 'anon')
            or coalesce(current_setting('bandapp.change_admin', true), '') <> 'si') then
        raise exception 'Il ruolo di amministratore non puo'' essere modificato';
    end if;
    if new.band_id <> old.band_id or new.user_id <> old.user_id then
        raise exception 'Banda e utente di un membro non possono essere modificati';
    end if;
    return new;
end;
$$;

-- Un amministratore nomina amministratore un altro membro della stessa banda e mantiene il proprio ruolo
create or replace function public.promote_band_admin(p_band_id uuid, p_member_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_new public.band_members;
    v_band text;
begin
    -- blocca la banda: nomine e rinunce contemporanee si eseguono una alla volta
    select name into v_band from public.bands where id = p_band_id for update;
    if not public.is_band_admin(p_band_id) then
        raise exception 'Solo un amministratore puo'' nominarne un altro';
    end if;

    select * into v_new from public.band_members
    where id = p_member_id and band_id = p_band_id
    for update;
    if v_new.id is null then
        raise exception 'Questa persona non fa parte della banda';
    end if;
    if v_new.role <> 'member' then
        raise exception 'Si puo'' nominare amministratore solo un membro della banda';
    end if;

    perform set_config('bandapp.change_admin', 'si', true);
    update public.band_members set role = 'admin' where id = v_new.id;
    perform set_config('bandapp.change_admin', '', true);

    insert into public.notifications (user_id, band_id, title, body)
    values (v_new.user_id, p_band_id, 'Ora sei amministratore',
            'Ora puoi gestire tutta la banda ' || v_band || '.');
end;
$$;

revoke all on function public.promote_band_admin(uuid, uuid) from public, anon;
grant execute on function public.promote_band_admin(uuid, uuid) to authenticated;

-- Un amministratore toglie il ruolo a un altro, che resta nella banda come membro.
-- Chi chiama resta amministratore, quindi la banda ne ha sempre almeno uno (per il proprio ruolo c'e' leave_band_admin)
create or replace function public.demote_band_admin(p_band_id uuid, p_member_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_old public.band_members;
    v_band text;
begin
    -- stesso blocco di promote_band_admin: due amministratori non possono togliersi il ruolo a vicenda nello stesso momento
    select name into v_band from public.bands where id = p_band_id for update;
    if not public.is_band_admin(p_band_id) then
        raise exception 'Solo un amministratore puo'' togliere il ruolo a un altro';
    end if;

    select * into v_old from public.band_members
    where id = p_member_id and band_id = p_band_id
    for update;
    if v_old.id is null then
        raise exception 'Questa persona non fa parte della banda';
    end if;
    if v_old.role <> 'admin' then
        raise exception 'Questa persona non e'' amministratore';
    end if;
    if v_old.user_id = v_uid then
        raise exception 'Per il tuo ruolo usa «Lascia il ruolo di amministratore»';
    end if;

    -- la banda creata da chi perde il ruolo passa a chi glielo toglie: se poi esce non la vede piu'
    update public.bands set created_by = v_uid where id = p_band_id and created_by = v_old.user_id;

    perform set_config('bandapp.change_admin', 'si', true);
    update public.band_members set role = 'member' where id = v_old.id;
    perform set_config('bandapp.change_admin', '', true);

    insert into public.notifications (user_id, band_id, title, body)
    values (v_old.user_id, p_band_id, 'Non sei più amministratore',
            'Ora sei un membro della banda ' || v_band || '.');
end;
$$;

revoke all on function public.demote_band_admin(uuid, uuid) from public, anon;
grant execute on function public.demote_band_admin(uuid, uuid) to authenticated;

-- Un amministratore lascia il proprio ruolo e diventa membro, solo se ne resta almeno un altro
create or replace function public.leave_band_admin(p_band_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_other uuid;
begin
    -- stesso blocco di promote_band_admin: due amministratori non possono lasciare insieme la banda senza nessuno
    perform 1 from public.bands where id = p_band_id for update;
    if not public.is_band_admin(p_band_id) then
        raise exception 'Non sei amministratore di questa banda';
    end if;

    select user_id into v_other from public.band_members
    where band_id = p_band_id and role = 'admin' and user_id <> v_uid
    order by joined_at limit 1;
    if v_other is null then
        raise exception 'Sei l''unico amministratore: nominane prima un altro';
    end if;

    -- la banda creata da chi lascia passa a un altro amministratore: se poi esce non la vede piu'
    update public.bands set created_by = v_other where id = p_band_id and created_by = v_uid;

    perform set_config('bandapp.change_admin', 'si', true);
    update public.band_members set role = 'member' where band_id = p_band_id and user_id = v_uid;
    perform set_config('bandapp.change_admin', '', true);
end;
$$;

revoke all on function public.leave_band_admin(uuid) from public, anon;
grant execute on function public.leave_band_admin(uuid) to authenticated;

-- 3. Eliminazione dell'account: come nello script 11, cambia solo il suggerimento per chi e' amministratore
create or replace function public.account_deletion_blocker()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_band text;
    v_items int;
begin
    if v_uid is null then
        return 'Devi aver fatto l''accesso per eliminare l''account.';
    end if;

    select b.name into v_band
    from public.band_members m join public.bands b on b.id = m.band_id
    where m.user_id = v_uid and m.role = 'admin'
    limit 1;
    if v_band is not null then
        return format('Sei amministratore di «%s»: per eliminare l''account lascia prima il ruolo dalla tua scheda in Banda, Membri (serve un altro amministratore) o elimina la banda.', v_band);
    end if;

    select count(*) into v_items
    from public.inventory_items i join public.band_members m on m.id = i.holder_member_id
    where m.user_id = v_uid;
    if v_items > 0 then
        return format('Hai ancora in prestito %s oggetti dell''inventario: restituiscili prima di eliminare l''account.', v_items);
    end if;

    if exists (
        select 1 from public.bands b
        where b.created_by = v_uid
          and not exists (select 1 from public.band_members m where m.band_id = b.id and m.role = 'admin')
    ) then
        return 'Una banda creata da te non ha un amministratore: contatta il supporto.';
    end if;

    return null;
end;
$$;

revoke all on function public.account_deletion_blocker() from public, anon;
grant execute on function public.account_deletion_blocker() to authenticated;

-- 4. Chi diventa amministratore, o lascia il ruolo, non rientra negli eventi futuri da cui era stato tolto:
-- l'aggiunta automatica vale solo per chi entra nella banda e per il rinforzo che diventa membro
create or replace function public.join_future_events()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.role in ('admin', 'member') and (tg_op = 'INSERT' or old.role = 'reinforcement') then
        insert into public.event_members (event_id, member_id, band_id)
        select e.id, new.id, new.band_id from public.events e
        where e.band_id = new.band_id and e.starts_at > now()
        on conflict do nothing;
    end if;
    return new;
end;
$$;
