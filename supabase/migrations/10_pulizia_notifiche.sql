-- Pulizia automatica delle notifiche (21 dicembre 2026)
-- Ogni notte alle 03:30 UTC cancella le notifiche (campanella) create piu' di 6 mesi fa,
-- lette o no. Le notifiche push sul telefono non cambiano: il webhook di send-push
-- reagisce solo all'inserimento, non alla cancellazione.
-- Lo script si puo' rieseguire senza danni.

create or replace function public.delete_old_notifications()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare v_count integer;
begin
    delete from public.notifications where created_at < now() - interval '6 months';
    get diagnostics v_count = row_count;
    return v_count;
end;
$$;

-- solo il database la esegue: gli utenti dell'app non possono chiamarla
revoke all on function public.delete_old_notifications() from public, anon, authenticated;

-- Pianificazione giornaliera (pg_cron, gia' attivo per ricorrenze e promemoria)
do $$
begin
    create extension if not exists pg_cron;
    perform cron.unschedule('bandapp-pulizia-notifiche') where exists (select 1 from cron.job where jobname = 'bandapp-pulizia-notifiche');
    perform cron.schedule('bandapp-pulizia-notifiche', '30 3 * * *', 'select public.delete_old_notifications()');
exception when others then
    raise notice 'pg_cron non disponibile (%): la pulizia delle notifiche non partira'' finche'' non e'' attivo.', sqlerrm;
end;
$$;

-- Prima pulizia subito (restituisce quante notifiche ha cancellato)
select public.delete_old_notifications() as notifiche_cancellate;
