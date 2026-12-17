-- =====================================================================
-- BandApp - Catalogo completo degli strumenti (fiati, orchestra, banda, percussioni,
-- archi, tastiere), nuove famiglie e ordinamento alfabetico per famiglia.
-- Da eseguire nell'editor SQL di Supabase dopo i cinque script precedenti.
-- =====================================================================

-- Famiglie: legni, ottoni, percussioni, archi (e corde), tastiere, altro
alter table public.instrument_catalog drop constraint if exists instrument_catalog_family_check;
alter table public.instrument_catalog add constraint instrument_catalog_family_check
    check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'tastiere', 'altro'));
alter table public.instruments drop constraint if exists instruments_family_check;
alter table public.instruments add constraint instruments_family_check
    check (family in ('legni', 'ottoni', 'percussioni', 'archi', 'tastiere', 'altro'));

-- Catalogo (aggiunge i nuovi strumenti e aggiorna famiglia, icona e nomi alternativi di quelli esistenti)
insert into public.instrument_catalog (name, family, aliases, icon, parts, sort_order, is_default) values
    ('Ottavino', 'legni', array['Picc.', 'Piccolo', 'Ott.'], 'ottavino', 1, 10, true),
    ('Flauto', 'legni', array['Fl.', 'Flute', 'Flûte', 'Flauto traverso', 'Flauti'], 'flauto', 2, 20, true),
    ('Flauto contralto', 'legni', array['Fl. c.', 'Alto Flute'], 'flauto', 1, 30, false),
    ('Flauto basso', 'legni', array['Fl. b.', 'Bass Flute'], 'flauto', 1, 40, false),
    ('Flauto dolce', 'legni', array['Recorder', 'Flauto diritto'], 'flauto-dolce', 1, 50, false),
    ('Oboe', 'legni', array['Ob.', 'Oboi'], 'oboe', 2, 60, true),
    ('Oboe d''amore', 'legni', array['Ob. d''am.', 'Oboe d''amour'], 'oboe', 1, 70, false),
    ('Corno inglese', 'legni', array['C. ingl.', 'English Horn', 'Cor anglais'], 'oboe', 1, 80, false),
    ('Fagotto', 'legni', array['Fg.', 'Fag.', 'Bassoon', 'Fagotti'], 'fagotto', 2, 90, true),
    ('Controfagotto', 'legni', array['Cfg.', 'Contrabassoon'], 'fagotto', 1, 100, false),
    ('Clarinetto piccolo', 'legni', array['Cl. Mib', 'Clarinetto in Mib', 'Eb Clarinet', 'Quartino'], 'clarinetto', 1, 110, true),
    ('Clarinetto', 'legni', array['Cl.', 'Clar.', 'Clarinetto Sib', 'Bb Clarinet', 'Clarinetti'], 'clarinetto', 3, 120, true),
    ('Clarinetto in La', 'legni', array['Cl. La', 'A Clarinet'], 'clarinetto', 1, 130, false),
    ('Clarinetto contralto', 'legni', array['Cl. c.', 'Alto Clarinet', 'Clarinetto alto'], 'clarinetto-basso', 1, 140, false),
    ('Clarinetto basso', 'legni', array['Cl. b.', 'Bass Clarinet', 'Cl. basso'], 'clarinetto-basso', 1, 150, true),
    ('Clarinetto contrabbasso', 'legni', array['Cl. cb.', 'Contrabass Clarinet'], 'clarinetto-basso', 1, 160, false),
    ('Corno di bassetto', 'legni', array['Basset Horn', 'Cor. bass.'], 'clarinetto-basso', 1, 170, false),
    ('Sax sopranino', 'legni', array['Sopranino Sax', 'Sax sopr.no'], 'sax-soprano', 1, 180, false),
    ('Sax soprano', 'legni', array['Sax S.', 'Soprano Sax', 'Sax sop.'], 'sax-soprano', 1, 190, true),
    ('Sax contralto', 'legni', array['Sax A.', 'Alto Sax', 'Sax alto', 'Sax c.', 'Sassofono', 'Sassofono contralto'], 'sax', 2, 200, true),
    ('Sax tenore', 'legni', array['Sax T.', 'Tenor Sax', 'Sax ten.', 'Sassofono tenore'], 'sax', 2, 210, true),
    ('Sax baritono', 'legni', array['Sax B.', 'Baritone Sax', 'Sax bar.', 'Sassofono baritono'], 'sax', 1, 220, true),
    ('Sax basso', 'legni', array['Bass Sax', 'Sassofono basso'], 'sax', 1, 230, false),
    ('Cornamusa', 'legni', array['Bagpipe', 'Zampogna', 'Piva'], 'cornamusa', 1, 240, false),
    ('Corno', 'ottoni', array['Cor.', 'Horn', 'Corni', 'Horn in F', 'Corno francese'], 'corno', 4, 250, true),
    ('Mellophone', 'ottoni', array['Mellofono', 'Mello.'], 'corno', 1, 260, false),
    ('Tuba wagneriana', 'ottoni', array['Wagner Tuba', 'Tuba Wagner'], 'corno', 1, 270, false),
    ('Cornetta', 'ottoni', array['Cnt.', 'Cornet', 'Cornette'], 'tromba', 2, 280, false),
    ('Tromba', 'ottoni', array['Tr.', 'Trp.', 'Trumpet', 'Trombe'], 'tromba', 3, 290, true),
    ('Tromba piccola', 'ottoni', array['Piccolo Trumpet', 'Tr. picc.'], 'tromba', 1, 300, false),
    ('Tromba bassa', 'ottoni', array['Bass Trumpet', 'Tr. b.'], 'tromba', 1, 310, false),
    ('Flicorno sopranino', 'ottoni', array['Flic. sopranino'], 'flicorno', 1, 320, false),
    ('Flicorno soprano', 'ottoni', array['Flic. sop.', 'Flugelhorn', 'Flicorno sop.'], 'flicorno', 2, 330, true),
    ('Flicorno contralto', 'ottoni', array['Flic. c.', 'Genis', 'Alto Horn', 'Tenor Horn'], 'euphonium', 2, 340, false),
    ('Flicorno tenore', 'ottoni', array['Flic. ten.', 'Flicorno ten.'], 'euphonium', 2, 350, true),
    ('Flicorno baritono', 'ottoni', array['Flic. bar.', 'Baritone', 'Flicorno bar.', 'Baritono'], 'euphonium', 1, 360, true),
    ('Flicorno basso', 'ottoni', array['Flic. basso', 'Flicorno basso Sib'], 'tuba', 1, 370, false),
    ('Flicorno basso grave', 'ottoni', array['Bombardone', 'Basso grave', 'Flic. basso grave'], 'tuba', 1, 380, false),
    ('Euphonium', 'ottoni', array['Euph.', 'Eufonio', 'Bombardino'], 'euphonium', 1, 390, true),
    ('Trombone', 'ottoni', array['Trb.', 'Tbn.', 'Tromboni'], 'trombone', 3, 400, true),
    ('Trombone basso', 'ottoni', array['Trb. b.', 'Bass Trombone'], 'trombone', 1, 410, false),
    ('Basso tuba', 'ottoni', array['Tuba', 'Bassi', 'Basso', 'Tb.', 'Flicorno basso grave'], 'tuba', 1, 420, true),
    ('Cimbasso', 'ottoni', array['Cimb.'], 'tuba', 1, 430, false),
    ('Sousaphone', 'ottoni', array['Sousafono', 'Souza'], 'tuba', 1, 440, false),
    ('Timpani', 'percussioni', array['Timp.', 'Timpano'], 'timpani', 1, 450, true),
    ('Rullante', 'percussioni', array['Tamburo', 'Snare Drum', 'Tamb.', 'S.D.'], 'tamburo', 1, 460, true),
    ('Tamburo imperiale', 'percussioni', array['Tenor Drum', 'Tamb. imp.'], 'tamburo', 1, 470, false),
    ('Grancassa', 'percussioni', array['G.C.', 'Gran cassa', 'Bass Drum', 'B.D.'], 'grancassa', 1, 480, true),
    ('Piatti', 'percussioni', array['Ptti.', 'Cymbals', 'Piatti a due'], 'piatti', 1, 490, true),
    ('Piatto sospeso', 'percussioni', array['Suspended Cymbal', 'Piatto'], 'piatti', 1, 500, false),
    ('Gong', 'percussioni', array['Tam-tam', 'Tamtam'], 'gong', 1, 510, false),
    ('Triangolo', 'percussioni', array['Trgl.', 'Triangle'], 'triangolo', 1, 520, false),
    ('Tamburello', 'percussioni', array['Tamb.o', 'Tambourine'], 'tamburello', 1, 530, false),
    ('Castagnette', 'percussioni', array['Cast.', 'Castanets'], 'castagnette', 1, 540, false),
    ('Maracas', 'percussioni', array['Maracas'], 'maracas', 1, 550, false),
    ('Claves', 'percussioni', array['Clav.'], 'claves', 1, 560, false),
    ('Woodblock', 'percussioni', array['Wood Block', 'Blocchetto di legno'], 'claves', 1, 570, false),
    ('Güiro', 'percussioni', array['Guiro'], 'claves', 1, 580, false),
    ('Campanaccio', 'percussioni', array['Campanacci', 'Cowbell'], 'campanaccio', 1, 590, false),
    ('Sonagli', 'percussioni', array['Sleigh Bells', 'Sleighbells'], 'campanaccio', 1, 600, false),
    ('Agogô', 'percussioni', array['Agogo'], 'campanaccio', 1, 610, false),
    ('Shaker', 'percussioni', array['Cabasa', 'Sonaglio'], 'maracas', 1, 620, false),
    ('Bongo', 'percussioni', array['Bongos'], 'bongo', 1, 630, false),
    ('Conga', 'percussioni', array['Congas'], 'bongo', 1, 640, false),
    ('Batteria', 'percussioni', array['Drum Set', 'Drums', 'Batt.'], 'batteria', 1, 650, false),
    ('Percussioni', 'percussioni', array['Perc.', 'Percussion'], 'tamburo', 3, 660, true),
    ('Glockenspiel', 'percussioni', array['Glock.', 'Campanelli', 'Bells'], 'glockenspiel', 1, 670, true),
    ('Xilofono', 'percussioni', array['Xil.', 'Xylophone'], 'xilofono', 1, 680, false),
    ('Vibrafono', 'percussioni', array['Vib.', 'Vibraphone'], 'vibrafono', 1, 690, false),
    ('Marimba', 'percussioni', array['Mar.'], 'xilofono', 1, 700, false),
    ('Campane tubolari', 'percussioni', array['Camp.', 'Chimes', 'Tubular Bells'], 'campane', 1, 710, false),
    ('Violino', 'archi', array['Vl.', 'Vln.', 'Violin', 'Violini'], 'violino', 2, 720, false),
    ('Viola', 'archi', array['Vla.', 'Viole'], 'viola', 1, 730, false),
    ('Violoncello', 'archi', array['Vc.', 'Cello', 'Vlc.', 'Violoncelli'], 'violoncello', 1, 740, false),
    ('Contrabbasso', 'archi', array['Cb.', 'Double Bass', 'String Bass'], 'contrabbasso', 1, 750, true),
    ('Arpa', 'archi', array['Hp.', 'Harp'], 'arpa', 1, 760, false),
    ('Chitarra', 'archi', array['Chit.', 'Guitar', 'Gtr.', 'Chitarra classica', 'Chitarra acustica'], 'chitarra', 1, 770, false),
    ('Chitarra elettrica', 'archi', array['El. Guitar', 'Gtr. el.'], 'chitarra-elettrica', 1, 780, false),
    ('Basso elettrico', 'archi', array['Bass', 'El. Bass', 'B. el.'], 'basso-elettrico', 1, 790, false),
    ('Mandolino', 'archi', array['Mand.', 'Mandolin'], 'mandolino', 1, 800, false),
    ('Bandurria', 'archi', array['Bandurria'], 'mandolino', 1, 810, false),
    ('Banjo', 'archi', array['Banjo'], 'banjo', 1, 820, false),
    ('Ukulele', 'archi', array['Uke'], 'mandolino', 1, 830, false),
    ('Liuto', 'archi', array['Lute'], 'mandolino', 1, 840, false),
    ('Pianoforte', 'tastiere', array['Pf.', 'Piano'], 'pianoforte', 1, 850, false),
    ('Tastiera', 'tastiere', array['Keyboard', 'Synth', 'Tast.', 'Sintetizzatore'], 'pianoforte', 1, 860, false),
    ('Organo', 'tastiere', array['Org.', 'Organ'], 'organo', 1, 870, false),
    ('Clavicembalo', 'tastiere', array['Cembalo', 'Harpsichord'], 'pianoforte', 1, 880, false),
    ('Celesta', 'tastiere', array['Cel.'], 'pianoforte', 1, 890, false),
    ('Fisarmonica', 'tastiere', array['Accordion', 'Fisa'], 'fisarmonica', 1, 900, false),
    ('Direttore', 'altro', array['Dir.', 'Direttore musicale', 'Maestro', 'Conductor'], 'bacchetta', 1, 910, true),
    ('Armonica a bocca', 'altro', array['Harmonica', 'Armonica'], 'armonica', 1, 920, false),
    ('Voce', 'altro', array['Voice', 'Canto', 'Vocals'], 'voce', 1, 930, false)
on conflict (name) do update
   set family = excluded.family,
       aliases = excluded.aliases,
       icon = excluded.icon,
       parts = excluded.parts,
       sort_order = excluded.sort_order,
       is_default = excluded.is_default;

-- Strumenti gia' presenti nelle bande: famiglia e icona dal catalogo
-- (solo se la famiglia era "altro" e l'icona generica, per non toccare le scelte fatte a mano)
update public.instruments i
   set family = c.family
  from public.instrument_catalog c
 where i.family = 'altro'
   and c.family <> 'altro'
   and (lower(i.name) = lower(c.name) or lower(regexp_replace(i.name, '\s+\d+$', '')) = lower(c.name));

update public.instruments i
   set icon = c.icon
  from public.instrument_catalog c
 where (i.icon is null or i.icon = 'generico')
   and (lower(i.name) = lower(c.name) or lower(regexp_replace(i.name, '\s+\d+$', '')) = lower(c.name));

-- Icone piu' precise per gli strumenti che prima usavano quella di un altro
update public.instruments set icon = 'violoncello' where lower(regexp_replace(name, '\s+\d+$', '')) = 'violoncello' and icon = 'contrabbasso';
update public.instruments set icon = 'xilofono' where lower(regexp_replace(name, '\s+\d+$', '')) in ('xilofono', 'marimba') and icon = 'glockenspiel';
update public.instruments set icon = 'vibrafono' where lower(regexp_replace(name, '\s+\d+$', '')) = 'vibrafono' and icon = 'glockenspiel';
update public.instruments set icon = 'campane' where lower(regexp_replace(name, '\s+\d+$', '')) = 'campane tubolari' and icon = 'glockenspiel';
update public.instruments set icon = 'batteria' where lower(regexp_replace(name, '\s+\d+$', '')) = 'batteria' and icon = 'tamburo';
update public.instruments set icon = 'basso-elettrico' where lower(regexp_replace(name, '\s+\d+$', '')) = 'basso elettrico' and icon = 'chitarra';

-- ---------------------------------------------------------------------
-- Ordine di visualizzazione: famiglia, poi nome in ordine alfabetico
-- ("Clarinetto 2" prima di "Clarinetto 10").
-- ---------------------------------------------------------------------
create or replace function public.instrument_family_rank(p_family text)
returns int
language sql immutable
as $$
    select case p_family when 'legni' then 1 when 'ottoni' then 2 when 'percussioni' then 3
                         when 'archi' then 4 when 'tastiere' then 5 else 6 end;
$$;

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
         where mi.member_id = m.id and mi.is_primary) as primary_icon
from public.band_members m
join public.profiles p on p.id = m.user_id;

grant select on public.band_member_details to authenticated;
