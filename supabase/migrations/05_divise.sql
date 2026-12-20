-- =====================================================================
-- BandApp - DIVISE: le divise della banda e la divisa di un evento.
-- Da eseguire dopo 04_bacheca.sql. Si puo' rieseguire senza problemi.
-- Permesso "uniforms" (Divise): livello 1 = vede le divise e i dettagli, livello 2 = crea, modifica
-- ed elimina le divise. L'amministratore ha sempre tutto. Membri e rinforzi partono con Lettura.
-- Ogni divisa ha un nome, una foto (una sola), le parti che la compongono e delle note.
-- Gli eventi che non sono prove possono avere una divisa (facoltativa).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Permesso: il nuovo valore "uniforms" per profili ed eccezioni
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

-- Lettura per i profili predefiniti Membro e Rinforzo delle bande gia' create.
-- Solo la prima volta, cosi' rieseguendo lo script non si annullano le scelte fatte poi dall'amministratore.
do $$
begin
    if to_regclass('public.uniforms') is null then
        insert into public.profile_permissions (profile_id, feature, level)
        select p.id, 'uniforms', 1 from public.permission_profiles p
        where p.default_for_role in ('member', 'reinforcement')
        on conflict do nothing;
    end if;
end;
$$;

-- Bande nuove: i profili predefiniti partono con le Divise in Lettura
create or replace function public.uniforms_permission_for_default_profiles()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    insert into public.profile_permissions (profile_id, feature, level) values (new.id, 'uniforms', 1) on conflict do nothing;
    return new;
end;
$$;
drop trigger if exists permission_profiles_uniforms on public.permission_profiles;
create trigger permission_profiles_uniforms after insert on public.permission_profiles
for each row when (new.default_for_role in ('member', 'reinforcement')) execute function public.uniforms_permission_for_default_profiles();

-- ---------------------------------------------------------------------
-- Tabella delle divise. "parts" e' un elenco ordinato: [{"name": "Cappello", "detail": "Shako nero"}, ...]
-- ---------------------------------------------------------------------
create table if not exists public.uniforms (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    name        text not null check (char_length(btrim(name)) between 1 and 80),
    occasion    text check (char_length(occasion) <= 120),     -- quando si usa, facoltativo
    notes       text check (char_length(notes) <= 2000),
    photo_url   text,
    parts       jsonb not null default '[]'::jsonb check (jsonb_typeof(parts) = 'array'),
    created_at  timestamptz not null default now()
);
create index if not exists uniforms_band_idx on public.uniforms (band_id, name);

alter table public.uniforms enable row level security;

drop policy if exists uniforms_select on public.uniforms;
create policy uniforms_select on public.uniforms for select to authenticated
using (public.has_perm(band_id, 'uniforms', 1));

drop policy if exists uniforms_insert on public.uniforms;
create policy uniforms_insert on public.uniforms for insert to authenticated
with check (public.has_perm(band_id, 'uniforms', 2));

drop policy if exists uniforms_update on public.uniforms;
create policy uniforms_update on public.uniforms for update to authenticated
using (public.has_perm(band_id, 'uniforms', 2))
with check (public.has_perm(band_id, 'uniforms', 2));

drop policy if exists uniforms_delete on public.uniforms;
create policy uniforms_delete on public.uniforms for delete to authenticated
using (public.has_perm(band_id, 'uniforms', 2));

grant select, insert, update, delete on public.uniforms to authenticated;

-- ---------------------------------------------------------------------
-- La divisa di un evento. Se si elimina la divisa, l'evento resta senza.
-- Le prove non hanno divisa; la divisa deve essere della stessa banda dell'evento.
-- ---------------------------------------------------------------------
alter table public.events add column if not exists uniform_id uuid references public.uniforms (id) on delete set null;
create index if not exists events_uniform_idx on public.events (uniform_id);

create or replace function public.events_check_uniform()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if new.uniform_id is null then return new; end if;
    if new.kind = 'rehearsal' then
        new.uniform_id := null;
    elsif not exists (select 1 from public.uniforms u where u.id = new.uniform_id and u.band_id = new.band_id) then
        raise exception 'La divisa non appartiene alla banda dell''evento';
    end if;
    return new;
end;
$$;
drop trigger if exists events_check_uniform on public.events;
create trigger events_check_uniform before insert or update of uniform_id, kind on public.events
for each row execute function public.events_check_uniform();

-- ---------------------------------------------------------------------
-- Foto della divisa: cartella pubblica "uniform-photos", un file per divisa
-- (percorso: <id banda>/<nome>.jpg). Massimo 1 MB, solo immagini.
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('uniform-photos', 'uniform-photos', true, 1048576, array['image/png', 'image/jpeg', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists uniform_photos_select on storage.objects;
create policy uniform_photos_select on storage.objects for select to authenticated
using (bucket_id = 'uniform-photos');

drop policy if exists uniform_photos_insert on storage.objects;
create policy uniform_photos_insert on storage.objects for insert to authenticated
with check (
    bucket_id = 'uniform-photos'
    and public.has_perm(((storage.foldername(name))[1])::uuid, 'uniforms', 2)
);

drop policy if exists uniform_photos_update on storage.objects;
create policy uniform_photos_update on storage.objects for update to authenticated
using (
    bucket_id = 'uniform-photos'
    and public.has_perm(((storage.foldername(name))[1])::uuid, 'uniforms', 2)
);

drop policy if exists uniform_photos_delete on storage.objects;
create policy uniform_photos_delete on storage.objects for delete to authenticated
using (
    bucket_id = 'uniform-photos'
    and public.has_perm(((storage.foldername(name))[1])::uuid, 'uniforms', 2)
);
