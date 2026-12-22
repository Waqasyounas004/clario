-- =====================================================================
-- Clario – Step 2: database foundation
--   Tables: profiles, article_explanations, bookmarks, comments, chat_usage
--   Every table has RLS enabled. The anon role gets NO access to any table.
--   Trigger: new auth user -> profiles row (+ backfill for existing users)
--   Storage: private bucket "avatars", users only touch files in "<uid>/..."
-- =====================================================================


-- ---------------------------------------------------------------------
-- Helper: keep updated_at current
-- ---------------------------------------------------------------------
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;


-- ---------------------------------------------------------------------
-- profiles: one row per user (created by the trigger below)
-- ---------------------------------------------------------------------
create table public.profiles (
  id              uuid primary key references auth.users (id) on delete cascade,
  name            text check (name is null or char_length(name) <= 100),
  avatar_url      text check (avatar_url is null or char_length(avatar_url) <= 500),
  preferred_level text not null default 'beginner'
                  check (preferred_level in ('beginner', 'intermediate', 'expert')),
  country         text check (country is null or country ~ '^[a-z]{2}$'),
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

alter table public.profiles enable row level security;

create policy "profiles: select own"
  on public.profiles for select to authenticated
  using ((select auth.uid()) = id);

create policy "profiles: update own"
  on public.profiles for update to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- No insert/delete policies: rows are created by the trigger and removed by the FK cascade.
revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
-- Users may only change these columns (not id / created_at / updated_at)
grant update (name, avatar_url, preferred_level, country) on public.profiles to authenticated;


-- ---------------------------------------------------------------------
-- article_explanations: shared cache of AI explanations (written by the server only)
-- ---------------------------------------------------------------------
create table public.article_explanations (
  id          bigint generated always as identity primary key,
  article_url text not null check (char_length(article_url) <= 2000),
  level       text not null check (level in ('beginner', 'intermediate', 'expert')),
  payload     jsonb not null,
  model       text,
  created_at  timestamptz not null default now(),
  unique (article_url, level)
);

alter table public.article_explanations enable row level security;

create policy "article_explanations: logged-in users can read"
  on public.article_explanations for select to authenticated
  using (true);

-- No insert/update/delete policies: only the service role (which bypasses RLS) writes.
revoke all on public.article_explanations from anon, authenticated;
grant select on public.article_explanations to authenticated;


-- ---------------------------------------------------------------------
-- bookmarks: saved articles per user
-- ---------------------------------------------------------------------
create table public.bookmarks (
  id          bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  article_url text not null check (char_length(article_url) <= 2000),
  title       text not null check (char_length(title) between 1 and 500),
  image       text check (image is null or char_length(image) <= 2000),
  source      text check (source is null or char_length(source) <= 200),
  saved_at    timestamptz not null default now(),
  unique (user_id, article_url)
);

alter table public.bookmarks enable row level security;

create policy "bookmarks: select own"
  on public.bookmarks for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "bookmarks: insert own"
  on public.bookmarks for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "bookmarks: delete own"
  on public.bookmarks for delete to authenticated
  using ((select auth.uid()) = user_id);

revoke all on public.bookmarks from anon, authenticated;
grant select, insert, delete on public.bookmarks to authenticated;


-- ---------------------------------------------------------------------
-- comments: comments on articles
-- ---------------------------------------------------------------------
create table public.comments (
  id          bigint generated always as identity primary key,
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  article_url text not null check (char_length(article_url) <= 2000),
  body        text not null check (char_length(body) between 1 and 1000),
  status      text not null default 'approved'
              check (status in ('approved', 'pending', 'flagged', 'rejected')),
  created_at  timestamptz not null default now()
);

create index comments_article_url_created_at_idx on public.comments (article_url, created_at desc);
create index comments_user_id_idx on public.comments (user_id);

alter table public.comments enable row level security;

-- Logged-in users read approved comments (and always see their own, e.g. while pending moderation)
create policy "comments: read approved or own"
  on public.comments for select to authenticated
  using (status = 'approved' or (select auth.uid()) = user_id);

create policy "comments: insert own"
  on public.comments for insert to authenticated
  with check ((select auth.uid()) = user_id);

create policy "comments: delete own"
  on public.comments for delete to authenticated
  using ((select auth.uid()) = user_id);

revoke all on public.comments from anon, authenticated;
grant select, delete on public.comments to authenticated;
-- Users can only fill article_url and body. user_id defaults to auth.uid() and status to
-- 'approved', so a user can never mark their own comment as approved after moderation exists.
grant insert (article_url, body) on public.comments to authenticated;


-- ---------------------------------------------------------------------
-- chat_usage: per-user daily chatbot counter (service role only)
-- ---------------------------------------------------------------------
create table public.chat_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day     date not null default current_date,
  count   integer not null default 0 check (count >= 0),
  primary key (user_id, day)
);

alter table public.chat_usage enable row level security;
-- No policies at all: only the service role (bypasses RLS) can read or write.
revoke all on public.chat_usage from anon, authenticated;


-- ---------------------------------------------------------------------
-- New user -> profiles row
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, name)
  values (
    new.id,
    -- email sign-up stores "name"; Google stores "full_name" / "name"
    left(nullif(trim(coalesce(new.raw_user_meta_data ->> 'name',
                              new.raw_user_meta_data ->> 'full_name')), ''), 100)
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

revoke execute on function public.handle_new_user() from public, anon, authenticated;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill: profiles for users who signed up before this migration
insert into public.profiles (id, name)
select u.id,
       left(nullif(trim(coalesce(u.raw_user_meta_data ->> 'name',
                                 u.raw_user_meta_data ->> 'full_name')), ''), 100)
from auth.users u
on conflict (id) do nothing;


-- ---------------------------------------------------------------------
-- Storage: private "avatars" bucket, files must live under "<uid>/..."
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 2097152,                -- 2 MB
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "avatars: read own folder"
  on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "avatars: upload to own folder"
  on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "avatars: update own folder"
  on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "avatars: delete own folder"
  on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = (select auth.uid())::text);
