-- =====================================================================
-- BandApp - Notifiche push sul telefono (livello 2).
-- Da eseguire dopo 20261216000016_notifiche.sql.
-- Qui si salvano solo le iscrizioni dei dispositivi; l'invio lo fa la funzione
-- supabase/functions/send-push (vedi il README nella stessa cartella).
-- =====================================================================

create table public.push_subscriptions (
    id          uuid primary key default gen_random_uuid(),
    user_id     uuid not null references public.profiles (id) on delete cascade,
    endpoint    text not null unique,
    p256dh      text not null,
    auth        text not null,
    created_at  timestamptz not null default now()
);
create index push_subscriptions_user_idx on public.push_subscriptions (user_id);

alter table public.push_subscriptions enable row level security;
create policy push_select on public.push_subscriptions for select to authenticated using (user_id = auth.uid());
create policy push_delete on public.push_subscriptions for delete to authenticated using (user_id = auth.uid());
grant select, delete on public.push_subscriptions to authenticated;
-- la funzione di invio (send-push) legge e ripulisce le iscrizioni con il ruolo service_role
grant select, delete on public.push_subscriptions to service_role;

-- Iscrive il dispositivo corrente per l'utente che ha fatto l'accesso
-- (se lo stesso dispositivo era iscritto per un altro utente, passa a quello attuale)
create or replace function public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth text)
returns void
language plpgsql security definer set search_path = public as $$
begin
    if auth.uid() is null then raise exception 'Accedi per attivare le notifiche'; end if;
    insert into public.push_subscriptions (user_id, endpoint, p256dh, auth)
    values (auth.uid(), p_endpoint, p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth;
end;
$$;
revoke execute on function public.save_push_subscription(text, text, text) from public, anon;
grant execute on function public.save_push_subscription(text, text, text) to authenticated;
