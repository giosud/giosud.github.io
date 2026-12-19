# Restyling «Sfilata» con Bacheca: esito

Branch `restyling-sfilata`, creato da `master` pulito (c97b086). Non è ancora unito a `master`, quindi non è pubblicato. Su Supabase non ho eseguito nulla.

## Prima di usare la Bacheca: lo script

1. Supabase → SQL Editor → incolla tutto `supabase/migrations/04_bacheca.sql` → Run. Si può rieseguire senza perdere dati. Deve essere già stato eseguito `03_fase3.sql`: se non l'hai ancora fatto, esegui prima quello. Non rieseguire 01 e 02.
2. Ripubblica la funzione `send-push`: ho cambiato una riga, così toccando la push di un avviso si apre l'avviso. Senza questo passo la push arriva lo stesso, ma apre l'evento collegato o l'agenda.

Finché lo script non è eseguito l'app funziona: nella Home, al posto dei messaggi, compare «La bacheca non è ancora disponibile».

Cosa fa lo script:

- crea le tabelle `board_posts` e `board_post_reads`, la colonna `notifications.post_id` e le funzioni usate dall'app;
- imposta i permessi: con Bacheca in Lettura si legge, con Gestione si scrive;
- solo alla prima esecuzione dà Bacheca in Lettura ai profili automatici Membro e Rinforzo già esistenti;
- da quel momento crea da solo i messaggi per evento nuovo o cambiato, parte aggiunta, richiesta di parte chiusa e nuovo membro. Non crea messaggi per ciò che è successo prima.

## Cosa è fatto

- **Aspetto**: tema chiaro e scuro, font Caladea e Inter inclusi nell'app, stesso layout in tutte le pagine.
- **Navigazione**: schede in basso Home, Agenda, Brani, Banda. Il pulsante + mostra solo ciò che si ha il permesso di fare. I rinforzi vedono Home, Agenda e Brani. Il logo in alto a sinistra apre «Le mie bande».
- **Home**: biglietto del prossimo evento (ridotto quando si scorre), Bacheca, «Da gestire» per chi gestisce, versione dedicata per i rinforzi. Si apre sull'ultima banda usata.
- **Bacheca**: messaggi automatici e avvisi a tutti, ai convocati o a una sezione; in evidenza; notifica; chi ha visto e chi no, con «Ricorda»; modifica ed eliminazione.
- **Evento**: chi gestisce ha Informazioni, Repertorio e Membri con salvataggio unico; gli altri hanno Info, Scaletta e Le mie parti, con download.
- **Brani**: scheda con Informazioni e Parti, più PDF per brano con le pagine per strumento, editor con griglia delle pagine.
- **Profilo**: Aspetto (Chiaro, Scuro, Automatico), «Testo più grande» e uscita dall'app.
- L'elenco delle notifiche non aspetta più il service worker per comparire.

Le funzioni esistenti sono rimaste: riconoscimento degli strumenti e OCR, permessi a profili, visibilità dei brani, appello, QR, Excel, push, promemoria, ricorrenze, inviti.

## Verifiche

| Verifica | Esito |
|---|---|
| `dotnet build BandApp.slnx` | 0 errori, 0 avvisi |
| `dotnet test` | 41 superati su 41 |
| Script 01–04 su un database PostgreSQL locale in memoria, con 04 eseguito tre volte | 35 controlli su 35 |
| Browser a 390×844 e con finestra più alta, con un finto server locale e dati inventati | provate le pagine principali come amministratore, membro e rinforzo |
| Pubblicazione di prova | riuscita; font e nuovi script inclusi nell'elenco offline |

Chiaro e scuro sono stati provati entrambi, ma non ogni pagina in entrambi i temi. Non è stato creato nessun account.

**Non provato**: Supabase vero, push reali, OCR su spartiti scansionati, funzionamento offline, stampa del QR, telefoni reali (iPhone compreso).

## Da decidere o da sapere

- **«Senza risposta»** non c'è: oggi chi è convocato risulta subito «Ci sono». Il biglietto mostra ci sono, non vengono, convocati.
- **Biglietto di chi gestisce**: la specifica mette i conteggi al posto dei pulsanti. Ho tenuto entrambi quando la persona è anche convocata, altrimenti non potrebbe rispondere dalla Home.
- **Rinforzi, «Referente»**: i rinforzi non possono leggere l'elenco dei membri, quindi c'è il contatto della banda (telefono o email, se inseriti).
- **Avviso a «Tutti»**: i rinforzi lo vedono solo se è collegato a un evento a cui sono convocati.
- **Modifica di un avviso**: non manda una nuova notifica; per quella c'è «Ricorda».
- **Sezioni**: la scelta usa il testo scritto nella scheda di ogni membro. Conviene scriverle sempre allo stesso modo.
- **Licenza di Caladea**: la specifica indica Apache 2.0, il pacchetto scaricato riporta OFL 1.1. Entrambe permettono l'uso; il testo è in `wwwroot/fonts`.
- **«Parti per l'evento»** (pag. 12, futura) non è stata realizzata.

## Da provare a mano

1. Esegui lo script, poi pubblica un avviso con notifica e aprilo da un altro telefono: dalla push si deve arrivare all'avviso.
2. Controlla «visto da…» e usa «Ricorda».
3. Crea un evento, poi cambiane l'orario: in bacheca devono comparire due messaggi.
4. Da membro chiedi una parte; da chi gestisce il repertorio aggiungila; controlla il messaggio in bacheca.
5. Entra come rinforzo: deve vedere solo ciò che riguarda i suoi eventi.
6. Carica un PDF scansionato e correggi gli strumenti nell'editor.
7. Fai l'appello con il QR e controlla che l'elenco si aggiorni (ogni 15 secondi).
8. Su iPhone e Android: app installata, tema scuro, testo più grande, apertura senza rete.

## File nuovi

- `supabase/migrations/04_bacheca.sql`
- `BandApp/Models/Board.cs`
- `BandApp/Services/`: `BandContext.cs`, `BandFeed.cs`, `Dates.cs`, `PartGroup.cs`
- `BandApp/Pages/`: `BandHome`, `Board`, `BoardCompose`, `BoardPostDetail`, `MemberInvite`
- `BandApp/Shared/`: `ActionBar`, `ActionSheet`, `AppTopBar`, `Avatar`, `BoardPostCard`, `BoardPosts`, `BottomTabBar`, `Check`, `DateBadge`, `Dialog`, `FieldBox`, `FilterChips`, `Icon`, `ListRow`, `PageState`, `PermBadge`, `PresenceQr`, `RoleTag`, `Rsvp`, `Segmented`, `Ticket`, `Toggle`
- `BandApp/wwwroot/fonts/` e `BandApp/wwwroot/js/`: `bacheca.js`, `condividi.js`, `scorri.js`

## File modificati

- Tutte le altre pagine in `BandApp/Pages/` e i componenti esistenti in `BandApp/Shared/`
- `App.razor`, `Program.cs`, `Layout/MainLayout.razor`, `Models/Models.cs`, `Services/BandService.cs`
- `wwwroot/`: `css/app.css`, `index.html`, `manifest.webmanifest`, `service-worker.published.js`
- `supabase/functions/send-push/index.ts`

## File eliminati

Sostituiti dalle nuove barre: `Layout/NavMenu.razor` e `.css`, `Layout/LoginDisplay.razor`, `Layout/MainLayout.razor.css`.
