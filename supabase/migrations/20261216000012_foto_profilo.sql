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
