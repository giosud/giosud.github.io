-- =====================================================================
-- diAPPason - SCUOLA DI MUSICA, parte 2 (dicembre 2026)
-- Voti e andamento, note private, chiusure per le vacanze, nuovo anno scolastico.
-- Da eseguire dopo 01_scuola.sql. Si puo' rieseguire senza perdere dati.
-- Per tornare indietro: 99_annulla_scuola.sql (toglie sia 01 sia 02).
--
-- Voti: li leggono la direzione (e chi ha il permesso Valutazioni in lettura) e l'insegnante per le proprie classi.
--       L'allievo vede solo i propri voti resi visibili, mai le note private ne' le segnalazioni. La segreteria non li vede.
-- Nuovo anno: si prepara mentre quello in corso continua; quando si apre, i dati del vecchio si cancellano per sempre.
-- =====================================================================

begin;

do $$
begin
    if to_regclass('public.school_lessons') is null then raise exception 'Prima va eseguito 01_scuola.sql'; end if;
end;
$$;

-- ---------------------------------------------------------------------
-- Tabelle
-- ---------------------------------------------------------------------
create unique index if not exists school_years_one_preparing on public.school_years (band_id) where status = 'preparing';

create table if not exists public.school_settings (
    band_id      uuid primary key references public.bands (id) on delete cascade,
    min_average  numeric(3, 1) not null default 6 check (min_average between 1 and 10),
    drop_points  numeric(3, 1) not null default 1 check (drop_points between 0.5 and 9),
    max_absence  smallint not null default 25 check (max_absence between 1 and 100)
);

create table if not exists public.school_grades (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    class_id    uuid not null,
    student_id  uuid not null,
    grade_date  date not null,
    value       smallint not null check (value between 1 and 10),
    kind        text not null default 'altro' check (kind in ('scale', 'brano', 'lettura', 'teoria', 'esame', 'altro')),
    comment     text check (comment is null or char_length(comment) <= 500),
    visible     boolean not null default true,
    created_at  timestamptz not null default now(),
    foreign key (class_id, band_id) references public.school_classes (id, band_id) on delete cascade,
    foreign key (student_id, band_id) references public.school_students (id, band_id) on delete cascade
);
create index if not exists school_grades_class_idx on public.school_grades (class_id, student_id, grade_date);
create index if not exists school_grades_student_idx on public.school_grades (student_id);

-- Separate dai voti: l'allievo non le vede mai e non entrano nei report
create table if not exists public.school_private_notes (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    class_id    uuid not null,
    student_id  uuid not null,
    body        text not null check (char_length(btrim(body)) between 1 and 1000),
    created_at  timestamptz not null default now(),
    foreign key (class_id, band_id) references public.school_classes (id, band_id) on delete cascade,
    foreign key (student_id, band_id) references public.school_students (id, band_id) on delete cascade
);
create index if not exists school_private_notes_idx on public.school_private_notes (class_id, student_id);

-- Periodi senza lezioni (vacanze, festivita')
create table if not exists public.school_closures (
    id          uuid primary key default gen_random_uuid(),
    band_id     uuid not null references public.bands (id) on delete cascade,
    name        text not null check (char_length(btrim(name)) between 1 and 60),
    starts_on   date not null,
    ends_on     date not null,
    constraint school_closures_dates check (ends_on >= starts_on and ends_on <= starts_on + 120)
);
create index if not exists school_closures_band_idx on public.school_closures (band_id, starts_on);

-- La lezione annullata da una chiusura ricorda quale: togliendo la chiusura torna in programma
alter table public.school_lessons add column if not exists closure_id uuid references public.school_closures (id) on delete set null;

-- Anno in preparazione: che cosa NON passa al nuovo anno e l'anno di corso degli allievi che continuano
create table if not exists public.school_next_drops (
    year_id  uuid not null references public.school_years (id) on delete cascade,
    kind     text not null check (kind in ('student', 'teacher', 'course', 'book')),
    item_id  uuid not null,
    primary key (year_id, kind, item_id)
);
create table if not exists public.school_next_students (
    year_id      uuid not null references public.school_years (id) on delete cascade,
    student_id   uuid not null references public.school_students (id) on delete cascade,
    course_year  smallint check (course_year between 1 and 20),
    primary key (year_id, student_id)
);

-- ---------------------------------------------------------------------
-- Chi puo' fare cosa
-- ---------------------------------------------------------------------
-- L'insegnante lavora solo sull'anno in corso: le classi in preparazione le vede quando l'anno si apre
create or replace function public.school_teaches_class(p_class_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_classes c join public.school_teachers t on t.id = c.teacher_id
                   join public.school_years y on y.id = c.year_id and y.status = 'current'
                   where c.id = p_class_id and t.user_id = auth.uid())
$$;

create or replace function public.school_teaches_course(p_course_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_classes c join public.school_teachers t on t.id = c.teacher_id
                   join public.school_years y on y.id = c.year_id and y.status = 'current'
                   where c.course_id = p_course_id and t.user_id = auth.uid())
$$;

create or replace function public.school_teaches_student(p_student_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select exists (select 1 from public.school_enrollments e
                   join public.school_classes c on c.id = e.class_id
                   join public.school_teachers t on t.id = c.teacher_id
                   join public.school_years y on y.id = c.year_id and y.status = 'current'
                   where e.student_id = p_student_id and t.user_id = auth.uid())
$$;

create or replace function public.school_reads_grades(p_band_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$ select public.school_level(p_band_id) >= 1 and public.has_perm(p_band_id, 'grades', 1) $$;

create or replace function public.school_writes_grades(p_class_id uuid)
returns boolean language sql stable security definer set search_path = public
as $$
    select public.school_teaches_class(p_class_id)
        or exists (select 1 from public.school_classes c join public.school_years y on y.id = c.year_id and y.status = 'current'
                   where c.id = p_class_id and public.school_level(c.band_id) >= 1 and public.has_perm(c.band_id, 'grades', 2))
$$;

create or replace function public.school_get_settings(p_band_id uuid)
returns jsonb language sql stable security definer set search_path = public
as $$
    select jsonb_build_object('min_average', coalesce(s.min_average, 6), 'drop_points', coalesce(s.drop_points, 1), 'max_absence', coalesce(s.max_absence, 25))
    from (select 1) x left join public.school_settings s on s.band_id = p_band_id
$$;

-- ---------------------------------------------------------------------
-- Sicurezza a livello di riga
-- ---------------------------------------------------------------------
alter table public.school_settings       enable row level security;
alter table public.school_grades         enable row level security;
alter table public.school_private_notes  enable row level security;
alter table public.school_closures       enable row level security;
alter table public.school_next_drops     enable row level security;   -- nessuna regola: si leggono solo con le funzioni
alter table public.school_next_students  enable row level security;

drop policy if exists school_grades_select on public.school_grades;
create policy school_grades_select on public.school_grades for select to authenticated
using (public.school_reads_grades(band_id) or public.school_teaches_class(class_id)
       or (visible and student_id = public.school_my_student_id(band_id)));
drop policy if exists school_grades_delete on public.school_grades;
create policy school_grades_delete on public.school_grades for delete to authenticated using (public.school_writes_grades(class_id));

drop policy if exists school_private_notes_select on public.school_private_notes;
create policy school_private_notes_select on public.school_private_notes for select to authenticated
using (public.school_reads_grades(band_id) or public.school_teaches_class(class_id));
drop policy if exists school_private_notes_delete on public.school_private_notes;
create policy school_private_notes_delete on public.school_private_notes for delete to authenticated using (public.school_writes_grades(class_id));

drop policy if exists school_closures_select on public.school_closures;
create policy school_closures_select on public.school_closures for select to authenticated using (public.school_can_see(band_id));

revoke all on public.school_settings, public.school_grades, public.school_private_notes, public.school_closures,
    public.school_next_drops, public.school_next_students from anon, authenticated;
grant select, delete on public.school_grades, public.school_private_notes to authenticated;
grant select on public.school_closures to authenticated;

-- ---------------------------------------------------------------------
-- Voti, note e andamento
-- ---------------------------------------------------------------------
create or replace function public.school_save_grade(p_id uuid, p_class_id uuid, p_student_id uuid, p_date date, p_value int, p_kind text, p_comment text, p_visible boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_class public.school_classes; v_old public.school_grades; v_id uuid;
begin
    select * into v_class from public.school_classes where id = p_class_id;
    if v_class.id is null or not public.school_writes_grades(p_class_id) then raise exception 'Solo l''insegnante della classe o la direzione può scrivere i voti'; end if;
    if p_value is null or p_value not between 1 and 10 then raise exception 'Il voto va da 1 a 10'; end if;
    if p_date is null or p_date > public.school_today() then raise exception 'La data del voto non può essere futura'; end if;
    if not exists (select 1 from public.school_years y where y.id = v_class.year_id and p_date between y.starts_on and y.ends_on) then
        raise exception 'La data è fuori dall''anno scolastico';
    end if;
    if p_id is null then
        if not exists (select 1 from public.school_enrollments where class_id = p_class_id and student_id = p_student_id) then
            raise exception 'L''allievo non è iscritto a questa classe';
        end if;
        insert into public.school_grades (band_id, class_id, student_id, grade_date, value, kind, comment, visible)
        values (v_class.band_id, p_class_id, p_student_id, p_date, p_value, p_kind, nullif(btrim(p_comment), ''), coalesce(p_visible, true)) returning id into v_id;
    else
        select * into v_old from public.school_grades where id = p_id for update;
        if v_old.id is null or v_old.class_id <> p_class_id or v_old.student_id <> p_student_id then raise exception 'Voto non trovato'; end if;
        update public.school_grades set grade_date = p_date, value = p_value, kind = p_kind, comment = nullif(btrim(p_comment), ''), visible = coalesce(p_visible, true)
        where id = p_id returning id into v_id;
    end if;
    -- il voto non si scrive nell'avviso: passa dai servizi di notifica dei telefoni
    if coalesce(p_visible, true) and not coalesce(v_old.visible, false) then
        perform public.school_notify(v_class.band_id, array[p_student_id], 'Nuovo voto', public.school_class_label(p_class_id) || ': lo trovi in «Scuola».');
    end if;
    return v_id;
end;
$$;

create or replace function public.school_save_note(p_id uuid, p_class_id uuid, p_student_id uuid, p_body text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_class public.school_classes; v_id uuid;
begin
    select * into v_class from public.school_classes where id = p_class_id;
    if v_class.id is null or not public.school_writes_grades(p_class_id) then raise exception 'Solo l''insegnante della classe o la direzione può scrivere le note'; end if;
    if p_id is null then
        if not exists (select 1 from public.school_enrollments where class_id = p_class_id and student_id = p_student_id) then
            raise exception 'L''allievo non è iscritto a questa classe';
        end if;
        insert into public.school_private_notes (band_id, class_id, student_id, body) values (v_class.band_id, p_class_id, p_student_id, btrim(p_body)) returning id into v_id;
    else
        update public.school_private_notes set body = btrim(p_body) where id = p_id and class_id = p_class_id and student_id = p_student_id returning id into v_id;
        if v_id is null then raise exception 'Nota non trovata'; end if;
    end if;
    return v_id;
end;
$$;

-- Una riga per allievo e classe, con voti e conteggio delle presenze. Media e segnalazioni le calcola l'app: qui non si salva nulla.
create or replace function public.school_trend(p_band_id uuid, p_class_id uuid default null, p_student_id uuid default null)
returns jsonb language sql stable security definer set search_path = public
as $$
    select coalesce(jsonb_agg(jsonb_build_object('class_id', c.id, 'class', c.name, 'course', co.name, 'teacher', t.full_name,
               'student_id', s.id, 'student', s.full_name, 'can_write', public.school_writes_grades(c.id),
               'enrolled', exists (select 1 from public.school_enrollments e where e.class_id = c.id and e.student_id = s.id),
               'held', (select count(*) from public.school_attendance a join public.school_lessons l on l.id = a.lesson_id where l.class_id = c.id and a.student_id = s.id),
               'absent', (select count(*) from public.school_attendance a join public.school_lessons l on l.id = a.lesson_id where l.class_id = c.id and a.student_id = s.id and a.status = 'absent'),
               'grades', (select coalesce(jsonb_agg(to_jsonb(g) order by g.grade_date, g.created_at), '[]') from public.school_grades g where g.class_id = c.id and g.student_id = s.id),
               'notes', case when p_student_id is null then '[]'::jsonb else
                        (select coalesce(jsonb_agg(to_jsonb(n) order by n.created_at), '[]') from public.school_private_notes n where n.class_id = c.id and n.student_id = s.id) end)
           order by co.name, c.name, s.full_name), '[]'::jsonb)
    from public.school_classes c
    join public.school_years y on y.id = c.year_id and y.status = 'current'
    join public.school_courses co on co.id = c.course_id
    left join public.school_teachers t on t.id = c.teacher_id
    join public.school_students s on s.id in (select e.student_id from public.school_enrollments e where e.class_id = c.id
                                              union select g.student_id from public.school_grades g where g.class_id = c.id)
    where c.band_id = p_band_id and (public.school_reads_grades(p_band_id) or public.school_teaches_class(c.id))
      and (p_class_id is null or c.id = p_class_id) and (p_student_id is null or s.id = p_student_id)
$$;

-- I voti visibili dell'allievo che chiama
create or replace function public.school_my_grades(p_band_id uuid)
returns jsonb language sql stable security definer set search_path = public
as $$
    select coalesce(jsonb_agg(jsonb_build_object('id', g.id, 'class_id', g.class_id, 'course', co.name, 'grade_date', g.grade_date, 'value', g.value,
               'kind', g.kind, 'comment', g.comment, 'visible', true) order by g.grade_date, g.created_at), '[]'::jsonb)
    from public.school_grades g join public.school_classes c on c.id = g.class_id join public.school_courses co on co.id = c.course_id
    where g.band_id = p_band_id and g.visible and g.student_id = public.school_my_student_id(p_band_id)
$$;

create or replace function public.school_save_settings(p_band_id uuid, p_min_average numeric, p_drop_points numeric, p_max_absence int)
returns void language plpgsql security definer set search_path = public as $$
begin
    if not public.school_is_director(p_band_id) then raise exception 'Solo la direzione può cambiare le soglie'; end if;
    insert into public.school_settings values (p_band_id, p_min_average, p_drop_points, p_max_absence)
    on conflict (band_id) do update set min_average = excluded.min_average, drop_points = excluded.drop_points, max_absence = excluded.max_absence;
exception when check_violation or numeric_value_out_of_range then raise exception 'Controlla i valori delle soglie';
end;
$$;

-- ---------------------------------------------------------------------
-- Chiusure
-- ---------------------------------------------------------------------
-- Le lezioni create dall'orario: nessuna per un anno in preparazione, gia' annullate se cadono in una chiusura
create or replace function public.school_int_lesson_insert()
returns trigger language plpgsql security definer set search_path = public as $$
begin
    if exists (select 1 from public.school_classes c join public.school_years y on y.id = c.year_id where c.id = new.class_id and y.status = 'preparing') then
        return null;
    end if;
    if new.slot_id is not null then
        select k.id into new.closure_id from public.school_closures k
        where k.band_id = new.band_id and new.lesson_date between k.starts_on and k.ends_on order by k.starts_on limit 1;
        if new.closure_id is not null then new.status := 'cancelled'; end if;
    end if;
    return new;
end;
$$;
drop trigger if exists school_lessons_bi on public.school_lessons;
create trigger school_lessons_bi before insert on public.school_lessons for each row execute function public.school_int_lesson_insert();

-- Ripristinata o spostata a mano, la lezione non dipende piu' dalla chiusura
create or replace function public.school_int_lesson_update()
returns trigger language plpgsql set search_path = public as $$
begin
    if new.closure_id is not null and (new.status = 'scheduled' or new.lesson_date <> old.lesson_date) then new.closure_id := null; end if;
    return new;
end;
$$;
drop trigger if exists school_lessons_bu on public.school_lessons;
create trigger school_lessons_bu before update on public.school_lessons for each row execute function public.school_int_lesson_update();

-- Annulla le lezioni nel periodo che non hanno appello ne' registro; restituisce gli allievi interessati da oggi in poi
create or replace function public.school_int_apply_closure(p_id uuid)
returns uuid[] language plpgsql security definer set search_path = public as $$
declare v_who uuid[];
begin
    with hit as (
        update public.school_lessons l set status = 'cancelled', closure_id = p_id
        from public.school_closures k
        where k.id = p_id and l.band_id = k.band_id and l.lesson_date between k.starts_on and k.ends_on
          and l.status = 'scheduled' and public.school_lesson_is_empty(l.id)
        returning l.class_id, l.student_id, l.lesson_date)
    select coalesce(array_agg(distinct a.id), '{}') into v_who
    from hit cross join lateral unnest(public.school_audience(hit.class_id, hit.student_id)) a(id) where hit.lesson_date >= public.school_today();
    return v_who;
end;
$$;

create or replace function public.school_int_period(p_from date, p_to date)
returns text language sql immutable set search_path = public
as $$ select case when p_from = p_to then 'il ' || to_char(p_from, 'DD/MM') else 'dal ' || to_char(p_from, 'DD/MM') || ' al ' || to_char(p_to, 'DD/MM') end $$;

create or replace function public.school_save_closure(p_id uuid, p_band_id uuid, p_name text, p_from date, p_to date)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_who uuid[];
begin
    if public.school_level(p_band_id) < 2 then raise exception 'Non hai il permesso di gestire la scuola'; end if;
    if p_from is null or p_to is null or p_to < p_from or p_to > p_from + 120 then raise exception 'Controlla le date della chiusura'; end if;
    if p_id is null then
        insert into public.school_closures (band_id, name, starts_on, ends_on) values (p_band_id, btrim(p_name), p_from, p_to) returning id into v_id;
    else
        update public.school_closures set name = btrim(p_name), starts_on = p_from, ends_on = p_to where id = p_id and band_id = p_band_id returning id into v_id;
        if v_id is null then raise exception 'Chiusura non trovata'; end if;
        update public.school_lessons set status = 'scheduled' where closure_id = v_id and lesson_date not between p_from and p_to;
    end if;
    v_who := public.school_int_apply_closure(v_id);
    perform public.school_notify(p_band_id, v_who, 'Scuola chiusa: ' || btrim(p_name), 'Niente lezioni ' || public.school_int_period(p_from, p_to) || '.');
    return v_id;
end;
$$;

-- Tolta la chiusura, le sue lezioni tornano in programma (se un'altra chiusura non copre lo stesso giorno)
create or replace function public.school_delete_closure(p_id uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v_k public.school_closures; v_who uuid[]; v_other uuid;
begin
    select * into v_k from public.school_closures where id = p_id;
    if v_k.id is null or public.school_level(v_k.band_id) < 2 then raise exception 'Non hai il permesso di gestire la scuola'; end if;
    with hit as (update public.school_lessons set status = 'scheduled' where closure_id = p_id returning class_id, student_id, lesson_date)
    select coalesce(array_agg(distinct a.id), '{}') into v_who
    from hit cross join lateral unnest(public.school_audience(hit.class_id, hit.student_id)) a(id) where hit.lesson_date >= public.school_today();
    delete from public.school_closures where id = p_id;
    for v_other in select id from public.school_closures where band_id = v_k.band_id and starts_on <= v_k.ends_on and ends_on >= v_k.starts_on loop
        perform public.school_int_apply_closure(v_other);
    end loop;
    perform public.school_notify(v_k.band_id, v_who, 'Chiusura tolta: ' || v_k.name, 'Le lezioni ' || public.school_int_period(v_k.starts_on, v_k.ends_on) || ' tornano in programma.');
end;
$$;

-- ---------------------------------------------------------------------
-- Funzioni di 01_scuola.sql estese (stessi parametri)
-- ---------------------------------------------------------------------
create or replace function public.school_save_slot(p_id uuid, p_class_id uuid, p_student_id uuid, p_weekday int, p_start time, p_end time, p_valid_from date default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_class public.school_classes; v_old public.school_slots; v_id uuid; v_today date := public.school_today(); v_day text; v_next boolean;
begin
    select * into v_class from public.school_classes where id = p_class_id;
    if v_class.id is null or not (public.school_level(v_class.band_id) >= 2 or public.school_teaches_class(p_class_id)) then
        raise exception 'Non hai il permesso di gestire l''orario di questa classe';
    end if;
    select y.status = 'preparing' into v_next from public.school_years y where y.id = v_class.year_id;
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
    if v_next then return v_id; end if;   -- anno in preparazione: niente lezioni ne' avvisi finche' non si apre
    v_day := (array['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'])[p_weekday];
    perform public.school_notify(v_class.band_id, public.school_audience(p_class_id, p_student_id),
        case when p_id is null then 'Nuovo orario di lezione' else 'Orario di lezione cambiato' end,
        public.school_class_label(p_class_id) || ': ogni ' || v_day || ' dalle ' || to_char(p_start, 'HH24:MI') || ' alle ' || to_char(p_end, 'HH24:MI'));
    return v_id;
end;
$$;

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
        'enrollments', (select coalesce(jsonb_agg(to_jsonb(e)), '[]') from public.school_enrollments e
                        join public.school_classes c on c.id = e.class_id join public.school_years y on y.id = c.year_id and y.status = 'current' where e.band_id = p_band_id),
        'books', (select coalesce(jsonb_agg(to_jsonb(k) order by k.title), '[]') from public.school_books k where k.band_id = p_band_id),
        'assignments', (select coalesce(jsonb_agg(to_jsonb(a)), '[]') from public.school_book_assignments a where a.band_id = p_band_id),
        'slots', (select coalesce(jsonb_agg(to_jsonb(s) order by s.weekday, s.start_time), '[]') from public.school_slots s
                  join public.school_classes c on c.id = s.class_id join public.school_years y on y.id = c.year_id and y.status = 'current' where s.band_id = p_band_id),
        -- da qui in poi: aggiunte di questo script
        'closures', (select coalesce(jsonb_agg(to_jsonb(k) order by k.starts_on), '[]') from public.school_closures k where k.band_id = p_band_id),
        'settings', public.school_get_settings(p_band_id),
        'next_year', (select to_jsonb(y) from public.school_years y where y.band_id = p_band_id and y.status = 'preparing' and public.school_level(p_band_id) >= 1),
        'reads_grades', public.school_reads_grades(p_band_id))
$$;

-- ---------------------------------------------------------------------
-- Nuovo anno scolastico
-- ---------------------------------------------------------------------
create or replace function public.school_int_next(p_band_id uuid)
returns uuid language sql stable security definer set search_path = public
as $$ select id from public.school_years where band_id = p_band_id and status = 'preparing' $$;

-- L'anno in preparazione, nella stessa forma di school_data. Gli allievi hanno l'anno di corso nuovo;
-- "dropped" dice chi e che cosa non passa. Lo vede chi organizza la scuola.
create or replace function public.school_next_data(p_band_id uuid)
returns jsonb language sql stable security definer set search_path = public
as $$
    select jsonb_build_object(
        'year', to_jsonb(y),
        'courses', (select coalesce(jsonb_agg(to_jsonb(c) order by c.kind, c.name), '[]') from public.school_courses c
                    where c.band_id = y.band_id and not exists (select 1 from public.school_next_drops d where d.year_id = y.id and d.kind = 'course' and d.item_id = c.id)),
        'classes', (select coalesce(jsonb_agg(to_jsonb(c) order by c.name), '[]') from public.school_classes c where c.year_id = y.id),
        'teachers', (select coalesce(jsonb_agg(to_jsonb(t) order by t.full_name), '[]') from public.school_teachers t where t.band_id = y.band_id),
        'students', (select coalesce(jsonb_agg(to_jsonb(s) || jsonb_build_object('course_year', case when n.student_id is null then s.course_year else n.course_year end) order by s.full_name), '[]')
                     from public.school_students s left join public.school_next_students n on n.year_id = y.id and n.student_id = s.id where s.band_id = y.band_id),
        'enrollments', (select coalesce(jsonb_agg(to_jsonb(e)), '[]') from public.school_enrollments e join public.school_classes c on c.id = e.class_id where c.year_id = y.id),
        'slots', (select coalesce(jsonb_agg(to_jsonb(s) order by s.weekday, s.start_time), '[]') from public.school_slots s join public.school_classes c on c.id = s.class_id where c.year_id = y.id),
        'closures', (select coalesce(jsonb_agg(to_jsonb(k) order by k.starts_on), '[]') from public.school_closures k where k.band_id = y.band_id),
        'dropped', (select coalesce(jsonb_agg(d.item_id), '[]') from public.school_next_drops d where d.year_id = y.id))
    from public.school_years y where y.id = public.school_int_next(p_band_id) and public.school_level(p_band_id) >= 2
$$;

-- Prepara il nuovo anno copiando cio' che si sceglie da quello in corso, che non cambia
create or replace function public.school_prepare_year(p_band_id uuid, p_name text, p_from date, p_to date,
    p_students boolean, p_teachers boolean, p_courses boolean, p_classes boolean, p_books boolean, p_schedule boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_old uuid; v_new uuid; v_c record; v_class uuid; v_classes boolean := p_courses and p_classes; v_schedule boolean := p_courses and p_classes and p_schedule;
begin
    if not public.school_is_director(p_band_id) then raise exception 'Solo la direzione può preparare il nuovo anno'; end if;
    if p_from is null or p_to is null or p_to <= p_from or p_to > p_from + 400 then
        raise exception 'Controlla le date: la fine deve essere dopo l''inizio e l''anno non può superare i 13 mesi';
    end if;
    if public.school_int_next(p_band_id) is not null then raise exception 'C''è già un anno in preparazione'; end if;
    select id into v_old from public.school_years where band_id = p_band_id and status = 'current';
    if v_old is null then raise exception 'Non c''è un anno in corso: imposta prima quello'; end if;
    insert into public.school_years (band_id, name, starts_on, ends_on, status) values (p_band_id, btrim(p_name), p_from, p_to, 'preparing') returning id into v_new;

    insert into public.school_next_drops
    select v_new, 'student', id from public.school_students where band_id = p_band_id and not p_students
    union all select v_new, 'teacher', id from public.school_teachers where band_id = p_band_id and not p_teachers
    union all select v_new, 'course', id from public.school_courses where band_id = p_band_id and not p_courses
    union all select v_new, 'book', id from public.school_books where band_id = p_band_id and not p_books;
    if p_students then
        insert into public.school_next_students select v_new, id, least(course_year + 1, 20) from public.school_students where band_id = p_band_id;
    end if;
    if v_classes then
        for v_c in select * from public.school_classes where year_id = v_old loop
            insert into public.school_classes (band_id, year_id, course_id, teacher_id, name)
            values (p_band_id, v_new, v_c.course_id, case when p_teachers then v_c.teacher_id end, v_c.name) returning id into v_class;
            if p_students then
                insert into public.school_enrollments (class_id, student_id, band_id, enrolled_on)
                select v_class, student_id, p_band_id, p_from from public.school_enrollments where class_id = v_c.id;
            end if;
            if v_schedule then
                insert into public.school_slots (band_id, class_id, student_id, weekday, start_time, end_time, valid_from)
                select p_band_id, v_class, student_id, weekday, start_time, end_time, p_from from public.school_slots
                where class_id = v_c.id and (student_id is null or p_students);
            end if;
            if p_books then
                insert into public.school_book_assignments (band_id, book_id, class_id) select p_band_id, book_id, v_class from public.school_book_assignments where class_id = v_c.id;
            end if;
        end loop;
    end if;
    return v_new;
end;
$$;

create or replace function public.school_update_next(p_band_id uuid, p_name text, p_from date, p_to date)
returns void language plpgsql security definer set search_path = public as $$
declare v_new uuid := public.school_int_next(p_band_id);
begin
    if not public.school_is_director(p_band_id) or v_new is null then raise exception 'Solo la direzione può preparare il nuovo anno'; end if;
    if p_from is null or p_to is null or p_to <= p_from or p_to > p_from + 400 then raise exception 'Controlla le date del nuovo anno'; end if;
    update public.school_years set name = btrim(p_name), starts_on = p_from, ends_on = p_to where id = v_new;
    update public.school_slots s set valid_from = p_from from public.school_classes c where c.id = s.class_id and c.year_id = v_new;
end;
$$;

-- Allievo o insegnante: continua o no, e con quale anno di corso. Chi non continua esce dalle classi nuove.
create or replace function public.school_next_person(p_band_id uuid, p_kind text, p_id uuid, p_keep boolean, p_course_year int default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_new uuid := public.school_int_next(p_band_id);
begin
    if public.school_level(p_band_id) < 2 or v_new is null then raise exception 'Non c''è un anno in preparazione'; end if;
    if p_kind = 'student' and not exists (select 1 from public.school_students where id = p_id and band_id = p_band_id)
       or p_kind = 'teacher' and not exists (select 1 from public.school_teachers where id = p_id and band_id = p_band_id)
       or p_kind not in ('student', 'teacher') then raise exception 'Persona non trovata'; end if;
    if p_keep then
        delete from public.school_next_drops where year_id = v_new and kind = p_kind and item_id = p_id;
        if p_kind = 'student' then
            insert into public.school_next_students values (v_new, p_id, p_course_year)
            on conflict (year_id, student_id) do update set course_year = excluded.course_year;
        end if;
    else
        insert into public.school_next_drops values (v_new, p_kind, p_id) on conflict do nothing;
        if p_kind = 'student' then
            delete from public.school_enrollments e using public.school_classes c where c.id = e.class_id and c.year_id = v_new and e.student_id = p_id;
        else
            update public.school_classes set teacher_id = null where year_id = v_new and teacher_id = p_id;
        end if;
    end if;
end;
$$;

-- Nuova classe dell'anno in preparazione (le modifiche passano da school_save_class)
create or replace function public.school_add_next_class(p_band_id uuid, p_course_id uuid, p_teacher_id uuid, p_name text, p_student_ids uuid[])
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_new uuid := public.school_int_next(p_band_id);
begin
    if public.school_level(p_band_id) < 2 or v_new is null then raise exception 'Non c''è un anno in preparazione'; end if;
    begin
        insert into public.school_classes (band_id, year_id, course_id, name) values (p_band_id, v_new, p_course_id, btrim(p_name)) returning id into v_id;
    exception when unique_violation then raise exception 'In questo corso c''è già una classe con questo nome';
    end;
    return public.school_save_class(v_id, p_band_id, p_course_id, p_teacher_id, p_name, coalesce(p_student_ids, '{}'));
end;
$$;

create or replace function public.school_discard_next(p_band_id uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
    if not public.school_is_director(p_band_id) then raise exception 'Solo la direzione può annullare la preparazione'; end if;
    delete from public.school_years where id = public.school_int_next(p_band_id);
end;
$$;

-- Apre il nuovo anno. CANCELLA PER SEMPRE voti, note, presenze, lezioni e registro del vecchio, e le schede di chi non continua.
create or replace function public.school_open_year(p_band_id uuid, p_confirm boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v_new uuid; v_slot uuid; v_y public.school_years;
begin
    if not public.school_is_director(p_band_id) then raise exception 'Solo la direzione può aprire il nuovo anno'; end if;
    if p_confirm is not true then raise exception 'Per aprire il nuovo anno serve la conferma'; end if;
    select * into v_y from public.school_years where band_id = p_band_id and status = 'preparing' for update;
    if v_y.id is null then raise exception 'Non c''è un anno in preparazione'; end if;
    v_new := v_y.id;
    delete from public.notifications where band_id = p_band_id and is_school;
    delete from public.school_years where band_id = p_band_id and status = 'current';   -- a cascata: classi, orario, lezioni, presenze, voti, note
    delete from public.school_students s using public.school_next_drops d where d.year_id = v_new and d.kind = 'student' and d.item_id = s.id and s.band_id = p_band_id;
    delete from public.school_teachers t using public.school_next_drops d where d.year_id = v_new and d.kind = 'teacher' and d.item_id = t.id and t.band_id = p_band_id;
    delete from public.school_books b using public.school_next_drops d where d.year_id = v_new and d.kind = 'book' and d.item_id = b.id and b.band_id = p_band_id;
    delete from public.school_courses c using public.school_next_drops d where d.year_id = v_new and d.kind = 'course' and d.item_id = c.id and c.band_id = p_band_id;
    delete from public.school_closures where band_id = p_band_id and ends_on < v_y.starts_on;
    update public.school_students s set course_year = n.course_year from public.school_next_students n where n.year_id = v_new and n.student_id = s.id;
    delete from public.school_next_students where year_id = v_new;
    delete from public.school_next_drops where year_id = v_new;
    update public.school_years set status = 'current' where id = v_new;
    for v_slot in select s.id from public.school_slots s join public.school_classes c on c.id = s.class_id where c.year_id = v_new loop
        perform public.school_generate(v_slot);
    end loop;
    perform public.school_notify(p_band_id, (select coalesce(array_agg(distinct e.student_id), '{}') from public.school_enrollments e where e.band_id = p_band_id),
        'Nuovo anno scolastico ' || v_y.name, 'Il tuo orario è in «Scuola».');
end;
$$;

-- ---------------------------------------------------------------------
-- Chi puo' chiamare le funzioni di questo script (quelle di 01 sostituite qui conservano i loro permessi)
-- ---------------------------------------------------------------------
do $$
declare f record;
begin
    for f in select p.oid::regprocedure as sig, p.proname from pg_proc p
             where p.pronamespace = 'public'::regnamespace
               and (p.proname like 'school\_int\_%' or p.proname in ('school_reads_grades', 'school_writes_grades', 'school_get_settings', 'school_save_grade', 'school_save_note',
                    'school_trend', 'school_my_grades', 'school_save_settings', 'school_save_closure', 'school_delete_closure', 'school_next_data', 'school_prepare_year',
                    'school_update_next', 'school_next_person', 'school_add_next_class', 'school_discard_next', 'school_open_year')) loop
        execute format('revoke all on function %s from public, anon, authenticated', f.sig);
        if f.proname not like 'school\_int\_%' then execute format('grant execute on function %s to authenticated', f.sig); end if;
    end loop;
end;
$$;

commit;

notify pgrst, 'reload schema';
