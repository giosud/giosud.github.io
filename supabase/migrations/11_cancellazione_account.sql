-- Cancellazione dell'account dall'app (21 dicembre 2026)
-- Solo membri e rinforzi: chi e' amministratore di una banda non puo' cancellarsi
-- finche' ha quel ruolo (prima passa il ruolo a un altro o elimina la banda).
-- Si blocca anche chi ha in prestito oggetti dell'inventario, per non perderne traccia.
--
-- Cosa sparisce cancellando l'utente da auth.users (gia' "on delete cascade"):
--   profilo, iscrizioni alle bande e tutto cio' che dipende dall'iscrizione
--   (strumenti, permessi, partecipazioni e presenze, voti, letture avvisi, richieste parti),
--   notifiche, dispositivi push.
-- Cosa resta senza nome dell'autore ("on delete set null"): avvisi in bacheca, sondaggi,
--   eventi, brani e ricorrenze creati, storico prestiti (che conserva il nome scritto).
-- La foto profilo la toglie l'app dallo storage prima di chiamare questa funzione.
-- Lo script si puo' rieseguire senza danni.

create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
    v_uid uuid := auth.uid();
    v_band text;
    v_items int;
begin
    if v_uid is null then
        raise exception 'Devi aver fatto l''accesso per eliminare l''account.';
    end if;

    select b.name into v_band
    from public.band_members m join public.bands b on b.id = m.band_id
    where m.user_id = v_uid and m.role = 'admin'
    limit 1;
    if v_band is not null then
        raise exception 'Sei amministratore di «%»: per eliminare l''account passa prima il ruolo a un altro membro o elimina la banda.', v_band;
    end if;

    select count(*) into v_items
    from public.inventory_items i join public.band_members m on m.id = i.holder_member_id
    where m.user_id = v_uid;
    if v_items > 0 then
        raise exception 'Hai ancora in prestito % oggetti dell''inventario: restituiscili prima di eliminare l''account.', v_items;
    end if;

    -- le bande create da questo utente (ora amministrate da altri) passano al loro amministratore,
    -- perche' bands.created_by non ammette valori vuoti
    update public.bands b
    set created_by = m.user_id
    from public.band_members m
    where b.created_by = v_uid and m.band_id = b.id and m.role = 'admin';

    if exists (select 1 from public.bands where created_by = v_uid) then
        raise exception 'Una banda creata da te non ha un amministratore: contatta il supporto.';
    end if;

    delete from auth.users where id = v_uid;
end;
$$;

revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
