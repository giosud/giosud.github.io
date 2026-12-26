-- =====================================================================
-- diAPPason - ANNULLA la scuola di musica e riporta il database alla versione attuale (script 01-12).
--
-- ATTENZIONE: cancella PER SEMPRE tutti i dati della scuola (anno, corsi, classi, allievi, insegnanti, testi,
-- orario, lezioni, appelli, registro, voti, note, chiusure, anno in preparazione) e le notifiche della scuola. Se servono, prima scarica i report presenze dall'app.
--
-- NON tocca il resto: account, membri, eventi, brani, bacheca, inventario e permessi delle altre funzioni restano.
-- Gli account di chi era solo nella scuola restano registrati, ma senza nulla da vedere.
-- Toglie sia 01_scuola.sql sia 02_scuola_completa.sql: va bene anche se ne hai eseguito solo uno, o nessuno. Si puo' rieseguire.
-- =====================================================================

-- Promemoria automatici
do $$
begin
    perform cron.unschedule('bandapp-scuola-promemoria') where exists (select 1 from cron.job where jobname = 'bandapp-scuola-promemoria');
exception when others then
    raise notice 'pg_cron non disponibile (%): nessun promemoria da togliere.', sqlerrm;
end;
$$;

begin;

-- Notifiche della scuola e colonne aggiunte
do $$
begin
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'notifications' and column_name = 'is_school') then
        delete from public.notifications where is_school;
    end if;
end;
$$;
alter table public.notifications drop column if exists school_lesson_id;
alter table public.notifications drop column if exists is_school;

-- Tabelle (con le loro regole, indici e trigger)
drop table if exists
    public.school_private_notes,
    public.school_grades,
    public.school_settings,
    public.school_next_drops,
    public.school_next_students,
    public.school_attendance,
    public.school_lessons,
    public.school_slots,
    public.school_book_assignments,
    public.school_books,
    public.school_enrollments,
    public.school_classes,
    public.school_students,
    public.school_teachers,
    public.school_courses,
    public.school_closures,
    public.school_years
cascade;

-- Funzioni: tutte quelle della scuola cominciano per school_ (piu' my_schools)
do $$
declare f record;
begin
    for f in select p.oid::regprocedure as sig from pg_proc p
             where p.pronamespace = 'public'::regnamespace and (p.proname like 'school\_%' or p.proname = 'my_schools') loop
        execute format('drop function if exists %s cascade', f.sig);
    end loop;
end;
$$;

-- Permessi: via "school" e "grades", poi i controlli e le funzioni tornano quelli di 07_inventario.sql
delete from public.profile_permissions where feature in ('school', 'grades');
delete from public.member_permissions where feature in ('school', 'grades');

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

commit;

notify pgrst, 'reload schema';

-- Controllo finale: deve dire 0 e 0
select (select count(*) from pg_tables where schemaname = 'public' and tablename like 'school\_%') as tabelle_scuola_rimaste,
       (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'school\_%' or proname = 'my_schools')) as funzioni_scuola_rimaste;
