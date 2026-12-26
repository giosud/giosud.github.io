# Avviso di nuova versione e Novità (21/12)

## Cosa è cambiato

**Avviso "È disponibile una nuova versione di diAPPason"**
- La nuova versione si scarica in sottofondo e resta in attesa. Quando è pronta compare una barra in basso con **Aggiorna** e una X.
- "Aggiorna" attiva la nuova versione e ricarica la pagina una volta sola. Se l'app è aperta in più schede, si ricaricano tutte.
- Con la X la barra si chiude e ricompare al controllo successivo o alla riapertura dell'app.
- Il controllo avviene all'avvio, ogni 60 minuti e ogni volta che si torna sull'app.
- Chi non tocca "Aggiorna" riceve comunque la nuova versione dopo aver chiuso del tutto l'app.

**Novità**
- Dopo un aggiornamento compare una volta "Cosa c'è di nuovo", con il pulsante "Ho capito".
- Nel Profilo c'è la riga "Novità", che apre l'elenco di tutte le versioni (`/novita`).
- Al primo utilizzo su un dispositivo il riquadro non compare: la versione viene solo segnata come vista. Vale anche per chi usa già l'app, quindi il primo riquadro si vedrà con la prossima voce aggiunta a `novita.json`.

## A ogni pubblicazione importante
Aggiungere una voce **in cima** a `BandApp/wwwroot/novita.json`, con una `versione` diversa dalle precedenti (di solito la data; se se ne pubblicano due nello stesso giorno, ad esempio `2026.12.21.2`; per le versioni con un numero, come la `1.1.0` del 26/12, si usa quel numero, uguale al tag Git `v1.1.0`). Massimo 3-4 punti, frasi semplici. Senza una voce nuova l'avviso di aggiornamento compare lo stesso, il riquadro no.

## Il primo passaggio
Chi ha ancora la vecchia app non ha l'avviso: per passare a questa versione serve **ancora la doppia ricarica**, come finora. Dall'aggiornamento successivo compare la barra.

Per questo in `service-worker.published.js` l'attivazione immediata (`skipWaiting`) resta in un solo caso: quando la versione in uso non contiene `js/aggiornamenti.js`. Togliendola del tutto, chi ha la vecchia app sarebbe rimasto fermo, senza avviso, finché non avesse chiuso completamente l'app: ricaricare non sarebbe bastato.

## File toccati
- `BandApp/wwwroot/service-worker.published.js`, `service-worker.js`: attesa della nuova versione e messaggio `SKIP_WAITING`
- `BandApp/wwwroot/js/aggiornamenti.js` (nuovo): registrazione, controlli e barra
- `BandApp/wwwroot/index.html`, `css/app.css`: barra e stili
- `BandApp/wwwroot/novita.json` (nuovo): elenco delle versioni
- `BandApp/Services/NewsService.cs`, `Shared/NewsPrompt.razor`, `Shared/NewsList.razor`, `Pages/News.razor` (nuovi)
- `BandApp/Layout/MainLayout.razor`, `Pages/MyProfile.razor`, `Program.cs`: collegamenti

## Come provarlo
1. Pubblicare questa versione. Aprire l'app, attendere qualche secondo e ricaricare due volte: nel Profilo compare "Novità".
2. Aggiungere una voce in cima a `novita.json` e pubblicare di nuovo.
3. Tornare sull'app (o riaprirla): dopo qualche secondo compare la barra. Toccare "Aggiorna": l'app si ricarica una volta e mostra "Cosa c'è di nuovo".
4. Toccare "Ho capito" e ricaricare: il riquadro non deve ricomparire.
5. Aprire Profilo → Novità.

## Prove fatte
Build e publish in Release riusciti; 61 test su 61 superati; `novita.json` e `js/aggiornamenti.js` presenti in `service-worker-assets.js`.
Provato in Edge, con un server locale e dati finti, il passaggio vecchia app → questa versione → versione successiva: doppia ricarica la prima volta, poi barra, X, ricomparsa alla riapertura, una sola ricarica con "Aggiorna" (anche con due schede aperte), riquadro mostrato una volta, pagina Novità. Barra vista su telefono, tablet e computer, chiaro e scuro, con il menu laterale.

Da provare: telefono vero (app installata, anche iPhone) e le pagine con i pulsanti in fondo su tablet e computer.
