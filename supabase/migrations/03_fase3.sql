-- =====================================================================
-- BandApp - FASE 3: visibilita' dei brani in base all'evento.
-- Da eseguire dopo 02_fase2.sql. Si puo' rieseguire senza problemi.
-- Chi non gestisce il repertorio (membri e rinforzi) vede un brano solo se:
--   * il brano e' condiviso con "Tutti i membri" (share_mode = 'all'), oppure
--   * e' "Collegato a un evento" (share_mode = 'events', il valore predefinito) ed e' nella scaletta di un
--     evento a cui e' convocato e che NON e' ancora concluso (fino all'ora di fine);
--   * "Solo chi gestisce il repertorio" (share_mode = 'none'): mai.
-- Chi gestisce il repertorio (livello 2) vede sempre tutto.
-- =====================================================================

-- Il brano e' nella scaletta di un evento non ancora concluso a cui partecipo (e posso leggere gli eventi)
create or replace function public.piece_in_my_event(p_piece_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
    select exists (
        select 1
        from public.event_pieces ep
        join public.events e on e.id = ep.event_id
        join public.event_members em on em.event_id = ep.event_id
        join public.band_members bm on bm.id = em.member_id
        where ep.piece_id = p_piece_id
          and bm.user_id = auth.uid()
          and e.ends_at > now()
          and public.has_perm(e.band_id, 'events', 1)
    );
$$;
revoke execute on function public.piece_in_my_event(uuid) from public, anon;
grant execute on function public.piece_in_my_event(uuid) to authenticated;

-- Posso vedere questo brano? (usata da file, parti e PDF)
create or replace function public.can_see_piece(p_piece_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
    select exists (
        select 1 from public.pieces p
        where p.id = p_piece_id
          and (public.has_perm(p.band_id, 'repertoire', 2)
               or (p.share_mode = 'all' and public.has_perm(p.band_id, 'repertoire', 1))
               or (p.share_mode = 'events' and public.piece_in_my_event(p.id)))
    );
$$;
revoke execute on function public.can_see_piece(uuid) from public, anon;
grant execute on function public.can_see_piece(uuid) to authenticated;

drop policy if exists pieces_select on public.pieces;
create policy pieces_select on public.pieces for select to authenticated
using (public.has_perm(band_id, 'repertoire', 2)
       or (share_mode = 'all' and public.has_perm(band_id, 'repertoire', 1))
       or (share_mode = 'events' and public.piece_in_my_event(id)));

drop policy if exists piece_files_select on public.piece_files;
create policy piece_files_select on public.piece_files for select to authenticated
using (public.has_perm(band_id, 'repertoire', 2) or public.can_see_piece(piece_id));

drop policy if exists piece_parts_select on public.piece_parts;
create policy piece_parts_select on public.piece_parts for select to authenticated
using (public.has_perm(band_id, 'repertoire', 2)
       or (public.can_see_piece(piece_id) and public.is_my_instrument(instrument_id)));

-- percorso dei PDF: <id banda>/<id brano>/<file>.pdf
drop policy if exists scores_select on storage.objects;
create policy scores_select on storage.objects for select to authenticated
using (bucket_id = 'scores' and (
    public.has_perm(((storage.foldername(name))[1])::uuid, 'repertoire', 2)
    or public.can_see_piece(((storage.foldername(name))[2])::uuid)));
