-- =====================================================================
-- BandApp - Catalogo degli strumenti per banda, diviso per famiglia
-- Da eseguire nell'editor SQL di Supabase dopo i tre script precedenti.
-- =====================================================================

-- Famiglie: legni, ottoni, percussioni, archi, altro (tastiere, chitarre, voce...)
create table public.instrument_catalog (
    name        text primary key,
    family      text not null check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'altro')),
    aliases     text[] not null default '{}',
    icon        text not null default 'generico',
    parts       smallint not null default 1 check (parts between 1 and 9),
    sort_order  int not null,
    is_default  boolean not null default false   -- incluso automaticamente nelle nuove bande
);

alter table public.instrument_catalog enable row level security;
create policy instrument_catalog_select on public.instrument_catalog for select to authenticated using (true);
grant select on public.instrument_catalog to authenticated;

insert into public.instrument_catalog (name, family, aliases, icon, parts, sort_order, is_default) values
    -- Legni
    ('Ottavino',               'legni', array['Picc.', 'Piccolo', 'Ott.'],                                      'ottavino',         1,  10, true),
    ('Flauto',                 'legni', array['Fl.', 'Flute', 'Flûte', 'Flauti'],                                'flauto',           2,  20, true),
    ('Flauto contralto',       'legni', array['Fl. c.', 'Alto Flute'],                                          'flauto',           1,  25, false),
    ('Oboe',                   'legni', array['Ob.', 'Oboi'],                                                    'oboe',             2,  30, true),
    ('Corno inglese',          'legni', array['C. ingl.', 'English Horn', 'Cor anglais'],                       'oboe',             1,  35, false),
    ('Fagotto',                'legni', array['Fg.', 'Fag.', 'Bassoon', 'Fagotti'],                              'fagotto',          2,  40, true),
    ('Controfagotto',          'legni', array['Cfg.', 'Contrabassoon'],                                          'fagotto',          1,  45, false),
    ('Clarinetto piccolo',     'legni', array['Cl. Mib', 'Clarinetto in Mib', 'Eb Clarinet', 'Quartino'],        'clarinetto',       1,  50, true),
    ('Clarinetto',             'legni', array['Cl.', 'Clar.', 'Clarinetto Sib', 'Bb Clarinet', 'Clarinetti'],    'clarinetto',       3,  60, true),
    ('Clarinetto contralto',   'legni', array['Cl. c.', 'Alto Clarinet', 'Clarinetto alto'],                    'clarinetto-basso', 1,  65, false),
    ('Clarinetto basso',       'legni', array['Cl. b.', 'Bass Clarinet', 'Cl. basso'],                           'clarinetto-basso', 1,  70, true),
    ('Clarinetto contrabbasso','legni', array['Cl. cb.', 'Contrabass Clarinet'],                                 'clarinetto-basso', 1,  75, false),
    ('Sax soprano',            'legni', array['Sax S.', 'Soprano Sax', 'Sax sop.'],                              'sax-soprano',      1,  80, true),
    ('Sax contralto',          'legni', array['Sax A.', 'Alto Sax', 'Sax alto', 'Sax c.'],                       'sax',              2,  90, true),
    ('Sax tenore',             'legni', array['Sax T.', 'Tenor Sax', 'Sax ten.'],                                'sax',              2, 100, true),
    ('Sax baritono',           'legni', array['Sax B.', 'Baritone Sax', 'Sax bar.'],                             'sax',              1, 110, true),
    ('Sax basso',              'legni', array['Bass Sax'],                                                       'sax',              1, 115, false),
    -- Ottoni
    ('Corno',                  'ottoni', array['Cor.', 'Horn', 'Corni', 'Horn in F'],                            'corno',            4, 120, true),
    ('Cornetta',               'ottoni', array['Cnt.', 'Cornet', 'Cornette'],                                    'tromba',           2, 125, false),
    ('Tromba',                 'ottoni', array['Tr.', 'Trp.', 'Trumpet', 'Trombe'],                              'tromba',           3, 130, true),
    ('Flicorno sopranino',     'ottoni', array['Flic. sopranino'],                                               'flicorno',         1, 135, false),
    ('Flicorno soprano',       'ottoni', array['Flic. sop.', 'Flugelhorn', 'Flicorno sop.'],                     'flicorno',         2, 140, true),
    ('Flicorno contralto',     'ottoni', array['Flic. c.', 'Genis', 'Alto Horn', 'Tenor Horn'],                  'euphonium',        2, 145, false),
    ('Flicorno tenore',        'ottoni', array['Flic. ten.', 'Flicorno ten.'],                                   'euphonium',        2, 150, true),
    ('Flicorno baritono',      'ottoni', array['Flic. bar.', 'Baritone', 'Flicorno bar.', 'Bombardino'],         'euphonium',        1, 160, true),
    ('Trombone',               'ottoni', array['Trb.', 'Tbn.', 'Tromboni'],                                      'trombone',         3, 170, true),
    ('Trombone basso',         'ottoni', array['Trb. b.', 'Bass Trombone'],                                      'trombone',         1, 175, false),
    ('Euphonium',              'ottoni', array['Euph.', 'Eufonio', 'Flicorno basso'],                            'euphonium',        1, 180, true),
    ('Basso tuba',             'ottoni', array['Tuba', 'Bassi', 'Basso', 'Tb.', 'Flicorno basso grave'],         'tuba',             1, 190, true),
    ('Sousaphone',             'ottoni', array['Sousafono', 'Souza'],                                            'tuba',             1, 195, false),
    -- Percussioni
    ('Timpani',                'percussioni', array['Timp.', 'Timpano'],                                         'timpani',          1, 300, true),
    ('Rullante',               'percussioni', array['Tamburo', 'Snare Drum', 'Tamb.', 'S.D.'],                   'tamburo',          1, 310, true),
    ('Tamburo imperiale',      'percussioni', array['Tenor Drum', 'Tamb. imp.'],                                 'tamburo',          1, 315, false),
    ('Grancassa',              'percussioni', array['G.C.', 'Gran cassa', 'Bass Drum', 'B.D.'],                  'grancassa',        1, 320, true),
    ('Piatti',                 'percussioni', array['Ptti.', 'Cymbals', 'Piatti a due'],                         'piatti',           1, 330, true),
    ('Batteria',               'percussioni', array['Drum Set', 'Drums', 'Batt.'],                               'tamburo',          1, 340, false),
    ('Percussioni',            'percussioni', array['Perc.', 'Percussion'],                                      'tamburo',          3, 350, true),
    ('Glockenspiel',           'percussioni', array['Glock.', 'Campanelli', 'Bells'],                            'glockenspiel',     1, 360, true),
    ('Xilofono',               'percussioni', array['Xil.', 'Xylophone'],                                        'glockenspiel',     1, 370, false),
    ('Vibrafono',              'percussioni', array['Vib.', 'Vibraphone'],                                       'glockenspiel',     1, 375, false),
    ('Marimba',                'percussioni', array['Mar.', 'Marimba'],                                          'glockenspiel',     1, 380, false),
    ('Campane tubolari',       'percussioni', array['Camp.', 'Chimes', 'Tubular Bells'],                         'glockenspiel',     1, 385, false),
    -- Archi
    ('Contrabbasso',           'archi', array['Cb.', 'Double Bass', 'String Bass'],                              'contrabbasso',     1, 400, true),
    ('Violoncello',            'archi', array['Vc.', 'Cello', 'Vlc.'],                                           'contrabbasso',     1, 405, false),
    ('Arpa',                   'archi', array['Hp.', 'Harp'],                                                    'arpa',             1, 410, false),
    -- Altro
    ('Pianoforte',             'altro', array['Pf.', 'Piano'],                                                   'pianoforte',       1, 500, false),
    ('Tastiera',               'altro', array['Keyboard', 'Synth', 'Tast.'],                                     'pianoforte',       1, 505, false),
    ('Chitarra',               'altro', array['Chit.', 'Guitar', 'Gtr.'],                                        'chitarra',         1, 510, false),
    ('Basso elettrico',        'altro', array['Bass', 'El. Bass', 'B. el.'],                                     'chitarra',         1, 515, false),
    ('Voce',                   'altro', array['Voice', 'Canto', 'Vocals'],                                       'voce',             1, 520, false);

-- Famiglia sugli strumenti delle bande
alter table public.instruments
    add column family text not null default 'altro'
        check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'altro'));

update public.instruments i
   set family = c.family,
       icon = case when i.icon is null or i.icon = 'generico' or (i.name = 'Percussioni') then c.icon else i.icon end,
       sort_order = c.sort_order
  from public.instrument_catalog c
 where c.name = i.name;

-- Gli strumenti nuovi prendono dal catalogo famiglia, icona, parti, nomi alternativi e posizione
create or replace function public.set_instrument_defaults()
returns trigger
language plpgsql
set search_path = public
as $$
declare
    c public.instrument_catalog%rowtype;
begin
    select * into c from public.instrument_catalog where name = new.name;
    if found then
        if tg_op = 'INSERT' then
            if new.family = 'altro' then new.family := c.family; end if;
            if new.parts = 1 then new.parts := c.parts; end if;
            if coalesce(array_length(new.aliases, 1), 0) = 0 then new.aliases := c.aliases; end if;
            if new.sort_order = 0 then new.sort_order := c.sort_order; end if;
        end if;
        if new.icon is null then new.icon := c.icon; end if;
    else
        if new.icon is null then new.icon := 'generico'; end if;
        if tg_op = 'INSERT' and new.sort_order = 0 then
            new.sort_order := 900;
        end if;
    end if;
    return new;
end;
$$;

-- Le nuove bande partono dagli strumenti "predefiniti" del catalogo
create or replace function public.handle_new_band()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
    v_member  uuid;
    v_rinf    uuid;
begin
    insert into public.band_members (band_id, user_id, role)
    values (new.id, new.created_by, 'admin');

    insert into public.band_codes (band_id) values (new.id);

    insert into public.instruments (band_id, name, family, aliases, icon, parts, sort_order)
    select new.id, c.name, c.family, c.aliases, c.icon, c.parts, c.sort_order
    from public.instrument_catalog c
    where c.is_default;

    insert into public.permission_profiles (band_id, name, description, default_for_role)
    values (new.id, 'Membro', 'Profilo predefinito dei membri', 'member')
    returning id into v_member;

    insert into public.permission_profiles (band_id, name, description, default_for_role)
    values (new.id, 'Rinforzo', 'Profilo predefinito dei rinforzi', 'reinforcement')
    returning id into v_rinf;

    insert into public.profile_permissions (profile_id, feature, level)
    select v_member, f, 1
    from unnest(array['band', 'members', 'events', 'attendance', 'board', 'repertoire']) as f;

    insert into public.profile_permissions (profile_id, feature, level)
    values (v_rinf, 'band', 1), (v_rinf, 'events', 1), (v_rinf, 'repertoire', 1);

    return new;
end;
$$;
