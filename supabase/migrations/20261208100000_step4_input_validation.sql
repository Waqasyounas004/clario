-- =====================================================================
-- Clario – Step 4: input validation, database layer (last line of defence)
--   * public.clean_text(): the same sanitizer as Flutter / FastAPI / Edge Functions
--   * profiles.name: 2-50 characters, sanitized   (was <= 100)
--   * comments.body: 1-1000 (unchanged) + sanitized, so whitespace-only is impossible
--   * new-user trigger cleans the name so sign-up (incl. Google) can never fail on it
-- Invisible characters are written with chr() so this file stays plain ASCII.
-- =====================================================================

-- Sanitizer: remove invisible chars (soft hyphen U+00AD, U+180E, zero-width U+200B-200F,
-- bidi U+202A-202E, word joiner U+2060-2064, bidi isolates U+2066-2069, BOM U+FEFF),
-- control characters -> space, collapse whitespace, trim. Empty -> NULL.
create or replace function public.clean_text(t text)
returns text
language sql
immutable
parallel safe
set search_path = ''
as $$
  select nullif(btrim(regexp_replace(regexp_replace(regexp_replace(
           t,
           '[' || chr(173) || chr(6158) || chr(8203) || '-' || chr(8207) || chr(8234) || '-' || chr(8238)
               || chr(8288) || '-' || chr(8292) || chr(8294) || '-' || chr(8297) || chr(65279) || ']',
           '', 'g'),
         '[[:cntrl:]]', ' ', 'g'),
       '\s+', ' ', 'g')), '');
$$;

-- True when the text is already sanitized (what the app sends).
create or replace function public.is_clean_text(t text)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select t is not null and t = public.clean_text(t);
$$;


-- ---------------------------------------------------------------------
-- profiles.name: 2-50, sanitized
-- ---------------------------------------------------------------------
-- Make existing rows valid first (existing names are 3-4 characters, so nothing changes today).
update public.profiles
   set name = case
                when char_length(left(public.clean_text(name), 50)) >= 2
                  then btrim(left(public.clean_text(name), 50))
                else null
              end
 where name is not null
   and (not public.is_clean_text(name) or char_length(name) not between 2 and 50);

alter table public.profiles drop constraint if exists profiles_name_check;
alter table public.profiles add constraint profiles_name_check
  check (name is null or (public.is_clean_text(name) and char_length(name) between 2 and 50));


-- ---------------------------------------------------------------------
-- comments.body: 1-1000 (unchanged) and sanitized -> no whitespace-only / invisible-only comments
-- ---------------------------------------------------------------------
alter table public.comments add constraint comments_body_clean_check
  check (public.is_clean_text(body));


-- ---------------------------------------------------------------------
-- New user -> profile: clean the name and keep it within 2-50, otherwise NULL.
-- A long Google "full_name" is cut to 50; a 1-character name becomes NULL. Sign-up never fails.
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  v_name := btrim(left(public.clean_text(coalesce(new.raw_user_meta_data ->> 'name',
                                                  new.raw_user_meta_data ->> 'full_name')), 50));
  if v_name is null or char_length(v_name) < 2 then
    v_name := null;
  end if;

  insert into public.profiles (id, name)
  values (new.id, v_name)
  on conflict (id) do nothing;
  return new;
end;
$$;

revoke execute on function public.handle_new_user() from public, anon, authenticated;
