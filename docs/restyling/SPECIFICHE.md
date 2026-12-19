# BandApp – Restyling "Sfilata" (chiaro + scuro) con Bacheca

Riferimento visivo: `BandApp-Sfilata-con-Bacheca.pdf` e `pagina-XX.png` in questa cartella (20 pagine).
Il PDF è la fonte di verità per l'aspetto. Le funzioni sono quelle che l'app ha già: **non toglierne nessuna**.

## Regole
- Lavora sul branch `restyling-sfilata`, creato da `master`. **Non fare commit e non fare push.**
- Non eseguire niente su Supabase. Prepara lo script `supabase/migrations/04_bacheca.sql`, che l'utente esegue da solo.
- Testi in italiano. Tieni lo stesso layout in tutte le pagine: barra superiore, poi contenuto, poi barra azioni o tab bar in basso.
- Prima l'uso da smartphone (larghezza 360–430 px). Su desktop il contenuto sta in una colonna centrale di 480–560 px e la tab bar resta in basso.
- Dove ha senso, al posto del testo nei bottoni metti un'icona con un'etichetta breve (`aria-label`/`title` sempre presenti).
- Il riconoscimento OCR, le funzioni PDF, le push, i permessi e la visibilità non cambiano. Cambia solo l'interfaccia, più la nuova bacheca.

## Colori (variabili CSS su `:root` e `[data-theme="dark"]`)
| token | chiaro | scuro |
|---|---|---|
| --bg | #F4F1EA (crema) | #081028 |
| --surface | #FFFFFF | #13204A |
| --surface-2 | #F4F1EA | #081028 |
| --text | #03173d (blu notte) | #F4F1EA |
| --muted | #9a8f7a | #9aa3c3 |
| --line | #e6e0d4 | #1c2a58 |
| --primary (azione) | #C8372D | #EF5B4C |
| --accent (ottone) | #D9A441 | #E2B355 |
| --ok | #2e7d4f | #34a56a |
| --ticket-bg / --ticket-fg | #03173d / #F4F1EA | #F4F1EA / #03173d (si inverte) |
| --header-bg | #03173d | #13204A |

Tema: Chiaro / Scuro / Automatico (predefinito Automatico = `prefers-color-scheme`). La scelta sta nel Profilo e si salva in localStorage (`bandapp.theme`). Applicala con `data-theme` su `<html>` già in `index.html`, prima che Blazor parta, per evitare il lampo bianco. Aggiorna `theme-color` del manifest/meta.
In scuro i PDF e il QR restano su fondo bianco.

## Caratteri
- Titoli: **Caladea** (serif, licenza Apache 2.0), con fallback Georgia, serif. Inseriscila in `wwwroot/fonts`, senza CDN.
- Testo: **Inter** (OFL), in `wwwroot/fonts`. Corpo 13–15 px; opzione "Testo più grande" nel Profilo (classe `text-lg` su `<html>`, +12%).
- Etichette piccole: maiuscolo, interlinea 0.12em, colore accent.

## Componenti comuni (in `Shared/`, da usare in tutte le pagine)
1. **AppTopBar**: logo della banda (tocco: apre "Le mie bande") oppure freccia indietro, titolo serif, campanella con pallino per le non lette, avatar che porta al Profilo. Nelle pagine di dettaglio ha fondo `--header-bg` e chip informative sotto il titolo (vedi PDF).
2. **BottomTabBar**: 4 tab con icona ed etichetta: Home, Agenda, Brani, Banda. Rinforzi: solo Home, Agenda, Brani. Al centro c'è un **pulsante +** rosso, visibile solo se l'utente ha almeno un permesso di Gestione.
3. **ActionSheet** (pannello dal basso): per il + e per le scelte rapide. Voci del +, ciascuna solo con il permesso corrispondente: Avviso in bacheca (Bacheca), Nuovo evento (Eventi), Prove ricorrenti (Eventi), Fai l'appello (Presenze), Nuovo brano (Repertorio), Invita un membro (Membri). Ogni voce mostra l'etichetta del permesso.
4. **Ticket** (biglietto del prossimo evento): nella versione grande ha tipo, titolo serif, data, orario e luogo, più i due pulsanti Ci sono / Non vengo (salvataggio immediato come oggi). Nella versione ridotta è una sola riga e compare quando si scorre la Home. Chi gestisce gli eventi vede i conteggi (ci sono / no / senza risposta) al posto dei pulsanti. Per i rinforzi il biglietto è bordeaux (#7a1f19).
5. **ListRow**: riga con badge data (giorno in serif rosso, mese in maiuscolo), titolo, sottotitolo, stato e freccia.
6. **Card / Section / FieldBox** (etichetta piccola sopra il valore), **Chip** e **FilterChips**, **Segmented** (schede in alto, per esempio Informazioni / Repertorio / Membri), **Toggle**, **Check**, **PermBadge**.
7. **ActionBar** fissa in basso: Annulla / Salva, oppure un'azione principale.
8. **BoardPost** (messaggio della bacheca): avatar, autore, ruolo, tempo, etichetta (EVENTO, CAMBIATO, PARTE, AVVISO, BENVENUTO), contenuto ed eventuale blocco evento con Ci sono / Non vengo, oppure blocco file. Se l'avviso è in evidenza ha il bordo ottone. Chi gestisce vede "visto da N su M".
9. Icone: SVG a linea, stile lucide, con stroke 2 (vedi `pagina-19.png`), raccolte in un componente `Icon Name="..."`. Per gli strumenti restano le icone esistenti in `wwwroot/img/strumenti`.

Il menu laterale attuale (NavMenu) viene sostituito da tab bar e top bar. "Le mie bande", "Nuova banda" ed "Entra con un codice" si spostano nel pannello che si apre dal logo (pagina-17 del PDF). Le sotto-voci della banda (BandNav: Informazioni, Membri, Strumenti, Repertorio, Permessi) diventano chip orizzontali nella tab Banda.

## Mappa delle pagine (Razor esistenti → aspetto, vedi PNG)
- `Home.razor` → **Home**: Ticket + Bacheca (pag. 3–4). Chi gestisce vede in più il riquadro "Da gestire" (assenze nuove, richieste di parti, eventualmente inviti), il Ticket con i conteggi e il campo "Scrivi alla banda…" (solo con Bacheca in Gestione), come a pag. 6. Se l'utente non ha bande, resta la pagina di benvenuto con Crea una banda / Entra con un codice.
- `BandAgenda.razor` + `AgendaView.razor` → tab **Agenda** (pag. 16): Prossimi / Passati, scorciatoie Ricorrenti, Statistiche e QR (solo con permesso), righe ListRow con la mia risposta e i partecipanti.
- `EventDetail.razor` → pag. 3 e 7 e pag. 16 (seconda schermata): schede Informazioni / Repertorio / Membri, promemoria come chip, popup di conferma con le modifiche e "Avvisa i membri", ActionBar.
- `Recurrences.razor` → pag. 16 (terza). `AttendanceStats.razor` → pag. 16 (quarta). `Appello.razor` → pag. 7 (quarta). `CheckinQr.razor` → pag. 17 (prima). `CheckIn.razor` → pag. 17 (seconda).
- `Repertoire.razor` → tab **Brani** (pag. 10, prima schermata; per i membri pag. 3, quarta schermata). "Aggiungi brano" apre l'ActionSheet (pag. 10, seconda).
- `PieceDetail.razor` → schede Info / Parti / Eventi (pag. 10, terza e quarta; pag. 11, quarta). Vista del membro: pag. 12, prima e seconda.
- `PieceSections.razor` → editor delle pagine (pag. 11, prima, seconda e terza): anteprima grande, frecce, strumenti della pagina come chip, "Copia sulla successiva", striscia di miniature in basso, vista a griglia, zoom e rotazione, banner del riconoscimento.
- `Instruments.razor` → pag. 13 (prima e seconda). `PermissionProfiles.razor` → pag. 13 (terza), con la nuova voce **Bacheca**. `MemberEdit.razor` → pag. 13 (quarta).
- `Members.razor` → tab **Banda** (pag. 14, prima), invito nella seconda. `BandDetail.razor` → pag. 14 (terza). `NewBand.razor` → stile FieldBox con ActionBar.
- `Notifications.razor` → pag. 17 (terza). `MyProfile.razor` → pag. 17 (quarta), con Aspetto (Chiaro / Scuro / Automatico) e "Testo più grande".
- `Login.razor`, `ResetPassword.razor` → pag. 18 (prima). `Invite.razor` → pag. 18 (seconda). `Welcome.razor` → pag. 18 (terza).

## Bacheca (nuova funzione)
### Permesso
- In `Models.cs`, `Features.All`: aggiungi `(Board, "Bacheca")`. Livelli: Lettura = vede la bacheca; Gestione = scrive gli avvisi, vede chi li ha letti, li modifica o elimina. L'admin ha sempre tutto.
- Nello script: i profili predefiniti Membro e Rinforzo di tutte le bande ricevono `board = 1` (Lettura), se manca.

### Dati (`supabase/migrations/04_bacheca.sql`, rieseguibile, stile degli script esistenti)
- `board_posts`: id, band_id, kind (`notice` | `event_new` | `event_updated` | `part_added` | `part_request_done` | `welcome`), author_member_id (null per i messaggi automatici), title, body, event_id null, piece_id null, instrument_id null, audience (`all` | `event` | `section` | `members`), audience_section text null, target_members uuid[] null, pinned_until timestamptz null, push boolean, created_at.
- `board_post_reads`: post_id, member_id, read_at (pk post_id + member_id).
- RLS, con le stesse funzioni di permesso e visibilità già usate negli script 01–03:
  - in **lettura** servono la Bacheca ≥ Lettura, l'appartenenza alla banda e il pubblico giusto: `event` solo per i partecipanti dell'evento, `section` solo per quella sezione, `members` solo per i membri indicati. I messaggi su un brano o su una parte seguono le regole di visibilità del brano e mostrano solo gli strumenti del membro. I rinforzi vedono solo i messaggi dei propri eventi, quelli rivolti a loro e il benvenuto.
  - in **inserimento, modifica ed eliminazione** di `notice` serve la Bacheca in Gestione, oppure essere admin.
  - `board_post_reads`: ognuno inserisce soltanto le proprie letture; chi ha la Bacheca in Gestione può leggere tutte quelle della banda.
- Messaggi automatici, con trigger `security definer`, senza duplicare la logica delle notifiche già esistenti:
  - nuovo evento → `event_new` (audience `event`);
  - aggiornamento con avviso (la tabella `event_notices` esistente) → `event_updated` con le modifiche (stesso pubblico dell'avviso);
  - nuove pagine assegnate a uno strumento (`piece_parts`) → `part_added`, per chi suona quello strumento e solo se il brano gli è visibile. Raggruppa più inserimenti dello stesso brano e strumento fatti a breve distanza (per esempio negli ultimi 10 minuti) per non riempire la bacheca;
  - ingresso di un nuovo membro o rinforzo → `welcome` (audience `members`, solo per lui).
- Push degli avvisi: con `push = true`, l'avviso inserisce una riga in `notifications` per ogni destinatario. Il webhook e la funzione `send-push` esistenti mandano la push; non servono nuove funzioni.
- Indici su (band_id, created_at desc) e (event_id). Pulizia: nessuna per ora.

### UI della bacheca
- In Home, sotto il Ticket, mostra gli ultimi messaggi, con "tutte ›" che apre l'elenco completo (si può usare la pagina `bande/{id}/bacheca`). Prima gli avvisi in evidenza, poi i più recenti.
- Nei messaggi di evento c'è già la risposta Ci sono / Non vengo, che usa lo stesso servizio dell'evento.
- Composer "Nuovo avviso" (pag. 6, terza schermata): testo, destinatari (Tutti, Convocati di un evento, Sezione), evento collegato facoltativo, In evidenza (fino all'evento o 7 giorni), Notifica sul telefono, Pubblica.
- Dettaglio dell'avviso per chi gestisce (pag. 6, quarta): "visto da N su M", con l'elenco di chi l'ha visto e chi non ancora, più "Ricorda", che rimanda la push a chi non l'ha letto.
- Quando un messaggio arriva sullo schermo, si registra come letto.

## Verifica
- `dotnet build` senza errori né nuovi avvisi. Se c'è un progetto di test, esegui i test esistenti (`BandApp.PartDetection.Tests`).
- Prova in locale con `dotnet run`, in DevTools a 390×844, in chiaro e in scuro. Accedi con un admin, un membro senza permessi e un rinforzo, se ci sono account di test. Altrimenti non creare account: segnalalo.
- Alla fine scrivi in `docs/restyling/ESITO.md` i file cambiati, quello che manca e le cose da provare a mano.
