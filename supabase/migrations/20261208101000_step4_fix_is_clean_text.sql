-- =====================================================================
-- Clario – Step 4 fix: is_clean_text() must return FALSE (not NULL) for text that cleans to
-- nothing (spaces only, invisible characters only). A CHECK constraint PASSES on NULL, so the
-- old version let whitespace-only comments through.
-- =====================================================================
create or replace function public.is_clean_text(t text)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select coalesce(t is not null and t = public.clean_text(t), false);
$$;

-- Remove any rows that slipped through before this fix (none expected).
delete from public.comments where not public.is_clean_text(body);
