# Scuola di musica: esito (versione 1.1.0, 26/12/2026)

Pubblicata su https://giosud.github.io con la versione 1.1.0. Per tornare indietro: tag `prima-della-scuola` per l'app, `supabase/migrations/scuola/99_annulla_scuola.sql` per il database.

## Cosa fa

- **Organizzazione**: anno scolastico, corsi (uno per strumento, più teoria e solfeggio), classi con insegnante e allievi, testi, orario settimanale individuale o di classe, lezioni singole, spostamenti e annullamenti, avviso se insegnante o allievo sono già occupati.
- **Lezione**: appello allievo per allievo (presente, ritardo, assente), giustificazione, argomento e compiti.
- **Voti e andamento**: voti interi da 1 a 10 con giudizio automatico, prova, commento e visibilità; note private; grafico, media aggiornata e situazioni critiche.
- **Chiusure**: periodi dal-al (al massimo 121 giorni) che annullano le lezioni senza appello né registro; tolta la chiusura, le lezioni tornano in programma.
- **Nuovo anno**: si prepara mentre quello in corso continua, importando ciò che si sceglie. All'apertura i dati del vecchio anno si cancellano per sempre.
- **Agenda e Home** (dalla 1.1.1): le proprie lezioni, da allievo o da insegnante, compaiono nell'agenda con gli eventi; nella Home c'è la prossima. Nessuno script: si usa `school_lesson_list`. Ritorno: tag `prima-dell-agenda-lezioni`.
- **Report Excel**: presenze (tutte le classi, una classe, un allievo) e andamento (tutte le classi o una).
- **Avvisi**: promemoria la sera prima, compiti, lezioni spostate o annullate, chiusure, nuovo voto (senza il voto scritto dentro), nuovo anno.

## Chi vede cosa

| Chi | Come si riconosce | Cosa può fare |
|---|---|---|
| Direzione | amministratore, oppure Scuola e Valutazioni in Gestione | tutto; solo lei apre l'anno e cambia le soglie |
| Segreteria | Scuola in Gestione | organizzazione, giustificazioni, chiusure, report presenze; niente appello, niente voti |
| Consultazione | Scuola in Lettura | vede la scuola; i voti solo con Valutazioni almeno in Lettura |
| Insegnante | scheda insegnante collegata all'account | le sue classi e i suoi allievi, voti compresi |
| Allievo | scheda allievo collegata all'account | le sue lezioni, compiti, testi, presenze e i voti resi visibili |

- Un solo account per persona. Chi è già nella banda si sceglie dall'elenco; gli altri entrano con un invito personale, che non li iscrive alla banda.
- Chi è solo nella scuola vede solo la scuola. Chi è solo nella banda non vede la voce «Scuola».
- Nessuna distinzione tra allievo e genitore. Non si registrano data di nascita, codice fiscale, indirizzo o quote.
- Nessun profilo parte con i permessi nuovi: all'inizio la scuola la vede solo l'amministratore.

## Situazioni critiche

Soglie iniziali, modificabili dalla direzione: media sotto 6 (almeno 2 voti); ultimi 3 voti più bassi di almeno 1 punto rispetto ai precedenti (almeno 4 voti); assenze oltre il 25% (almeno 4 lezioni). Si calcolano nell'app e non si salvano. L'allievo non le vede.

## Database

Script in `supabase/migrations/scuola` (istruzioni in `LEGGIMI.md`): `01_scuola.sql`, `02_scuola_completa.sql`, `99_annulla_scuola.sql`. Il 26/12 le tabelle di 01 e 02 risultano presenti sul database di produzione.

| Tabelle | Contenuto |
|---|---|
| `school_years`, `school_settings`, `school_closures` | anno (in corso o in preparazione), soglie, chiusure |
| `school_courses`, `school_classes`, `school_enrollments` | corsi, classi, iscrizioni |
| `school_students`, `school_teachers` | schede, codice d'invito, account collegato |
| `school_books`, `school_book_assignments` | testi e a chi sono assegnati |
| `school_slots`, `school_lessons`, `school_attendance` | orario fisso, lezioni con registro, appello |
| `school_grades`, `school_private_notes` | voti e note private, separati |
| `school_next_drops`, `school_next_students` | anno in preparazione: chi e cosa non continua, nuovo anno di corso |
| `notifications` (`is_school`, `school_lesson_id`) | avvisi della scuola nella campanella comune |

- Le scritture passano quasi tutte da funzioni `security definer` che controllano i permessi; le letture sono filtrate dalle regole RLS.
- pg_cron: `bandapp-scuola-promemoria`, al minuto 5 di ogni ora; invia dalle 18 (ora italiana) i promemoria delle lezioni del giorno dopo.
- Edge Function `send-push`: la nuova versione apre la lezione toccando la notifica. Va ripubblicata a mano su Supabase.
- Prima di eseguire gli script l'app funziona lo stesso, senza la voce «Scuola».

## File principali

- `BandApp/Pages/School/`: Oggi, Orario, Lezione, Allievi e insegnanti, Corsi e classi, Testi, Presenze, Andamento, Chiusure, Nuovo anno
- `BandApp/Shared/School*.razor`, `SchoolPageBase.cs`: menu, vista dell'allievo, invito, grafico
- `BandApp/Services/SchoolService.cs`, `SchoolExcel.cs`; `BandApp/Models/School.cs`

## Prove fatte

- Script su un database PostgreSQL locale in memoria: 144 controlli su regole e permessi superati; annullamento con struttura identica a prima, dopo il solo 01 e dopo 01 e 02.
- Schermate in Edge con un finto Supabase e dati inventati: direzione, segreteria, insegnante, allievo. Andamento anche con tema scuro.
- Build e publish in Release; 71 test su 71.

**Non provato**: notifiche push reali, telefoni reali, uso su Supabase vero.

## Resta da fare

- Far verificare l'informativa privacy (minori, base giuridica) a chi se ne occupa nell'associazione.
- Non realizzati: assenze comunicate dall'allievo, recuperi collegati all'assenza, avvisi per classe, saggi ed esami, strumenti in comodato agli allievi esterni.
