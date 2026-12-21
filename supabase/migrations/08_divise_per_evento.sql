-- Divise: chi non gestisce le divise (permesso "Divise" sotto "Gestire") vede solo
-- quelle degli eventi a cui e' convocato, anche senza il permesso di lettura Divise.
-- Si puo' rieseguire senza danni.

create or replace function public.uniform_in_my_event(p_uniform_id uuid)
returns boolean
language sql stable security definer set search_path = public as $$
    select exists (
        select 1
        from public.events e
        join public.event_members em on em.event_id = e.id
        join public.band_members bm on bm.id = em.member_id
        where e.uniform_id = p_uniform_id
          and e.kind <> 'rehearsal'
          and bm.user_id = auth.uid()
          and public.has_perm(e.band_id, 'events', 1)
    );
$$;
revoke execute on function public.uniform_in_my_event(uuid) from public, anon;
grant execute on function public.uniform_in_my_event(uuid) to authenticated;

drop policy if exists uniforms_select on public.uniforms;
create policy uniforms_select on public.uniforms for select to authenticated
using (public.has_perm(band_id, 'uniforms', 2) or public.uniform_in_my_event(id));
