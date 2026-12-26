-- =====================================================================
-- diAPPason - SCUOLA DI MUSICA, Fase A (dicembre 2026)
-- Corsi e classi, allievi, insegnanti, testi, orario, lezioni, appello, registro, report presenze.
-- Da eseguire dopo gli script da 01 a 12 della cartella supabase/migrations.
-- Si puo' rieseguire senza perdere dati; se e' gia' stato eseguito 02_scuola_completa.sql, dopo va rieseguito anche quello.
-- Per tornare indietro: 99_annulla_scuola.sql.
--
-- Chi vede cosa:
--   * allievi e insegnanti sono "schede" collegate a un account; NON entrano in band_members,
--     quindi chi e' solo nella scuola non vede nulla della banda;
--   * chi e' gia' membro o rinforzo usa lo stesso account: la scheda si collega al suo utente;
--   * permesso "school" (Scuola): 1 = vede tutta la scuola, 2 = la organizza (segreteria);
--   * permesso "grades" (Valutazioni): in questa fase serve solo a riconoscere la direzione,
--     cioe' l'amministratore o chi ha Scuola 2 + Valutazioni 2. I voti arrivano con la Fase B;
--   * l'insegnante vede solo le sue classi e i suoi allievi, l'allievo solo le sue cose.
-- Orari e date sono quelli italiani (Europe/Rome), senza fuso nel dato.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- Permessi nuovi: "school" e "grades"
-- ---------------------------------------------------------------------
alter table public.profile_permissions drop constraint if exists profile_permissions_feature_check;
alter table public.profile_permissions add constraint profile_permissions_feature_check
    check (feature in ('band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory', 'school', 'grades'));

alter table public.member_permissions drop constraint if exists member_permissions_feature_check;
alter table public.member_permissions add constraint member_permissions_feature_check
    check (feature in ('band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory', 'school', 'grades'));

create or replace function public.my_permissions(p_band_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(public.my_member_id(p_band_id), f.feature)
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory', 'school', 'grades']) as f(feature)
    where public.is_band_member(p_band_id);
$$;

create or replace function public.member_effective_permissions(p_member_id uuid)
returns table (feature text, level smallint)
language sql stable security definer set search_path = public
as $$
    select f.feature, public.member_level(p_member_id, f.feature)
    from unnest(array['band', 'members', 'instruments', 'events', 'attendance', 'board', 'repertoire', 'uniforms', 'polls', 'inventory', 'school', 'grades']) as f(feature)
    where exists (select 1 from public.band_members m
                  where m.id = p_member_id
                    and (m.user_id = auth.uid() or public.is_band_admin(m.band_id)));
$$;

-- ---------------------------------------------------------------------
-- Tabelle
-- Le chiavi (id, band_id) servono a impedire collegamenti tra bande diverse.
-- ---------------------------------------------------------------------
create table if not exists public.school_years (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    name        text not null check (char_length(btrim(name)) between 1 and 40),
    starts_on   date not null,
    ends_on     date not null,
    status      text not null default 'current' check (status in ('preparing', 'current')),
    created_at  timestamptz not null default now(),
    unique (id, band_id),
    constraint school_years_dates check (ends_on > starts_on and ends_on <= starts_on + 400)
);
create unique index if not exists school_years_one_current on public.school_years (band_id) where status = 'current';

create table if not exists public.school_courses (
    id             uuid primary key default gen_random_uuid(),
    band_id        uuid not null references public.bands (id) on delete cascade,
    kind           text not null default 'instrument' check (kind in ('instrument', 'theory')),
    instrument_id  uuid references public.instruments (id) on delete set null,
    name           text not null check (char_length(btrim(name)) between 1 and 80),
    unique (id, band_id),
    unique (band_id, name),
    constraint school_courses_theory check (kind = 'instrument' or instrument_id is null)
);

-- Schede di insegnanti e allievi. user_id e' l'account della persona (lo stesso della banda, se c'e');
-- finche' e' vuoto la scheda e' "in attesa" e invite_code e' il suo codice personale.
create table if not exists public.school_teachers (
    id                   uuid primary key default gen_random_uuid(),
    band_id              uuid not null references public.bands (id) on delete cascade,
    full_name            text not null check (char_length(btrim(full_name)) between 1 and 120),
    phone                text check (phone is null or char_length(phone) <= 40),
    user_id              uuid references public.profiles (id) on delete set null,
    invite_code          text unique,
    privacy_accepted_at  timestamptz,
    created_at           timestamptz not null default now(),
    unique (id, band_id)
);
create unique index if not exists school_teachers_one_account on public.school_teachers (band_id, user_id) where user_id is not null;

create table if not exists public.school_students (
    id                   uuid primary key default gen_random_uuid(),
    band_id              uuid not null references public.bands (id) on delete cascade,
    full_name            text not null check (char_length(btrim(full_name)) between 1 and 120),
    phone                text check (phone is null or char_length(phone) <= 40),
    course_year          smallint check (course_year between 1 and 20),
    notes                text check (notes is null or char_length(notes) <= 1000),
    user_id              uuid references public.profiles (id) on delete set null,
    invite_code          text unique,
    privacy_accepted_at  timestamptz,
    created_at           timestamptz not null default now(),
    unique (id, band_id)
);
create unique index if not exists school_students_one_account on public.school_students (band_id, user_id) where user_id is not null;

create table if not exists public.school_classes (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    year_id     uuid not null,
    course_id   uuid not null,
    teacher_id  uuid references public.school_teachers (id) on delete set null,
    name        text not null check (char_length(btrim(name)) between 1 and 60),
    unique (id, band_id),
    unique (year_id, course_id, name),
    foreign key (year_id, band_id) references public.school_years (id, band_id) on delete cascade,
    foreign key (course_id, band_id) references public.school_courses (id, band_id) on delete cascade
);
create index if not exists school_classes_teacher_idx on public.school_classes (teacher_id);

create table if not exists public.school_enrollments (
    class_id     uuid not null,
    student_id   uuid not null,
    band_id      uuid not null references public.bands (id) on delete cascade,
    enrolled_on  date not null default ((now() at time zone 'Europe/Rome')::date),
    primary key (class_id, student_id),
    foreign key (class_id, band_id) references public.school_classes (id, band_id) on delete cascade,
    foreign key (student_id, band_id) references public.school_students (id, band_id) on delete cascade
);
create index if not exists school_enrollments_student_idx on public.school_enrollments (student_id);

create table if not exists public.school_books (
    id         uuid primary key default gen_random_uuid(),
    band_id    uuid not null references public.bands (id) on delete cascade,
    title      text not null check (char_length(btrim(title)) between 1 and 160),
    author     text check (author is null or char_length(author) <= 120),
    course_id  uuid references public.school_courses (id) on delete set null,
    unique (id, band_id)
);

create table if not exists public.school_book_assignments (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    book_id     uuid not null,
    class_id    uuid,
    student_id  uuid,
    unique (book_id, class_id),
    unique (book_id, student_id),
    constraint school_book_assignments_one check ((class_id is null) <> (student_id is null)),
    foreign key (book_id, band_id) references public.school_books (id, band_id) on delete cascade,
    foreign key (class_id, band_id) references public.school_classes (id, band_id) on delete cascade,
    foreign key (student_id, band_id) references public.school_students (id, band_id) on delete cascade
);

-- Orario fisso settimanale: student_id vuoto = lezione di gruppo, per tutta la classe.
-- Se un allievo lascia la classe, i suoi orari individuali spariscono (chiave verso le iscrizioni).
create table if not exists public.school_slots (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    class_id    uuid not null,
    student_id  uuid,
    weekday     smallint not null check (weekday between 1 and 7),   -- 1 = lunedi'
    start_time  time not null,
    end_time    time not null,
    valid_from  date not null default ((now() at time zone 'Europe/Rome')::date),
    constraint school_slots_times check (end_time > start_time),
    foreign key (class_id, band_id) references public.school_classes (id, band_id) on delete cascade,
    foreign key (class_id, student_id) references public.school_enrollments (class_id, student_id) on delete cascade
);
create index if not exists school_slots_class_idx on public.school_slots (class_id);

-- Lezioni: create dall'orario fino a fine anno, oppure singole (slot_id vuoto, es. un recupero)
create table if not exists public.school_lessons (
    id             uuid primary key default gen_random_uuid(),
    band_id        uuid not null references public.bands (id) on delete cascade,
    class_id       uuid not null,
    student_id     uuid,
    slot_id        uuid references public.school_slots (id) on delete set null,
    original_date  date,                    -- giorno previsto dall'orario, anche se poi e' stata spostata
    lesson_date    date not null,
    start_time     time not null,
    end_time       time not null,
    status         text not null default 'scheduled' check (status in ('scheduled', 'cancelled')),
    moved          boolean not null default false,
    topic          text check (topic is null or char_length(topic) <= 1000),
    homework       text check (homework is null or char_length(homework) <= 1000),
    reminded_at    timestamptz,
    unique (id, band_id),
    unique (slot_id, original_date),
    constraint school_lessons_times check (end_time > start_time),
    foreign key (class_id, band_id) references public.school_classes (id, band_id) on delete cascade,
    foreign key (student_id, band_id) references public.school_students (id, band_id) on delete cascade
);
create index if not exists school_lessons_band_date_idx on public.school_lessons (band_id, lesson_date, start_time);
create index if not exists school_lessons_class_idx on public.school_lessons (class_id, lesson_date);

create table if not exists public.school_attendance (
    lesson_id   uuid not null,
    student_id  uuid not null,
    band_id     uuid not null references public.bands (id) on delete cascade,
    status      text not null check (status in ('present', 'late', 'absent')),
    justified   boolean not null default false,
    reason      text check (reason is null or char_length(reason) <= 200),
    marked_at   timestamptz not null default now(),
    primary key (lesson_id, student_id),
    constraint school_attendance_justified check (status = 'absent' or not justified),
    foreign key (lesson_id, band_id) references public.school_lessons (id, band_id) on delete cascade,
    foreign key (student_id, band_id) references public.school_students (id, band_id) on delete cascade
);
create index if not exists school_attendance_student_idx on public.school_attendance (student_id);

-- Le notifiche della scuola stanno nella stessa campanella della banda
alter table public.notifications add column if not exists is_school boolean not null default false;
alter table public.notifications add column if not exists school_lesson_id uuid references public.school_lessons (id) on delete cascade;

-- ---------------------------------------------------------------------
-- Chi sono io nella scuola (security definer: leggono senza passare dalle RLS)
-- ---------------------------------------------------------------------
create or replace function public.school_today()
returns date language sql stable set search_path = public
as $$ select (now() at time zone 'Europe/Rome')::date $$;

create or replace function public.school_level(p_band_id uuid)
returns int language sql stable security definer set search_path = public
as $$ select coalesce(public.member_level(public.my_member_id(p_band_id), 'school'), 0)::int $$;

-- Direzione: l'amministratore o chi gestisce sia la scuola sia le valutazioni
create or replace function public.school_is_director(p_band_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select public.has_perm(p_band_id, 'school', 2) and public.has_perm(p_band_id, 'grades', 2) $$;

create or replace function public.school_my_teacher_id(p_band_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select id from public.school_teachers where band_id = p_band_id and user_id = auth.uid() $$;

create or replace function public.school_my_student_id(p_band_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select id from public.school_students where band_id = p_band_id and user_id = auth.uid() $$;

-- Fa parte della scuola in qualche modo
create or replace function public.school_can_see(p_band_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select public.school_level(p_band_id) >= 1
        or public.school_my_teacher_id(p_band_id) is not null
        or public.school_my_student_id(p_band_id) is not null
$$;

create or replace function public.school_teaches_class(p_class_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_classes c join public.school_teachers t on t.id = c.teacher_id
                   where c.id = p_class_id and t.user_id = auth.uid())
$$;

create or replace function public.school_teaches_course(p_course_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_classes c join public.school_teachers t on t.id = c.teacher_id
                   where c.course_id = p_course_id and t.user_id = auth.uid())
$$;

create or replace function public.school_teaches_student(p_student_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_enrollments e
                   join public.school_classes c on c.id = e.class_id
                   join public.school_teachers t on t.id = c.teacher_id
                   where e.student_id = p_student_id and t.user_id = auth.uid())
$$;

-- ---------------------------------------------------------------------
-- Funzioni interne: non si possono chiamare dall'app
-- ---------------------------------------------------------------------
-- Codice personale della scuola: comincia per S, cosi' non si confonde con quelli della banda
create or replace function public.school_new_code()
returns text language sql volatile set search_path = public
as $$ select 'S' || upper(substr(md5(gen_random_uuid()::text), 1, 9)) $$;

-- Allievi interessati da una lezione: quello indicato oppure tutta la classe
create or replace function public.school_audience(p_class_id uuid, p_student_id uuid)
returns uuid[] language sql stable security definer set search_path = public
as $$
    select case when p_student_id is not null then array[p_student_id]
                else coalesce((select array_agg(student_id) from public.school_enrollments where class_id = p_class_id), '{}') end
$$;

-- Avvisa gli allievi che hanno un account (mai chi sta facendo l'operazione)
create or replace function public.school_notify(p_band_id uuid, p_students uuid[], p_title text, p_body text, p_lesson_id uuid default null)
returns void language sql security definer set search_path = public
as $$
    insert into public.notifications (user_id, band_id, title, body, is_school, school_lesson_id)
    select distinct s.user_id, p_band_id, p_title, p_body, true, p_lesson_id
    from public.school_students s
    where s.band_id = p_band_id and s.id = any (p_students) and s.user_id is not null
      and s.user_id is distinct from auth.uid();
$$;

-- "Mercoledi' 23/12 dalle 15:00 alle 15:30"
create or replace function public.school_when(p_date date, p_start time, p_end time)
returns text language sql immutable set search_path = public
as $$
    select (array['Lunedì', 'Martedì', 'Mercoledì', 'Giovedì', 'Venerdì', 'Sabato', 'Domenica'])[extract(isodow from p_date)::int]
        || to_char(p_date, ' DD/MM') || ' dalle ' || to_char(p_start, 'HH24:MI') || ' alle ' || to_char(p_end, 'HH24:MI')
$$;

create or replace function public.school_class_label(p_class_id uuid)
returns text language sql stable security definer set search_path = public
as $$
    select co.name || ' · ' || c.name from public.school_classes c join public.school_courses co on co.id = c.course_id where c.id = p_class_id
$$;

-- Una lezione e' "vuota" se non ha ne' appello ne' registro: solo queste si possono togliere o cambiare da sole
create or replace function public.school_lesson_is_empty(p_lesson_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_lessons l where l.id = p_lesson_id and l.topic is null and l.homework is null)
       and not exists (select 1 from public.school_attendance a where a.lesson_id = p_lesson_id)
$$;

-- Crea le lezioni mancanti di un orario, da quando vale fino a fine anno
create or replace function public.school_generate(p_slot_id uuid)
returns void language sql security definer set search_path = public
as $$
    insert into public.school_lessons (band_id, class_id, student_id, slot_id, original_date, lesson_date, start_time, end_time)
    select s.band_id, s.class_id, s.student_id, s.id, d::date, d::date, s.start_time, s.end_time
    from public.school_slots s
    join public.school_classes c on c.id = s.class_id
    join public.school_years y on y.id = c.year_id
    cross join lateral generate_series(greatest(y.starts_on, s.valid_from)::timestamp, y.ends_on::timestamp, interval '1 day') d
    where s.id = p_slot_id and extract(isodow from d) = s.weekday
    on conflict (slot_id, original_date) do nothing;
$$;

-- Tolto un orario, spariscono le sue lezioni future ancora vuote; il registro gia' scritto resta
create or replace function public.school_slot_before_delete()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    delete from public.school_lessons l
    where l.slot_id = old.id and l.lesson_date >= public.school_today() and public.school_lesson_is_empty(l.id);
    return old;
end;
$$;
drop trigger if exists school_slots_bd on public.school_slots;
create trigger school_slots_bd before delete on public.school_slots
for each row execute function public.school_slot_before_delete();

-- Se si toglie l'account da una scheda (o la persona elimina il suo account), l'accettazione non vale piu'
create or replace function public.school_account_changed()
returns trigger language plpgsql set search_path = public as $$
begin
    if new.user_id is distinct from old.user_id and new.privacy_accepted_at is not distinct from old.privacy_accepted_at then
        new.privacy_accepted_at := null;
    end if;
    return new;
end;
$$;
drop trigger if exists school_students_account on public.school_students;
create trigger school_students_account before update of user_id on public.school_students
for each row execute function public.school_account_changed();
drop trigger if exists school_teachers_account on public.school_teachers;
create trigger school_teachers_account before update of user_id on public.school_teachers
for each row execute function public.school_account_changed();

-- ---------------------------------------------------------------------
-- Sicurezza a livello di riga
-- Schede, lezioni e presenze si scrivono solo con le funzioni piu' sotto, che controllano chi puo' farlo.
-- ---------------------------------------------------------------------
alter table public.school_years            enable row level security;
alter table public.school_courses          enable row level security;
alter table public.school_teachers         enable row level security;
alter table public.school_students         enable row level security;
alter table public.school_classes          enable row level security;
alter table public.school_enrollments      enable row level security;
alter table public.school_books            enable row level security;
alter table public.school_book_assignments enable row level security;
alter table public.school_slots            enable row level security;
alter table public.school_lessons          enable row level security;
alter table public.school_attendance       enable row level security;

drop policy if exists school_years_select on public.school_years;
create policy school_years_select on public.school_years for select to authenticated using (public.school_can_see(band_id));

drop policy if exists school_courses_select on public.school_courses;
create policy school_courses_select on public.school_courses for select to authenticated using (public.school_can_see(band_id));
drop policy if exists school_courses_delete on public.school_courses;
create policy school_courses_delete on public.school_courses for delete to authenticated using (public.school_level(band_id) >= 2);

drop policy if exists school_teachers_select on public.school_teachers;
create policy school_teachers_select on public.school_teachers for select to authenticated
using (public.school_level(band_id) >= 1 or user_id = auth.uid());
drop policy if exists school_teachers_delete on public.school_teachers;
create policy school_teachers_delete on public.school_teachers for delete to authenticated using (public.school_level(band_id) >= 2);

-- l'allievo non legge la propria scheda da qui: contiene le note organizzative
drop policy if exists school_students_select on public.school_students;
create policy school_students_select on public.school_students for select to authenticated
using (public.school_level(band_id) >= 1 or public.school_teaches_student(id));
drop policy if exists school_students_delete on public.school_students;
create policy school_students_delete on public.school_students for delete to authenticated using (public.school_level(band_id) >= 2);

drop policy if exists school_classes_select on public.school_classes;
create policy school_classes_select on public.school_classes for select to authenticated
using (public.school_level(band_id) >= 1 or public.school_teaches_class(id));
drop policy if exists school_classes_delete on public.school_classes;
create policy school_classes_delete on public.school_classes for delete to authenticated using (public.school_level(band_id) >= 2);

drop policy if exists school_enrollments_select on public.school_enrollments;
create policy school_enrollments_select on public.school_enrollments for select to authenticated
using (public.school_level(band_id) >= 1 or public.school_teaches_class(class_id));

drop policy if exists school_books_select on public.school_books;
create policy school_books_select on public.school_books for select to authenticated
using (public.school_level(band_id) >= 1 or public.school_my_teacher_id(band_id) is not null);
drop policy if exists school_books_delete on public.school_books;
create policy school_books_delete on public.school_books for delete to authenticated
using (public.school_level(band_id) >= 2 or public.school_teaches_course(course_id));

drop policy if exists school_book_assignments_select on public.school_book_assignments;
create policy school_book_assignments_select on public.school_book_assignments for select to authenticated
using (public.school_level(band_id) >= 1
       or (class_id is not null and public.school_teaches_class(class_id))
       or (student_id is not null and public.school_teaches_student(student_id)));

drop policy if exists school_slots_select on public.school_slots;
create policy school_slots_select on public.school_slots for select to authenticated
using (public.school_level(band_id) >= 1 or public.school_teaches_class(class_id));
drop policy if exists school_slots_delete on public.school_slots;
create policy school_slots_delete on public.school_slots for delete to authenticated
using (public.school_level(band_id) >= 2 or public.school_teaches_class(class_id));

drop policy if exists school_lessons_select on public.school_lessons;
create policy school_lessons_select on public.school_lessons for select to authenticated
using (public.school_level(band_id) >= 1 or public.school_teaches_class(class_id));

drop policy if exists school_attendance_select on public.school_attendance;
create policy school_attendance_select on public.school_attendance for select to authenticated
using (student_id = public.school_my_student_id(band_id)
       or public.school_level(band_id) >= 1
       or exists (select 1 from public.school_lessons l where l.id = lesson_id and public.school_teaches_class(l.class_id)));

-- Supabase concede da solo i permessi sulle tabelle nuove: si tolgono e si ridanno solo quelli che servono
revoke all on public.school_years, public.school_courses, public.school_teachers, public.school_students, public.school_classes,
    public.school_enrollments, public.school_books, public.school_book_assignments, public.school_slots, public.school_lessons,
    public.school_attendance from anon, authenticated;
grant select on public.school_years, public.school_courses, public.school_teachers, public.school_students, public.school_classes,
    public.school_enrollments, public.school_books, public.school_book_assignments, public.school_slots, public.school_lessons,
    public.school_attendance to authenticated;
grant delete on public.school_courses, public.school_teachers, public.school_students, public.school_classes,
    public.school_books, public.school_slots to authenticated;

-- ---------------------------------------------------------------------
-- Accesso alla scuola
-- ---------------------------------------------------------------------
-- Le scuole dell'utente: anche quelle di bande di cui non e' membro (per questo porta nome e logo della banda)
create or replace function public.my_schools()
returns jsonb language sql stable security definer set search_path = public
as $$
    select coalesce(jsonb_agg(x order by x.band_name), '[]'::jsonb)
    from (
        select b.id as band_id, b.name as band_name, b.logo_url,
               m.id is not null as is_member,
               t.id as teacher_id, s.id as student_id, s.full_name as student_name,
               public.school_level(b.id) as level,
               public.school_is_director(b.id) as is_director,
               ((t.id is not null and t.privacy_accepted_at is null) or (s.id is not null and s.privacy_accepted_at is null)) as needs_privacy
        from public.bands b
        left join public.band_members m on m.band_id = b.id and m.user_id = auth.uid()
        left join public.school_teachers t on t.band_id = b.id and t.user_id = auth.uid()
        left join public.school_students s on s.band_id = b.id and s.user_id = auth.uid()
        where auth.uid() is not null
          and (t.id is not null or s.id is not null or public.school_level(b.id) >= 1)
    ) x
$$;

create or replace function public.school_accept_privacy(p_band_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
    update public.school_students set privacy_accepted_at = now() where band_id = p_band_id and user_id = auth.uid() and privacy_accepted_at is null;
    update public.school_teachers set privacy_accepted_at = now() where band_id = p_band_id and user_id = auth.uid() and privacy_accepted_at is null;
end;
$$;

-- Che cosa apre un codice della scuola (si vede anche prima dell'accesso, come per gli inviti della banda)
create or replace function public.school_invite_info(p_code text)
returns jsonb language sql stable security definer set search_path = public
as $$
    select jsonb_build_object('band_name', b.name, 'kind', x.kind, 'full_name', x.full_name)
    from (select band_id, full_name, 'student' as kind from public.school_students where invite_code = upper(trim(p_code)) and user_id is null
          union all
          select band_id, full_name, 'teacher' from public.school_teachers where invite_code = upper(trim(p_code)) and user_id is null) x
    join public.bands b on b.id = x.band_id
$$;

-- Collega la scheda all'account di chi ha fatto l'accesso. Il codice vale una volta sola.
create or replace function public.school_join(p_code text, p_accept_privacy boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_band uuid;
begin
    if auth.uid() is null then raise exception 'Devi effettuare l''accesso'; end if;
    if p_accept_privacy is not true then raise exception 'Per entrare devi dichiarare di aver letto l''informativa sulla privacy'; end if;
    begin
        update public.school_students set user_id = auth.uid(), invite_code = null, privacy_accepted_at = now()
        where invite_code = upper(trim(p_code)) and user_id is null returning band_id into v_band;
        if v_band is null then
            update public.school_teachers set user_id = auth.uid(), invite_code = null, privacy_accepted_at = now()
            where invite_code = upper(trim(p_code)) and user_id is null returning band_id into v_band;
        end if;
    exception when unique_violation then
        raise exception 'Questo account è già collegato a un''altra scheda della scuola: ogni persona usa il proprio account';
    end;
    if v_band is null then raise exception 'Codice della scuola non valido o già usato'; end if;
    return v_band;
end;
$$;

-- Persone della banda che la segreteria puo' collegare a una scheda, senza una seconda registrazione
create or replace function public.school_linkable_members(p_band_id uuid)
returns jsonb language sql stable security definer set search_path = public
as $$
    select coalesce(jsonb_agg(jsonb_build_object(
               'member_id', m.id, 'full_name', p.full_name, 'phone', p.phone, 'role', m.role, 'avatar_url', p.avatar_url,
               'is_student', exists (select 1 from public.school_students s where s.band_id = m.band_id and s.user_id = m.user_id),
               'is_teacher', exists (select 1 from public.school_teachers t where t.band_id = m.band_id and t.user_id = m.user_id))
           order by p.full_name), '[]'::jsonb)
    from public.band_members m join public.profiles p on p.id = m.user_id
    where m.band_id = p_band_id and public.school_level(p_band_id) >= 2
$$;

-- ---------------------------------------------------------------------
-- Organizzazione: anno, corsi, classi, schede, testi
-- ---------------------------------------------------------------------
-- Tutto cio' che l'utente puo' vedere dell'organizzazione, in una sola lettura (security invoker: valgono le RLS)
create or replace function public.school_data(p_band_id uuid)
returns jsonb language sql stable security invoker set search_path = public
as $$
    select jsonb_build_object(
        'year', (select to_jsonb(y) from public.school_years y where y.band_id = p_band_id and y.status = 'current'),
        'courses', (select coalesce(jsonb_agg(to_jsonb(c) || jsonb_build_object('icon', (select i.icon from public.instruments i where i.id = c.instrument_id)) order by c.kind, c.name), '[]')
                    from public.school_courses c where c.band_id = p_band_id),
        'classes', (select coalesce(jsonb_agg(to_jsonb(c) order by c.name), '[]')
                    from public.school_classes c join public.school_years y on y.id = c.year_id and y.status = 'current' where c.band_id = p_band_id),
        'teachers', (select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name), '[]') from public.school_teachers t where t.band_id = p_band_id),
        'students', (select coalesce(jsonb_agg(to_jsonb(s) order by s.full_name), '[]') from public.school_students s where s.band_id = p_band_id),
        'enrollments', (select coalesce(jsonb_agg(to_jsonb(e)), '[]') from public.school_enrollments e where e.band_id = p_band_id),
        'books', (select coalesce(jsonb_agg(to_jsonb(k) order by k.title), '[]') from public.school_books k where k.band_id = p_band_id),
        'assignments', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from public.school_book_assignments a where a.band_id = p_band_id),
        'slots', (select coalesce(jsonb_agg(to_jsonb(s) order by s.weekday, s.start_time), '[]') from public.school_slots s where s.band_id = p_band_id))
$$;

-- Crea l'anno in corso o ne cambia le date: le lezioni vuote fuori dalle date si tolgono, quelle mancanti si creano
create or replace function public.school_save_year(p_band_id uuid, p_name text, p_starts_on date, p_ends_on date)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_old public.school_years; v_slot uuid;
begin
    if not public.school_is_director(p_band_id) then raise exception 'Solo la direzione può cambiare l''anno scolastico'; end if;
    if p_starts_on is null or p_ends_on is null or p_ends_on <= p_starts_on or p_ends_on > p_starts_on + 400 then
        raise exception 'Controlla le date: la fine deve essere dopo l''inizio e l''anno non può superare i 13 mesi';
    end if;
    select * into v_old from public.school_years where band_id = p_band_id and status = 'current';
    if v_old.id is null then
        insert into public.school_years (band_id, name, starts_on, ends_on) values (p_band_id, btrim(p_name), p_starts_on, p_ends_on) returning id into v_id;
        return v_id;
    end if;
    if exists (select 1 from public.school_lessons l join public.school_classes c on c.id = l.class_id
               where c.year_id = v_old.id and (l.lesson_date < p_starts_on or l.lesson_date > p_ends_on) and not public.school_lesson_is_empty(l.id)) then
        raise exception 'Fuori da queste date ci sono lezioni con appello o registro: scegli date che le comprendano';
    end if;
    update public.school_years set name = btrim(p_name), starts_on = p_starts_on, ends_on = p_ends_on where id = v_old.id;
    delete from public.school_lessons l using public.school_classes c
    where c.id = l.class_id and c.year_id = v_old.id and (l.lesson_date < p_starts_on or l.lesson_date > p_ends_on);
    for v_slot in select s.id from public.school_slots s join public.school_classes c on c.id = s.class_id where c.year_id = v_old.id loop
        perform public.school_generate(v_slot);
    end loop;
    return v_old.id;
end;
$$;

create or replace function public.school_save_course(p_id uuid, p_band_id uuid, p_kind text, p_instrument_id uuid, p_name text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_name text := btrim(coalesce(p_name, ''));
begin
    if public.school_level(p_band_id) < 2 then raise exception 'Non hai il permesso di gestire la scuola'; end if;
    if p_kind = 'instrument' then
        if not exists (select 1 from public.instruments i where i.id = p_instrument_id and i.band_id = p_band_id) then
            raise exception 'Scegli lo strumento del corso';
        end if;
        if v_name = '' then select name into v_name from public.instruments where id = p_instrument_id; end if;
    elsif v_name = '' then v_name := 'Teoria e solfeggio';
    end if;
    begin
        if p_id is null then
            insert into public.school_courses (band_id, kind, instrument_id, name)
            values (p_band_id, p_kind, case when p_kind = 'instrument' then p_instrument_id end, v_name) returning id into v_id;
        else
            update public.school_courses set kind = p_kind, instrument_id = case when p_kind = 'instrument' then p_instrument_id end, name = v_name
            where id = p_id and band_id = p_band_id returning id into v_id;
        end if;
    exception when unique_violation then raise exception 'C''è già un corso con questo nome';
    end;
    if v_id is null then raise exception 'Corso non trovato'; end if;
    return v_id;
end;
$$;

-- Classe con i suoi allievi (p_student_ids vuoto = non si toccano le iscrizioni)
create or replace function public.school_save_class(p_id uuid, p_band_id uuid, p_course_id uuid, p_teacher_id uuid, p_name text, p_student_ids uuid[] default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_year uuid;
begin
    if public.school_level(p_band_id) < 2 then raise exception 'Non hai il permesso di gestire la scuola'; end if;
    select id into v_year from public.school_years where band_id = p_band_id and status = 'current';
    if v_year is null then raise exception 'Prima va impostato l''anno scolastico'; end if;
    if p_teacher_id is not null and not exists (select 1 from public.school_teachers where id = p_teacher_id and band_id = p_band_id) then
        raise exception 'Insegnante non trovato';
    end if;
    begin
        if p_id is null then
            insert into public.school_classes (band_id, year_id, course_id, teacher_id, name)
            values (p_band_id, v_year, p_course_id, p_teacher_id, btrim(p_name)) returning id into v_id;
        else
            update public.school_classes set course_id = p_course_id, teacher_id = p_teacher_id, name = btrim(p_name)
            where id = p_id and band_id = p_band_id returning id into v_id;
        end if;
    exception when unique_violation then raise exception 'In questo corso c''è già una classe con questo nome';
    end;
    if v_id is null then raise exception 'Classe non trovata'; end if;
    if p_student_ids is not null then
        delete from public.school_enrollments where class_id = v_id and not (student_id = any (p_student_ids));
        insert into public.school_enrollments (class_id, student_id, band_id)
        select v_id, x, p_band_id from unnest(p_student_ids) x on conflict do nothing;
    end if;
    return v_id;
end;
$$;

-- Utente di un membro della banda da collegare a una scheda (solo chi organizza la scuola)
create or replace function public.school_member_user(p_band_id uuid, p_member_id uuid)
returns uuid language plpgsql stable security definer set search_path = public as $$
declare v_user uuid;
begin
    if public.school_level(p_band_id) < 2 then raise exception 'Solo la direzione o la segreteria può collegare una persona della banda'; end if;
    select user_id into v_user from public.band_members where id = p_member_id and band_id = p_band_id;
    if v_user is null then raise exception 'Persona non trovata nella banda'; end if;
    return v_user;
end;
$$;

-- Scheda allievo. La segreteria gestisce tutti; l'insegnante solo i propri allievi e solo le proprie classi.
-- p_member_id: la persona e' gia' nella banda, la scheda usa il suo account (nessun codice, nessuna registrazione).
create or replace function public.school_save_student(p_id uuid, p_band_id uuid, p_full_name text, p_phone text, p_course_year int,
                                                      p_notes text, p_class_ids uuid[] default null, p_member_id uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_staff boolean := public.school_level(p_band_id) >= 2; v_user uuid; v_old public.school_students;
begin
    if not v_staff then
        if public.school_my_teacher_id(p_band_id) is null then raise exception 'Non hai il permesso di gestire gli allievi'; end if;
        if p_id is not null and not public.school_teaches_student(p_id) then raise exception 'Puoi modificare solo i tuoi allievi'; end if;
        if p_id is null and coalesce(cardinality(p_class_ids), 0) = 0 then raise exception 'Scegli almeno una delle tue classi'; end if;
        if exists (select 1 from unnest(coalesce(p_class_ids, '{}')) x where not public.school_teaches_class(x)) then
            raise exception 'Puoi iscrivere solo alle tue classi';
        end if;
    end if;
    if exists (select 1 from unnest(coalesce(p_class_ids, '{}')) x
               where not exists (select 1 from public.school_classes c where c.id = x and c.band_id = p_band_id)) then
        raise exception 'Classe non trovata';
    end if;
    if p_member_id is not null then v_user := public.school_member_user(p_band_id, p_member_id); end if;

    begin
        if p_id is null then
            insert into public.school_students (band_id, full_name, phone, course_year, notes, user_id, invite_code)
            values (p_band_id, btrim(p_full_name), nullif(btrim(p_phone), ''), p_course_year, nullif(btrim(p_notes), ''), v_user,
                    case when v_user is null then public.school_new_code() end)
            returning id into v_id;
        else
            select * into v_old from public.school_students where id = p_id and band_id = p_band_id for update;
            if v_old.id is null then raise exception 'Allievo non trovato'; end if;
            if v_user is not null and v_old.user_id is not null and v_old.user_id <> v_user then
                raise exception 'La scheda è già collegata a un altro account: prima scollegala';
            end if;
            update public.school_students
               set full_name = btrim(p_full_name), phone = nullif(btrim(p_phone), ''), course_year = p_course_year, notes = nullif(btrim(p_notes), ''),
                   user_id = coalesce(v_user, user_id), invite_code = case when v_user is null then invite_code end
             where id = p_id returning id into v_id;
        end if;
    exception when unique_violation then raise exception 'Questa persona ha già una scheda allievo';
    end;

    if p_class_ids is not null then
        delete from public.school_enrollments e using public.school_classes c, public.school_years y
        where e.student_id = v_id and c.id = e.class_id and y.id = c.year_id and y.status = 'current'
          and not (e.class_id = any (p_class_ids)) and (v_staff or public.school_teaches_class(e.class_id));
        insert into public.school_enrollments (class_id, student_id, band_id)
        select x, v_id, p_band_id from unnest(p_class_ids) x on conflict do nothing;
    end if;
    if v_user is not null and v_old.user_id is null then
        perform public.school_notify(p_band_id, array[v_id], 'Sei nella scuola di musica', 'Trovi lezioni, compiti e presenze in «Scuola».');
    end if;
    return v_id;
end;
$$;

create or replace function public.school_save_teacher(p_id uuid, p_band_id uuid, p_full_name text, p_phone text, p_member_id uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_user uuid; v_old public.school_teachers;
begin
    if public.school_level(p_band_id) < 2 then raise exception 'Non hai il permesso di gestire la scuola'; end if;
    if p_member_id is not null then v_user := public.school_member_user(p_band_id, p_member_id); end if;
    begin
        if p_id is null then
            insert into public.school_teachers (band_id, full_name, phone, user_id, invite_code)
            values (p_band_id, btrim(p_full_name), nullif(btrim(p_phone), ''), v_user, case when v_user is null then public.school_new_code() end)
            returning id into v_id;
        else
            select * into v_old from public.school_teachers where id = p_id and band_id = p_band_id for update;
            if v_old.id is null then raise exception 'Insegnante non trovato'; end if;
            if v_user is not null and v_old.user_id is not null and v_old.user_id <> v_user then
                raise exception 'La scheda è già collegata a un altro account: prima scollegala';
            end if;
            update public.school_teachers
               set full_name = btrim(p_full_name), phone = nullif(btrim(p_phone), ''), user_id = coalesce(v_user, user_id),
                   invite_code = case when v_user is null then invite_code end
             where id = p_id returning id into v_id;
        end if;
    exception when unique_violation then raise exception 'Questa persona ha già una scheda insegnante';
    end;
    if v_user is not null and v_old.user_id is null and v_user <> auth.uid() then
        insert into public.notifications (user_id, band_id, title, body, is_school)
        values (v_user, p_band_id, 'Sei insegnante nella scuola di musica', 'Trovi le tue classi e le tue lezioni in «Scuola».', true);
    end if;
    return v_id;
end;
$$;

-- Scollega l'account dalla scheda (se c'e') e prepara un nuovo codice. Presenze e registro restano sulla scheda.
create or replace function public.school_reset_invite(p_kind text, p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_code text := public.school_new_code(); v_band uuid; v_user uuid;
begin
    if p_kind = 'student' then
        select band_id, user_id into v_band, v_user from public.school_students where id = p_id;
        if v_band is null or not (public.school_level(v_band) >= 2 or (v_user is null and public.school_teaches_student(p_id))) then
            raise exception 'Non hai il permesso per questa operazione';
        end if;
        update public.school_students set user_id = null, invite_code = v_code where id = p_id;
    else
        select band_id into v_band from public.school_teachers where id = p_id;
        if v_band is null or public.school_level(v_band) < 2 then raise exception 'Non hai il permesso per questa operazione'; end if;
        update public.school_teachers set user_id = null, invite_code = v_code where id = p_id;
    end if;
    return v_code;
end;
$$;

-- Testo con le sue assegnazioni. L'insegnante gestisce i testi dei propri corsi e li assegna alle proprie classi e ai propri allievi;
-- le assegnazioni fatte da altri non si toccano.
create or replace function public.school_save_book(p_id uuid, p_band_id uuid, p_title text, p_author text, p_course_id uuid,
                                                   p_class_ids uuid[], p_student_ids uuid[])
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_staff boolean := public.school_level(p_band_id) >= 2; v_old_course uuid;
begin
    if not v_staff then
        if p_course_id is null or not public.school_teaches_course(p_course_id) then raise exception 'Puoi gestire solo i testi dei tuoi corsi'; end if;
        if p_id is not null then
            select course_id into v_old_course from public.school_books where id = p_id;
            if v_old_course is null or not public.school_teaches_course(v_old_course) then raise exception 'Puoi gestire solo i testi dei tuoi corsi'; end if;
        end if;
        if exists (select 1 from unnest(coalesce(p_class_ids, '{}')) x where not public.school_teaches_class(x))
           or exists (select 1 from unnest(coalesce(p_student_ids, '{}')) x where not public.school_teaches_student(x)) then
            raise exception 'Puoi assegnare i testi solo alle tue classi e ai tuoi allievi';
        end if;
    end if;
    if p_course_id is not null and not exists (select 1 from public.school_courses where id = p_course_id and band_id = p_band_id) then
        raise exception 'Corso non trovato';
    end if;
    if p_id is null then
        insert into public.school_books (band_id, title, author, course_id)
        values (p_band_id, btrim(p_title), nullif(btrim(p_author), ''), p_course_id) returning id into v_id;
    else
        update public.school_books set title = btrim(p_title), author = nullif(btrim(p_author), ''), course_id = p_course_id
        where id = p_id and band_id = p_band_id returning id into v_id;
        if v_id is null then raise exception 'Testo non trovato'; end if;
    end if;
    delete from public.school_book_assignments a
    where a.book_id = v_id
      and ((a.class_id is not null and not (a.class_id = any (coalesce(p_class_ids, '{}'))) and (v_staff or public.school_teaches_class(a.class_id)))
        or (a.student_id is not null and not (a.student_id = any (coalesce(p_student_ids, '{}'))) and (v_staff or public.school_teaches_student(a.student_id))));
    insert into public.school_book_assignments (band_id, book_id, class_id)
    select p_band_id, v_id, x from unnest(coalesce(p_class_ids, '{}')) x on conflict do nothing;
    insert into public.school_book_assignments (band_id, book_id, student_id)
    select p_band_id, v_id, x from unnest(coalesce(p_student_ids, '{}')) x on conflict do nothing;
    return v_id;
end;
$$;

-- Testi di un allievo: i suoi e quelli delle sue classi
create or replace function public.school_student_books(p_student_id uuid)
returns jsonb language sql stable security definer set search_path = public
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', k.id, 'title', k.title, 'author', k.author, 'course', c.name) order by c.name, k.title), '[]'::jsonb)
    from public.school_books k
    left join public.school_courses c on c.id = k.course_id
    where exists (select 1 from public.school_students s where s.id = p_student_id and s.band_id = k.band_id
                  and (s.user_id = auth.uid() or public.school_level(s.band_id) >= 1 or public.school_teaches_student(s.id)))
      and exists (select 1 from public.school_book_assignments a
                  where a.book_id = k.id and (a.student_id = p_student_id
                        or a.class_id in (select e.class_id from public.school_enrollments e where e.student_id = p_student_id)))
$$;

-- ---------------------------------------------------------------------
-- Orario e lezioni
-- ---------------------------------------------------------------------
-- Sovrapposizioni di un orario (p_date vuoto) o di una lezione in un giorno preciso: insegnante o allievi gia' occupati.
-- E' solo un avviso. A chi non vede tutta la scuola non si dice con chi e' occupato l'allievo.
create or replace function public.school_conflicts(p_class_id uuid, p_student_id uuid, p_start time, p_end time,
                                                   p_weekday int default null, p_date date default null, p_exclude_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_class public.school_classes; v_all boolean; v_people uuid[]; v_out jsonb;
begin
    select * into v_class from public.school_classes where id = p_class_id;
    if v_class.id is null or not (public.school_level(v_class.band_id) >= 1 or public.school_teaches_class(p_class_id)) then return '[]'::jsonb; end if;
    v_all := public.school_level(v_class.band_id) >= 1;
    v_people := public.school_audience(p_class_id, p_student_id);
    with busy as (
        select s.class_id, s.student_id, s.start_time, s.end_time
        from public.school_slots s join public.school_classes c on c.id = s.class_id
        where p_date is null and c.year_id = v_class.year_id and s.weekday = p_weekday and s.id is distinct from p_exclude_id
        union all
        select l.class_id, l.student_id, l.start_time, l.end_time
        from public.school_lessons l
        where p_date is not null and l.band_id = v_class.band_id and l.lesson_date = p_date and l.status = 'scheduled' and l.id is distinct from p_exclude_id
    ), hit as (
        select b.*, c.teacher_id, public.school_class_label(b.class_id) as label,
               to_char(b.start_time, 'HH24:MI') || '-' || to_char(b.end_time, 'HH24:MI') as hours
        from busy b join public.school_classes c on c.id = b.class_id
        where b.start_time < p_end and b.end_time > p_start
    )
    select coalesce(jsonb_agg(distinct t.txt), '[]'::jsonb) into v_out from (
        select te.full_name || ' ha già ' || h.label || ' (' || h.hours || ')' as txt
        from hit h join public.school_teachers te on te.id = h.teacher_id
        where h.teacher_id = v_class.teacher_id
        union all
        select st.full_name || ' ha già ' || case when v_all then h.label else 'un''altra lezione' end || ' (' || h.hours || ')'
        from hit h cross join lateral unnest(public.school_audience(h.class_id, h.student_id)) as a(id)
        join public.school_students st on st.id = a.id
        where a.id = any (v_people)
    ) t;
    return v_out;
end;
$$;

-- Orario fisso: crea le lezioni fino a fine anno. Cambiandolo, valgono le nuove ore da oggi in poi;
-- le lezioni passate, quelle gia' con appello o registro e quelle spostate a mano restano come sono.
create or replace function public.school_save_slot(p_id uuid, p_class_id uuid, p_student_id uuid, p_weekday int, p_start time, p_end time, p_valid_from date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_class public.school_classes; v_old public.school_slots; v_id uuid; v_today date := public.school_today(); v_day text;
begin
    select * into v_class from public.school_classes where id = p_class_id;
    if v_class.id is null or not (public.school_level(v_class.band_id) >= 2 or public.school_teaches_class(p_class_id)) then
        raise exception 'Non hai il permesso di gestire l''orario di questa classe';
    end if;
    if p_start is null or p_end is null or p_end <= p_start then raise exception 'L''ora di fine deve essere dopo quella di inizio'; end if;
    if p_student_id is not null and not exists (select 1 from public.school_enrollments where class_id = p_class_id and student_id = p_student_id) then
        raise exception 'L''allievo non è iscritto a questa classe';
    end if;
    if p_id is null then
        insert into public.school_slots (band_id, class_id, student_id, weekday, start_time, end_time, valid_from)
        values (v_class.band_id, p_class_id, p_student_id, p_weekday, p_start, p_end, coalesce(p_valid_from, v_today)) returning id into v_id;
    else
        select * into v_old from public.school_slots where id = p_id for update;
        if v_old.id is null or v_old.class_id <> p_class_id then raise exception 'Orario non trovato'; end if;
        v_id := p_id;
        if v_old.weekday = p_weekday and v_old.student_id is not distinct from p_student_id then
            -- stesso giorno: cambiano solo le ore, e le lezioni annullate restano annullate
            update public.school_lessons l set start_time = p_start, end_time = p_end, reminded_at = null
            where l.slot_id = p_id and l.lesson_date >= v_today and not l.moved and public.school_lesson_is_empty(l.id);
        else
            delete from public.school_lessons l
            where l.slot_id = p_id and l.lesson_date >= v_today and not l.moved and public.school_lesson_is_empty(l.id);
        end if;
        update public.school_slots set student_id = p_student_id, weekday = p_weekday, start_time = p_start, end_time = p_end,
               valid_from = greatest(valid_from, v_today) where id = p_id;
    end if;
    perform public.school_generate(v_id);
    v_day := (array['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'])[p_weekday];
    perform public.school_notify(v_class.band_id, public.school_audience(p_class_id, p_student_id),
        case when p_id is null then 'Nuovo orario di lezione' else 'Orario di lezione cambiato' end,
        public.school_class_label(p_class_id) || ': ogni ' || v_day || ' dalle ' || to_char(p_start, 'HH24:MI') || ' alle ' || to_char(p_end, 'HH24:MI'));
    return v_id;
end;
$$;

-- Lezione singola fuori orario (es. un recupero)
create or replace function public.school_add_lesson(p_class_id uuid, p_student_id uuid, p_date date, p_start time, p_end time)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_class public.school_classes; v_id uuid;
begin
    select * into v_class from public.school_classes where id = p_class_id;
    if v_class.id is null or not (public.school_level(v_class.band_id) >= 2 or public.school_teaches_class(p_class_id)) then
        raise exception 'Non hai il permesso di gestire le lezioni di questa classe';
    end if;
    if p_start is null or p_end is null or p_end <= p_start then raise exception 'L''ora di fine deve essere dopo quella di inizio'; end if;
    if not exists (select 1 from public.school_years y where y.id = v_class.year_id and p_date between y.starts_on and y.ends_on) then
        raise exception 'La data è fuori dall''anno scolastico';
    end if;
    if p_student_id is not null and not exists (select 1 from public.school_enrollments where class_id = p_class_id and student_id = p_student_id) then
        raise exception 'L''allievo non è iscritto a questa classe';
    end if;
    insert into public.school_lessons (band_id, class_id, student_id, lesson_date, start_time, end_time)
    values (v_class.band_id, p_class_id, p_student_id, p_date, p_start, p_end) returning id into v_id;
    if p_date >= public.school_today() then
        perform public.school_notify(v_class.band_id, public.school_audience(p_class_id, p_student_id), 'Nuova lezione',
            public.school_class_label(p_class_id) || ': ' || public.school_when(p_date, p_start, p_end), v_id);
    end if;
    return v_id;
end;
$$;

-- Sposta, annulla, ripristina o elimina una lezione. Con l'appello gia' fatto non si puo'.
create or replace function public.school_change_lesson(p_lesson_id uuid, p_action text, p_date date default null, p_start time default null, p_end time default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_l public.school_lessons; v_who uuid[]; v_label text;
begin
    select * into v_l from public.school_lessons where id = p_lesson_id for update;
    if v_l.id is null or not (public.school_level(v_l.band_id) >= 2 or public.school_teaches_class(v_l.class_id)) then
        raise exception 'Non hai il permesso di modificare questa lezione';
    end if;
    if exists (select 1 from public.school_attendance where lesson_id = p_lesson_id) then
        raise exception 'L''appello di questa lezione è già stato fatto: non si può più spostare, annullare o eliminare';
    end if;
    v_who := public.school_audience(v_l.class_id, v_l.student_id);
    v_label := public.school_class_label(v_l.class_id);
    if p_action = 'move' then
        if p_date is null or p_start is null or p_end is null or p_end <= p_start then raise exception 'Controlla data e orario'; end if;
        if not exists (select 1 from public.school_classes c join public.school_years y on y.id = c.year_id
                       where c.id = v_l.class_id and p_date between y.starts_on and y.ends_on) then
            raise exception 'La data è fuori dall''anno scolastico';
        end if;
        update public.school_lessons set lesson_date = p_date, start_time = p_start, end_time = p_end, moved = true, status = 'scheduled', reminded_at = null
        where id = p_lesson_id;
        perform public.school_notify(v_l.band_id, v_who, 'Lezione spostata', v_label || ': ora è ' || public.school_when(p_date, p_start, p_end), p_lesson_id);
    elsif p_action in ('cancel', 'restore') then
        update public.school_lessons set status = case p_action when 'cancel' then 'cancelled' else 'scheduled' end where id = p_lesson_id;
        if v_l.lesson_date >= public.school_today() then
            perform public.school_notify(v_l.band_id, v_who, case p_action when 'cancel' then 'Lezione annullata' else 'Lezione confermata' end,
                v_label || ': ' || public.school_when(v_l.lesson_date, v_l.start_time, v_l.end_time), p_lesson_id);
        end if;
    elsif p_action = 'delete' then
        if v_l.slot_id is not null then raise exception 'Questa lezione viene dall''orario: puoi annullarla'; end if;
        if v_l.lesson_date >= public.school_today() and v_l.status = 'scheduled' then
            perform public.school_notify(v_l.band_id, v_who, 'Lezione annullata', v_label || ': ' || public.school_when(v_l.lesson_date, v_l.start_time, v_l.end_time));
        end if;
        delete from public.school_lessons where id = p_lesson_id;
    else raise exception 'Azione non prevista';
    end if;
end;
$$;

-- Elenco delle lezioni in un periodo, in ordine di data e ora.
--   senza allievo: quelle che l'utente segue come segreteria (tutte) o come insegnante (le sue);
--   con l'allievo: le sue, con la presenza. Le vede lui, la segreteria e l'insegnante (solo per le proprie classi).
create or replace function public.school_lesson_list(p_band_id uuid, p_from date, p_to date, p_student_id uuid default null)
returns jsonb language sql stable security definer set search_path = public
as $$
    with me as (
        select public.school_level(p_band_id) >= 1 as staff, public.school_my_teacher_id(p_band_id) as teacher,
               coalesce(public.school_my_student_id(p_band_id) = p_student_id, false) as own
    )
    select coalesce(jsonb_agg(x order by x.lesson_date, x.start_time, x.course, x.class), '[]'::jsonb)
    from (
        select l.id, l.lesson_date, to_char(l.start_time, 'HH24:MI') as start_time, to_char(l.end_time, 'HH24:MI') as end_time,
               l.status, l.moved, l.slot_id is null as extra, l.topic, l.homework, l.class_id, c.name as class, co.name as course, co.kind, i.icon,
               t.full_name as teacher, l.student_id, st.full_name as student,
               exists (select 1 from public.school_attendance a where a.lesson_id = l.id) as marked,
               (select count(*) from public.school_enrollments e where e.class_id = l.class_id) as class_size,
               mine.status as my_status, coalesce(mine.justified, false) as my_justified, mine.reason as my_reason
        from public.school_lessons l
        cross join me
        join public.school_classes c on c.id = l.class_id
        join public.school_courses co on co.id = c.course_id
        left join public.instruments i on i.id = co.instrument_id
        left join public.school_teachers t on t.id = c.teacher_id
        left join public.school_students st on st.id = l.student_id
        left join public.school_attendance mine on mine.lesson_id = l.id and mine.student_id = p_student_id
        where l.band_id = p_band_id and l.lesson_date between p_from and p_to
          and (me.staff or c.teacher_id = me.teacher or me.own)
          and (p_student_id is null and (me.staff or c.teacher_id = me.teacher)
               or l.student_id = p_student_id
               or mine.lesson_id is not null
               or (l.student_id is null and exists (select 1 from public.school_enrollments e
                       where e.class_id = l.class_id and e.student_id = p_student_id and e.enrolled_on <= l.lesson_date)))
    ) x
$$;

-- Una lezione: chi la segue vede tutti gli allievi e l'appello, l'allievo solo la propria riga
create or replace function public.school_lesson(p_lesson_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_l public.school_lessons; v_view boolean; v_teaches boolean; v_me uuid; v_in uuid[]; v_out jsonb;
begin
    select * into v_l from public.school_lessons where id = p_lesson_id;
    if v_l.id is null then return null; end if;
    v_teaches := public.school_teaches_class(v_l.class_id);
    v_view := public.school_level(v_l.band_id) >= 1 or v_teaches;
    -- chi e' stato segnato resta nell'elenco anche se poi ha lasciato la classe
    v_in := public.school_audience(v_l.class_id, v_l.student_id) || coalesce((select array_agg(a.student_id) from public.school_attendance a where a.lesson_id = v_l.id), '{}');
    v_me := public.school_my_student_id(v_l.band_id);
    if not v_view and not coalesce(v_me = any (v_in), false) then return null; end if;
    select jsonb_build_object(
        'id', v_l.id, 'band_id', v_l.band_id, 'lesson_date', v_l.lesson_date, 'start_time', to_char(v_l.start_time, 'HH24:MI'), 'end_time', to_char(v_l.end_time, 'HH24:MI'),
        'status', v_l.status, 'moved', v_l.moved, 'extra', v_l.slot_id is null, 'topic', v_l.topic, 'homework', v_l.homework,
        'class_id', v_l.class_id, 'class', c.name, 'course', co.name, 'kind', co.kind, 'teacher', t.full_name, 'student_id', v_l.student_id,
        'staff_view', v_view,
        'can_mark', v_teaches or public.school_is_director(v_l.band_id),
        'can_edit', v_teaches or public.school_level(v_l.band_id) >= 2,
        'roster', (select coalesce(jsonb_agg(jsonb_build_object('student_id', s.id, 'full_name', s.full_name, 'status', a.status,
                          'justified', coalesce(a.justified, false), 'reason', a.reason) order by s.full_name), '[]')
                   from public.school_students s left join public.school_attendance a on a.lesson_id = v_l.id and a.student_id = s.id
                   where s.id = any (v_in) and (v_view or s.id = v_me)))
    into v_out
    from public.school_classes c join public.school_courses co on co.id = c.course_id left join public.school_teachers t on t.id = c.teacher_id
    where c.id = v_l.class_id;
    return v_out;
end;
$$;

-- Appello (un allievo alla volta) e registro. p_attendance = [{"student_id": "...", "status": "present|late|absent" o null per togliere}]
create or replace function public.school_save_register(p_lesson_id uuid, p_topic text, p_homework text, p_attendance jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_l public.school_lessons; v_who uuid[]; v_home text := nullif(btrim(p_homework), '');
begin
    select * into v_l from public.school_lessons where id = p_lesson_id for update;
    if v_l.id is null or not (public.school_teaches_class(v_l.class_id) or public.school_is_director(v_l.band_id)) then
        raise exception 'Solo l''insegnante della classe o la direzione può compilare il registro';
    end if;
    if v_l.status = 'cancelled' then raise exception 'La lezione è annullata'; end if;
    if v_l.lesson_date > public.school_today() then raise exception 'La lezione non si è ancora svolta'; end if;
    v_who := public.school_audience(v_l.class_id, v_l.student_id);
    if exists (select 1 from jsonb_to_recordset(coalesce(p_attendance, '[]')) x(student_id uuid, status text)
               where not (x.student_id = any (v_who))
                 and not exists (select 1 from public.school_attendance a where a.lesson_id = v_l.id and a.student_id = x.student_id)) then
        raise exception 'Un allievo non fa parte di questa lezione';
    end if;
    delete from public.school_attendance a using jsonb_to_recordset(coalesce(p_attendance, '[]')) x(student_id uuid, status text)
    where a.lesson_id = v_l.id and a.student_id = x.student_id and x.status is null;
    insert into public.school_attendance as a (lesson_id, student_id, band_id, status)
    select v_l.id, x.student_id, v_l.band_id, x.status
    from jsonb_to_recordset(coalesce(p_attendance, '[]')) x(student_id uuid, status text) where x.status is not null
    on conflict (lesson_id, student_id) do update
        set status = excluded.status, marked_at = now(), justified = a.justified and excluded.status = 'absent',
            reason = case when excluded.status = 'absent' then a.reason end;
    update public.school_lessons set topic = nullif(btrim(p_topic), ''), homework = v_home where id = v_l.id;
    if v_home is not null and v_home is distinct from v_l.homework then
        perform public.school_notify(v_l.band_id, v_who, 'Compiti: ' || public.school_class_label(v_l.class_id), left(v_home, 200), v_l.id);
    end if;
end;
$$;

-- Giustifica (o toglie la giustificazione a) un'assenza: insegnante, segreteria o direzione
create or replace function public.school_justify(p_lesson_id uuid, p_student_id uuid, p_justified boolean, p_reason text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_l public.school_lessons;
begin
    select * into v_l from public.school_lessons where id = p_lesson_id;
    if v_l.id is null or not (public.school_teaches_class(v_l.class_id) or public.school_level(v_l.band_id) >= 2) then
        raise exception 'Non hai il permesso di giustificare questa assenza';
    end if;
    update public.school_attendance set justified = p_justified, reason = case when p_justified then nullif(btrim(p_reason), '') end
    where lesson_id = p_lesson_id and student_id = p_student_id and status = 'absent';
    if not found then raise exception 'Non risulta un''assenza da giustificare'; end if;
end;
$$;

-- Righe del report presenze: una per lezione svolta e allievo. La segreteria vede tutto, l'insegnante solo le proprie classi.
create or replace function public.school_report(p_band_id uuid, p_from date, p_to date, p_class_id uuid default null, p_student_id uuid default null, p_unjustified boolean default false)
returns jsonb language sql stable security definer set search_path = public
as $$
    with me as (select public.school_level(p_band_id) >= 1 as staff, public.school_my_teacher_id(p_band_id) as teacher)
    select coalesce(jsonb_agg(jsonb_build_object('lesson_id', l.id, 'lesson_date', l.lesson_date, 'start_time', to_char(l.start_time, 'HH24:MI'), 'end_time', to_char(l.end_time, 'HH24:MI'),
               'class_id', c.id, 'class', c.name, 'course', co.name, 'teacher', t.full_name, 'individual', l.student_id is not null,
               'student_id', s.id, 'student', s.full_name, 'status', a.status, 'justified', a.justified, 'reason', a.reason)
           order by l.lesson_date, l.start_time, co.name, c.name, s.full_name), '[]'::jsonb)
    from public.school_attendance a
    join public.school_lessons l on l.id = a.lesson_id
    join public.school_classes c on c.id = l.class_id
    join public.school_courses co on co.id = c.course_id
    join public.school_students s on s.id = a.student_id
    left join public.school_teachers t on t.id = c.teacher_id
    cross join me
    where l.band_id = p_band_id and l.lesson_date between p_from and p_to
      and (me.staff or c.teacher_id = me.teacher)
      and (p_class_id is null or c.id = p_class_id)
      and (p_student_id is null or s.id = p_student_id)
      and (not p_unjustified or (a.status = 'absent' and not a.justified))
$$;

-- ---------------------------------------------------------------------
-- Promemoria: la sera prima (dalle 18, ora italiana) agli allievi con lezione il giorno dopo
-- ---------------------------------------------------------------------
create or replace function public.school_send_reminders()
returns int language plpgsql security definer set search_path = public as $$
declare v_l record; v_n int := 0;
begin
    if extract(hour from now() at time zone 'Europe/Rome') < 18 then return 0; end if;
    for v_l in
        select l.* from public.school_lessons l
        where l.lesson_date = public.school_today() + 1 and l.status = 'scheduled' and l.reminded_at is null
        for update skip locked
    loop
        perform public.school_notify(v_l.band_id, public.school_audience(v_l.class_id, v_l.student_id), 'Domani hai lezione',
            public.school_class_label(v_l.class_id) || ', dalle ' || to_char(v_l.start_time, 'HH24:MI') || ' alle ' || to_char(v_l.end_time, 'HH24:MI'), v_l.id);
        update public.school_lessons set reminded_at = now() where id = v_l.id;
        v_n := v_n + 1;
    end loop;
    return v_n;
end;
$$;

-- ---------------------------------------------------------------------
-- Chi puo' chiamare le funzioni: solo utenti con l'accesso, e mai quelle interne
-- ---------------------------------------------------------------------
do $$
declare f record;
begin
    for f in select p.oid::regprocedure as sig, p.proname from pg_proc p
             where p.pronamespace = 'public'::regnamespace and (p.proname like 'school\_%' or p.proname = 'my_schools') loop
        execute format('revoke all on function %s from public, anon, authenticated', f.sig);
        if f.proname not like 'school\_int\_%' and f.proname not in ('school_new_code', 'school_audience', 'school_notify', 'school_when', 'school_class_label', 'school_lesson_is_empty',
                             'school_generate', 'school_slot_before_delete', 'school_account_changed', 'school_member_user', 'school_send_reminders') then
            execute format('grant execute on function %s to authenticated', f.sig);
        end if;
    end loop;
end;
$$;
grant execute on function public.school_invite_info(text) to anon;

commit;

-- Pianificazione dei promemoria, ogni ora (pg_cron, gia' attivo per eventi e ricorrenze)
do $$
begin
    create extension if not exists pg_cron;
    perform cron.unschedule('bandapp-scuola-promemoria') where exists (select 1 from cron.job where jobname = 'bandapp-scuola-promemoria');
    perform cron.schedule('bandapp-scuola-promemoria', '5 * * * *', 'select public.school_send_reminders()');
exception when others then
    raise notice 'pg_cron non disponibile (%): i promemoria delle lezioni non partiranno finche'' non e'' attivo.', sqlerrm;
end;
$$;

-- L'app vede subito le funzioni nuove
notify pgrst, 'reload schema';
