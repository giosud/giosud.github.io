// Invia la notifica push ai dispositivi dell'utente a cui e' stata creata una riga in "notifications".
// Viene chiamata da un Database Webhook (tabella notifications, evento INSERT). Vedi README.md.
import { createClient } from "npm:@supabase/supabase-js@2";
import webpush from "npm:web-push@3.6.7";

const admin = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

webpush.setVapidDetails(
  Deno.env.get("VAPID_SUBJECT") ?? "mailto:admin@example.com",
  Deno.env.get("VAPID_PUBLIC_KEY")!,
  Deno.env.get("VAPID_PRIVATE_KEY")!,
);

Deno.serve(async (req) => {
  const payload = await req.json();
  const n = payload.record;
  if (!n?.user_id) return new Response("nessuna notifica", { status: 400 });

  const { data: subs, error } = await admin.from("push_subscriptions").select("*").eq("user_id", n.user_id);
  if (error) console.error("lettura iscrizioni fallita", error.message);
  const url = n.school_lesson_id ? `bande/${n.band_id}/scuola/lezioni/${n.school_lesson_id}`
    : n.is_school ? `bande/${n.band_id}/scuola`
    : n.inventory_item_id ? `bande/${n.band_id}/inventario?oggetto=${n.inventory_item_id}`
    : n.poll_id ? `bande/${n.band_id}/sondaggi?sondaggio=${n.poll_id}`
    : n.post_id ? `bande/${n.band_id}/bacheca/${n.post_id}`
    : n.event_id ? `bande/${n.band_id}/eventi/${n.event_id}`
    : n.piece_id ? `bande/${n.band_id}/repertorio/${n.piece_id}`
    : `bande/${n.band_id}/agenda`;
  const message = JSON.stringify({ title: n.title, body: n.body ?? "", url });

  console.log(`notifica ${n.id} per utente ${n.user_id}: ${subs?.length ?? 0} dispositivi iscritti`);
  let sent = 0;
  for (const s of subs ?? []) {
    try {
      await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, message);
      sent++;
    } catch (e) {
      // dispositivo non piu' valido (app disinstallata o permesso revocato): lo togliamo
      if (e.statusCode === 404 || e.statusCode === 410) await admin.from("push_subscriptions").delete().eq("id", s.id);
      else console.error("push fallita", e.statusCode, e.body ?? e.message);
    }
  }
  console.log(`inviate ${sent}`);
  return new Response(JSON.stringify({ sent }), { headers: { "Content-Type": "application/json" } });
});
