-- =====================================================================
-- BandApp - Permessi di accesso alle tabelle per gli utenti autenticati
-- I progetti Supabase recenti non danno piu' in automatico l'accesso alle
-- nuove tabelle: senza queste istruzioni compare "permission denied for table".
-- Chi puo' vedere o modificare cosa resta deciso dalle regole RLS.
-- =====================================================================

grant usage on schema public to authenticated;

grant select, insert, update, delete on
    public.profiles,
    public.bands,
    public.instruments,
    public.band_members,
    public.member_instruments,
    public.permission_profiles,
    public.profile_permissions,
    public.member_profiles,
    public.member_permissions
to authenticated;

grant select on
    public.band_codes,
    public.my_bands,
    public.band_member_details
to authenticated;

grant execute on function
    public.my_member_id(uuid),
    public.is_band_member(uuid),
    public.is_band_admin(uuid),
    public.member_level(uuid, text),
    public.has_perm(uuid, text, int)
to authenticated;

-- Gli utenti non autenticati non accedono a nulla
revoke all on all tables in schema public from anon;
