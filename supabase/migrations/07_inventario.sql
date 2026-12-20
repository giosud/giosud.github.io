-- =====================================================================
-- BandApp - INVENTARIO: strumenti e materiale della banda, con i prestiti.
-- Da eseguire dopo 06_sondaggi.sql. Si puo' rieseguire senza problemi.
-- Permesso "inventory" (Inventario): nessuno = si vedono solo gli oggetti che si hanno
-- in prestito (vale per membri e rinforzi); 1 = si vede tutto l'inventario in sola lettura;
-- 2 = si crea, si modifica, si assegna, si sollecita, si registrano restituzioni.
-- Nessun profilo predefinito parte con un livello: l'amministratore lo assegna a chi vuole.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Permesso: il nuovo valore "inventory" per profili ed eccezioni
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

-- ---------------------------------------------------------------------
-- Tabelle
-- ---------------------------------------------------------------------
create table if not exists public.inventory_items (
    id                uuid primary key default gen_random_uuid(),
    band_id           uuid not null references public.bands (id) on delete cascade,
    name              text not null check (char_length(btrim(name)) between 1 and 120),
    category          text not null default 'altro' check (category in ('strumento', 'percussioni', 'leggii', 'altro')),
    kind              text not null default 'single' check (kind in ('single', 'quantity')),
    quantity          int check (quantity is null or quantity >= 0),
    serial            text check (serial is null or char_length(serial) <= 60),
    condition         text not null default 'buono' check (condition in ('ottimo', 'buono', 'da_riparare', 'in_riparazione', 'fuori_uso')),
    location          text check (location is null or char_length(location) <= 120),
    notes             text check (notes is null or char_length(notes) <= 1000),
    photo_url         text,
    holder_member_id  uuid references public.band_members (id) on delete set null,
    loan_since        date,
    reminded_at       timestamptz,        -- ultimo sollecito di restituzione
    reminder_note     text,
    created_at        timestamptz not null default now(),
    -- un oggetto a quantita' ha il numero e non si assegna; uno singolo non ha la quantita'
    constraint inventory_kind_check check (
        (kind = 'quantity' and quantity is not null and holder_member_id is null)
        or (kind = 'single' and quantity is null))
);
create index if not exists inventory_items_band_idx on public.inventory_items (band_id, name);
create index if not exists inventory_items_holder_idx on public.inventory_items (holder_member_id);

-- Storico dei prestiti (si compila da solo quando cambia l'assegnatario)
create table if not exists public.inventory_loans (
    id           uuid primary key default gen_random_uuid(),
    item_id      uuid not null references public.inventory_items (id) on delete cascade,
    band_id      uuid not null references public.bands (id) on delete cascade,
    member_id    uuid references public.band_members (id) on delete set null,
    member_name  text not null,
    start_date   date not null,
    end_date     date
);
create index if not exists inventory_loans_item_idx on public.inventory_loans (item_id, start_date desc);

-- Le notifiche dell'inventario aprono l'oggetto
alter table public.notifications add column if not exists inventory_item_id uuid references public.inventory_items (id) on delete cascade;

-- ---------------------------------------------------------------------
-- Controlli e storico sui prestiti
-- ---------------------------------------------------------------------
create or replace function public.inventory_before_write()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.holder_member_id is not null then
        if not exists (select 1 from public.band_members m where m.id = new.holder_member_id and m.band_id = new.band_id) then
            raise exception 'L''assegnatario deve far parte della banda';
        end if;
        if tg_op = 'INSERT' or new.holder_member_id is distinct from old.holder_member_id then
            new.loan_since := coalesce(new.loan_since, current_date);
            new.reminded_at := null;
            new.reminder_note := null;
        end if;
    else
        new.loan_since := null;
        new.reminded_at := null;
        new.reminder_note := null;
    end if;
    return new;
end;
$$;
drop trigger if exists inventory_before_write on public.inventory_items;
create trigger inventory_before_write before insert or update on public.inventory_items
for each row execute function public.inventory_before_write();

create or replace function public.inventory_after_write()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_name text; v_user uuid;
begin
    if tg_op = 'UPDATE' and new.holder_member_id is not distinct from old.holder_member_id then
        return new;
    end if;
    -- chiude il prestito aperto
    if tg_op = 'UPDATE' then
        update public.inventory_loans set end_date = current_date where item_id = new.id and end_date is null;
    end if;
    if new.holder_member_id is not null then
        select coalesce(nullif(btrim(pr.full_name), ''), 'Membro'), m.user_id into v_name, v_user
        from public.band_members m left join public.profiles pr on pr.id = m.user_id
        where m.id = new.holder_member_id;
        insert into public.inventory_loans (item_id, band_id, member_id, member_name, start_date)
        values (new.id, new.band_id, new.holder_member_id, coalesce(v_name, 'Membro'), new.loan_since);
        if v_user is not null then
            insert into public.notifications (user_id, band_id, inventory_item_id, title, body)
            values (v_user, new.band_id, new.id, 'Nuovo oggetto in prestito', 'Ti e'' stato assegnato: ' || new.name);
        end if;
    end if;
    return new;
end;
$$;
drop trigger if exists inventory_after_write on public.inventory_items;
create trigger inventory_after_write after insert or update on public.inventory_items
for each row execute function public.inventory_after_write();

-- ---------------------------------------------------------------------
-- Sicurezza a livello di riga: si vede tutto solo con il permesso, altrimenti solo i propri oggetti
-- ---------------------------------------------------------------------
alter table public.inventory_items enable row level security;
alter table public.inventory_loans enable row level security;

drop policy if exists inventory_items_select on public.inventory_items;
create policy inventory_items_select on public.inventory_items for select to authenticated
using (public.has_perm(band_id, 'inventory', 1) or holder_member_id = public.my_member_id(band_id));
drop policy if exists inventory_items_insert on public.inventory_items;
create policy inventory_items_insert on public.inventory_items for insert to authenticated
with check (public.has_perm(band_id, 'inventory', 2));
drop policy if exists inventory_items_update on public.inventory_items;
create policy inventory_items_update on public.inventory_items for update to authenticated
using (public.has_perm(band_id, 'inventory', 2)) with check (public.has_perm(band_id, 'inventory', 2));
drop policy if exists inventory_items_delete on public.inventory_items;
create policy inventory_items_delete on public.inventory_items for delete to authenticated
using (public.has_perm(band_id, 'inventory', 2));

drop policy if exists inventory_loans_select on public.inventory_loans;
create policy inventory_loans_select on public.inventory_loans for select to authenticated
using (public.has_perm(band_id, 'inventory', 1));

grant select, insert, update, delete on public.inventory_items to authenticated;
grant select on public.inventory_loans to authenticated;

-- ---------------------------------------------------------------------
-- Sollecito di restituzione (solo chi gestisce) e segnalazione di un problema (solo chi ha l'oggetto)
-- ---------------------------------------------------------------------
create or replace function public.inventory_remind(p_item_id uuid, p_note text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_item public.inventory_items; v_user uuid;
begin
    select * into v_item from public.inventory_items where id = p_item_id;
    if v_item.id is null or not public.has_perm(v_item.band_id, 'inventory', 2) then
        raise exception 'Non hai il permesso';
    end if;
    if v_item.holder_member_id is null then raise exception 'L''oggetto non e'' in prestito'; end if;
    update public.inventory_items
       set reminded_at = now(), reminder_note = nullif(btrim(coalesce(p_note, '')), '')
     where id = p_item_id;
    select m.user_id into v_user from public.band_members m where m.id = v_item.holder_member_id;
    if v_user is not null then
        insert into public.notifications (user_id, band_id, inventory_item_id, title, body)
        values (v_user, v_item.band_id, v_item.id, 'Restituzione richiesta',
                v_item.name || coalesce(': ' || nullif(btrim(coalesce(p_note, '')), ''), ''));
    end if;
end;
$$;

-- Ritorna quante persone sono state avvisate
create or replace function public.inventory_report_problem(p_item_id uuid, p_note text)
returns int language plpgsql security definer set search_path = public as $$
declare v_item public.inventory_items; v_who text; v_n int;
begin
    select * into v_item from public.inventory_items where id = p_item_id;
    if v_item.id is null or v_item.holder_member_id is distinct from public.my_member_id(v_item.band_id) then
        raise exception 'Puoi segnalare solo gli oggetti che hai in prestito';
    end if;
    if btrim(coalesce(p_note, '')) = '' then raise exception 'Scrivi qual e'' il problema'; end if;
    select coalesce(nullif(btrim(full_name), ''), 'Un membro') into v_who from public.profiles where id = auth.uid();
    insert into public.notifications (user_id, band_id, inventory_item_id, title, body)
    select m.user_id, v_item.band_id, v_item.id, 'Problema segnalato: ' || v_item.name,
           coalesce(v_who, 'Un membro') || ': ' || btrim(p_note)
    from public.band_members m
    where m.band_id = v_item.band_id and m.user_id is not null and public.member_level(m.id, 'inventory') >= 2;
    get diagnostics v_n = row_count;
    return v_n;
end;
$$;

revoke execute on function public.inventory_remind(uuid, text) from public, anon;
revoke execute on function public.inventory_report_problem(uuid, text) from public, anon;
grant execute on function public.inventory_remind(uuid, text) to authenticated;
grant execute on function public.inventory_report_problem(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- Foto dell'oggetto: cartella "inventory-photos", un file per oggetto
-- (percorso: <id banda>/<nome>.jpg). Massimo 1 MB, solo immagini.
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('inventory-photos', 'inventory-photos', true, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists inventory_photos_select on storage.objects;
create policy inventory_photos_select on storage.objects for select to authenticated
using (bucket_id = 'inventory-photos');

drop policy if exists inventory_photos_insert on storage.objects;
create policy inventory_photos_insert on storage.objects for insert to authenticated
with check (bucket_id = 'inventory-photos'
            and public.has_perm(((storage.foldername(name))[1])::uuid, 'inventory', 2));

drop policy if exists inventory_photos_update on storage.objects;
create policy inventory_photos_update on storage.objects for update to authenticated
using (bucket_id = 'inventory-photos'
       and public.has_perm(((storage.foldername(name))[1])::uuid, 'inventory', 2));

drop policy if exists inventory_photos_delete on storage.objects;
create policy inventory_photos_delete on storage.objects for delete to authenticated
using (bucket_id = 'inventory-photos'
       and public.has_perm(((storage.foldername(name))[1])::uuid, 'inventory', 2));
