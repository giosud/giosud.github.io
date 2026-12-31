-- Conteggi delle presenze e passaggio del ruolo di amministratore (31 dicembre 2026)
-- Da eseguire nell'editor SQL di Supabase prima di pubblicare la versione 1.1.3.
-- Lo script si puo' rieseguire senza danni e non modifica i dati esistenti.

-- 1. L'app legge a pagine le presenze di una banda: l'indice le trova subito e gia' in ordine
create index if not exists event_members_band_idx on public.event_members (band_id, event_id, member_id);

-- 2. Il ruolo di amministratore cambia solo con transfer_band_admin.
-- La funzione gira come proprietario del database: dall'app (utente "authenticated") la modifica diretta resta vietata.
create or replace function public.protect_admin_role()
returns trigger
language plpgsql
set search_path = public
as $$
begin
    if (old.role = 'admin') <> (new.role = 'admin')
       and (current_user in ('authenticated', 'anon')
            or coalesce(current_setting('bandapp.transfer_admin', true), '') <> 'si') then
        raise exception 'Il ruolo di amministratore non puo'' essere modificato';
    end if;
    if new.band_id <> old.band_id or new.user_id <> old.user_id then
        raise exception 'Banda e utente di un membro non possono essere modificati';
    end if;
    return new;
end;
$$;

-- L'amministratore cede il ruolo a un membro della stessa banda e diventa membro
create or replace function public.transfer_band_admin(p_band_id uuid, p_member_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_me uuid;
    v_new public.band_members;
    v_band text;
begin
    -- blocca la riga: due passaggi contemporanei non possono sovrapporsi
    select id into v_me from public.band_members
    where band_id = p_band_id and user_id = auth.uid() and role = 'admin'
    for update;
    if v_me is null then
        raise exception 'Solo l''amministratore puo'' passare il ruolo';
    end if;

    select * into v_new from public.band_members
    where id = p_member_id and band_id = p_band_id
    for update;
    if v_new.id is null then
        raise exception 'Questa persona non fa parte della banda';
    end if;
    if v_new.role <> 'member' then
        raise exception 'Il ruolo si puo'' passare solo a un membro della banda';
    end if;

    -- la banda risulta del nuovo amministratore: chi cede il ruolo e poi esce non la vede piu'
    update public.bands set created_by = v_new.user_id where id = p_band_id returning name into v_band;

    -- prima si toglie e poi si assegna: la banda ha un solo amministratore
    perform set_config('bandapp.transfer_admin', 'si', true);
    update public.band_members set role = 'member' where id = v_me;
    update public.band_members set role = 'admin' where id = v_new.id;
    perform set_config('bandapp.transfer_admin', '', true);

    insert into public.notifications (user_id, band_id, title, body)
    values (v_new.user_id, p_band_id, 'Ora sei l''amministratore',
            'Ti è stato passato il ruolo di amministratore di ' || v_band || '.');
end;
$$;

revoke all on function public.transfer_band_admin(uuid, uuid) from public, anon;
grant execute on function public.transfer_band_admin(uuid, uuid) to authenticated;
