-- =====================================================================
-- BandApp - Chi e' convocato a un evento vede i brani della sua scaletta
-- (anche senza il permesso Repertorio): titolo, file e sezioni, in sola lettura.
-- Si puo' rieseguire senza problemi. Da eseguire dopo 20261216000018_notifiche_modifiche.sql.
-- =====================================================================

-- Il brano e' nella scaletta di un evento a cui partecipo (e posso leggere gli eventi)
create or replace function public.piece_in_my_event(p_piece_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
    select exists (
        select 1
        from public.event_pieces ep
        join public.event_members em on em.event_id = ep.event_id
        join public.band_members bm on bm.id = em.member_id
        join public.pieces p on p.id = ep.piece_id
        where ep.piece_id = p_piece_id
          and bm.user_id = auth.uid()
          and public.has_perm(p.band_id, 'events', 1)
    );
$$;
revoke execute on function public.piece_in_my_event(uuid) from public, anon;
grant execute on function public.piece_in_my_event(uuid) to authenticated;

drop policy if exists pieces_select on public.pieces;
create policy pieces_select on public.pieces for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(id));

drop policy if exists piece_files_select on public.piece_files;
create policy piece_files_select on public.piece_files for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(piece_id));

drop policy if exists piece_parts_select on public.piece_parts;
create policy piece_parts_select on public.piece_parts for select to authenticated
using (public.has_perm(band_id, 'repertoire', 1) or public.piece_in_my_event(piece_id));

-- percorso dei PDF: <id banda>/<id brano>/<file>.pdf
drop policy if exists scores_select on storage.objects;
create policy scores_select on storage.objects for select to authenticated
using (bucket_id = 'scores' and (
    public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 1)
    or public.piece_in_my_event(((storage.foldername(name))[2])::uuid)));
