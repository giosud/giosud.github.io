# Notifiche push: attivazione su Supabase

Fai questi passi una sola volta. Le chiavi si inseriscono solo nel pannello Supabase e nel file `appsettings.json` (la chiave pubblica): la chiave privata non va mai nel codice né in chat.

1. **Chiavi VAPID.** Da un terminale: `npx web-push generate-vapid-keys`. Ottieni una chiave pubblica e una privata.
2. **Script SQL.** Esegui la parte «notifiche push» di `supabase/migrations/02_fase2.sql` nello SQL Editor (già inclusa se hai eseguito tutto il file).
3. **Segreti della funzione.** Supabase → Edge Functions → Secrets, aggiungi:
   - `VAPID_PUBLIC_KEY` = la chiave pubblica
   - `VAPID_PRIVATE_KEY` = la chiave privata
   - `VAPID_SUBJECT` = `mailto:` seguito dalla tua email
4. **Funzione.** Supabase → Edge Functions → Deploy a new function → nome `send-push` → incolla il contenuto di `index.ts` → Deploy.
5. **Webhook.** Supabase → Database → Webhooks → Create: tabella `notifications`, evento `Insert`, tipo `Supabase Edge Functions`, funzione `send-push`.
6. **App.** In `BandApp/wwwroot/appsettings.json` aggiungi `"Push": { "VapidPublicKey": "<chiave pubblica>" }` e pubblica.
7. **Telefono.** Nella pagina Notifiche dell'app premi «Attiva notifiche sul telefono». Su iPhone l'app deve prima essere aggiunta alla schermata Home (Condividi → Aggiungi alla schermata Home), con iOS 16.4 o successivo.

## Aggiornare la funzione

Quando cambia `index.ts` va ripubblicata a mano: Supabase → Edge Functions → `send-push` → incolla il nuovo contenuto → Deploy. Segreti e webhook restano quelli di prima.

La versione 1.1.0 (26/12/2026) apre la lezione, o la scuola, toccando una notifica della scuola di musica. Senza ripubblicarla la notifica arriva lo stesso, ma apre l'agenda.
