# Scuola di musica: script del database

Questi script stanno in una cartella a parte: gli script da 01 a 12 di `supabase/migrations` non sono stati toccati.

| Script | A cosa serve |
|---|---|
| `01_scuola.sql` | Aggiunge la scuola: tabelle, regole di accesso, funzioni, permessi «Scuola» e «Valutazioni», promemoria delle lezioni. |
| `02_scuola_completa.sql` | Aggiunge voti e andamento, note private, chiusure per le vacanze e nuovo anno scolastico. |
| `99_annulla_scuola.sql` | Toglie tutto quello che hanno aggiunto `01` e `02` e riporta il database alla versione attuale di master. |

## Attivare la scuola

1. Gli script da 01 a 12 devono essere già stati eseguiti.
2. Se puoi, fai prima una copia del database (Supabase, Database, Backups).
3. Apri l'editor SQL di Supabase, incolla **tutto** `01_scuola.sql` ed eseguilo. Si può rieseguire senza perdere dati.
4. Fai lo stesso con `02_scuola_completa.sql`. **Se in futuro riesegui `01`, riesegui subito dopo anche `02`.**
5. Se compare l'avviso «pg_cron non disponibile», funziona tutto tranne i promemoria della sera prima: attiva l'estensione pg_cron e riesegui lo script.
6. Facoltativo: pubblica di nuovo la Edge Function `send-push`, così toccando una notifica della scuola si apre la lezione. Senza questo passo la notifica arriva lo stesso, ma apre l'agenda. La nuova versione funziona anche senza la scuola.

L'app attuale di master continua a funzionare con lo script già eseguito, e la nuova app funziona anche prima di eseguirlo: la voce «Scuola» resta nascosta. Con il solo `01` la scuola funziona senza voti, chiusure e nuovo anno.

## Annullare

Esegui **tutto** `99_annulla_scuola.sql` nell'editor SQL. L'ultima riga di risultato deve dire 0 e 0.

> **Attenzione: l'annullamento cancella per sempre i dati della scuola** (anno, corsi, classi, allievi, insegnanti, testi, orario, lezioni, presenze, registro, voti, note, chiusure, anno in preparazione) e le notifiche della scuola. Se servono, scarica prima i report di presenze e andamento.

Non tocca account, membri, eventi, brani, bacheca, inventario e gli altri permessi. Chi era solo nella scuola resta registrato, ma senza nulla da vedere. Va bene sia dopo il solo `01` sia dopo `01` e `02`. Poi si possono rieseguire e ripartire da zero.

## Nuovo anno scolastico

Si prepara dall'app (Scuola, icona del calendario) mentre l'anno in corso continua. **Aprendolo si cancellano per sempre** voti, note, presenze, lezioni e registro dell'anno che si chiude, e le schede di chi non continua: non è l'annullamento degli script e non si può tornare indietro, se non da una copia del database.

## Chi vede cosa

| Chi | Come si riconosce | Cosa può fare |
|---|---|---|
| Direzione | amministratore, oppure Scuola e Valutazioni in modifica | tutto, compresi voti, soglie e anno scolastico |
| Segreteria | permesso Scuola in modifica | organizza, sposta lezioni, giustifica, gestisce le chiusure e corregge l'anno in preparazione; non fa l'appello, non vede i voti, non apre l'anno |
| Consultazione | permesso Scuola in lettura | vede tutta la scuola, senza modificare; i voti solo se ha anche Valutazioni in lettura |
| Insegnante | scheda insegnante collegata al suo account | solo le sue classi e i suoi allievi, voti compresi |
| Allievo | scheda allievo collegata al suo account | solo le sue lezioni, compiti, testi, presenze e i voti resi visibili |

Nessun profilo parte con i permessi nuovi: all'inizio la scuola la vede solo l'amministratore.
