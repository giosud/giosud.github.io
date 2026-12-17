-- =====================================================================
-- BandApp - Scheda informazioni della banda: descrizione, Twitter/X e
-- coordinate dell'indirizzo (scelto da un elenco di indirizzi reali).
-- Da eseguire nell'editor SQL di Supabase dopo gli script precedenti.
-- =====================================================================
alter table public.bands add column if not exists description  text;
alter table public.bands add column if not exists twitter_url  text;
alter table public.bands add column if not exists address_lat  double precision;
alter table public.bands add column if not exists address_lon  double precision;
