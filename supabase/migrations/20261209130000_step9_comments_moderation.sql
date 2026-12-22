-- =====================================================================
-- Step 9: comments + moderation
--   * get_comment_authors(): id, name, avatar_url of comment authors (logged-in users only)
--   * comments.moderation_reason (service role only: column grants for users)
--   * comment_reports: one report per user per comment; 3 reports -> comment 'flagged' (trigger)
--   * daily limit: 30 comments per user per day (ai_usage kind 'comment') -> HTTP 429 (PT429)
--   * webhook: AFTER INSERT on comments -> pg_net POST to the moderate-comment Edge Function,
--     with the shared secret read from Supabase Vault (never stored in this file)
--   * Realtime: comments added to the supabase_realtime publication (RLS applies)
-- =====================================================================

create extension if not exists pg_net with schema extensions;

-- ---------------------------------------------------------------------
-- comments.moderation_reason - users must not read it
-- ---------------------------------------------------------------------
alter table public.comments
  add column if not exists moderation_reason text check (moderation_reason is null or char_length(moderation_reason) <= 300);

comment on column public.comments.moderation_reason is
  'Why moderation flagged the comment (rule or AI). Service role only.';

-- Column grants instead of a table grant, so moderation_reason stays hidden.
revoke select on public.comments from authenticated;
grant select (id, user_id, article_url, body, status, created_at) on public.comments to authenticated;

-- ---------------------------------------------------------------------
-- Commenter names: ONLY id, name, avatar_url, ONLY for users with a comment the caller may see
-- ---------------------------------------------------------------------
create or replace function public.get_comment_authors(p_user_ids uuid[])
returns table (id uuid, name text, avatar_url text)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.name, p.avatar_url
  from public.profiles p
  where (select auth.uid()) is not null
    and p.id = any (p_user_ids[1:100])
    and exists (
      select 1 from public.comments c
      where c.user_id = p.id
        and (c.status = 'approved' or c.user_id = (select auth.uid()))
    );
$$;

comment on function public.get_comment_authors(uuid[]) is
  'Public name + avatar of comment authors (no email or other columns). Logged-in users only, max 100 ids.';

revoke execute on function public.get_comment_authors(uuid[]) from public, anon;
grant execute on function public.get_comment_authors(uuid[]) to authenticated;

-- ---------------------------------------------------------------------
-- comment_reports
-- ---------------------------------------------------------------------
create table if not exists public.comment_reports (
  id          bigint generated always as identity primary key,
  comment_id  bigint not null references public.comments (id) on delete cascade,
  reporter_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  reason      text check (reason is null or char_length(reason) <= 300),
  created_at  timestamptz not null default now(),
  unique (comment_id, reporter_id)
);

create index if not exists comment_reports_reporter_idx on public.comment_reports (reporter_id);

alter table public.comment_reports enable row level security;

-- Users insert their own reports only, about a comment they can see that is not theirs.
create policy "comment_reports: insert own"
  on public.comment_reports for insert to authenticated
  with check (
    (select auth.uid()) = reporter_id
    and exists (
      select 1 from public.comments c
      where c.id = comment_id and c.status = 'approved' and c.user_id <> (select auth.uid())
    )
  );

revoke all on public.comment_reports from anon, authenticated;
grant insert (comment_id, reason) on public.comment_reports to authenticated;
grant select, insert, update, delete on public.comment_reports to service_role;

-- 3 reports -> flagged
create or replace function public.flag_reported_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if (select count(*) from public.comment_reports r where r.comment_id = new.comment_id) >= 3 then
    update public.comments
       set status = 'flagged', moderation_reason = 'Reported by 3 or more users'
     where id = new.comment_id and status = 'approved';
  end if;
  return new;
end;
$$;

revoke execute on function public.flag_reported_comment() from public, anon, authenticated;

drop trigger if exists comment_reports_flag on public.comment_reports;
create trigger comment_reports_flag
  after insert on public.comment_reports
  for each row execute function public.flag_reported_comment();

-- ---------------------------------------------------------------------
-- Daily limit: 30 comments per user per day (counted on insert, so deleting does not reset it)
-- ---------------------------------------------------------------------
alter table public.ai_usage drop constraint if exists ai_usage_kind_check;
alter table public.ai_usage add constraint ai_usage_kind_check check (kind in ('chat', 'explain', 'comment'));

-- Same function as Step 3, now also accepting 'comment'.
create or replace function public.increment_ai_usage(p_user uuid, p_kind text, p_limit int)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  if p_user is null or p_kind not in ('chat', 'explain', 'comment') then
    raise exception 'invalid arguments';
  end if;
  if p_limit is null or p_limit < 1 then
    return false;
  end if;

  insert into public.ai_usage as u (user_id, day, kind, count)
  values (p_user, current_date, p_kind, 1)
  on conflict (user_id, day, kind)
    do update set count = u.count + 1
    where u.count < p_limit
  returning u.count into v_count;

  return v_count is not null;
end;
$$;

revoke execute on function public.increment_ai_usage(uuid, text, int) from public, anon, authenticated;
grant execute on function public.increment_ai_usage(uuid, text, int) to service_role;

create or replace function public.enforce_comment_limit()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- Only users are limited (the service role / SQL editor have no auth.uid()).
  if (select auth.uid()) is not null
     and not public.increment_ai_usage((select auth.uid()), 'comment', 30) then
    raise sqlstate 'PT429'
      using message = 'You''ve reached today''s limit of 30 comments. Please try again tomorrow.';
  end if;
  return new;
end;
$$;

revoke execute on function public.enforce_comment_limit() from public, anon, authenticated;

drop trigger if exists comments_daily_limit on public.comments;
create trigger comments_daily_limit
  before insert on public.comments
  for each row execute function public.enforce_comment_limit();

-- ---------------------------------------------------------------------
-- Moderation webhook (pg_net, async: never slows down or blocks the insert)
-- Needs the Vault secret 'moderation_webhook_secret' (same value as the function secret
-- MODERATION_WEBHOOK_SECRET). Without it, comments simply stay 'approved'.
-- ---------------------------------------------------------------------
create or replace function public.notify_comment_moderation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_secret text;
begin
  select decrypted_secret into v_secret
    from vault.decrypted_secrets
   where name = 'moderation_webhook_secret'
   limit 1;
  if v_secret is null then
    raise warning 'moderation webhook: vault secret moderation_webhook_secret is missing';
    return new;
  end if;
  perform net.http_post(
    url := 'https://ozbjdglpnpdossvkcwcb.supabase.co/functions/v1/moderate-comment',
    body := jsonb_build_object(
      'type', 'INSERT', 'table', 'comments', 'schema', 'public',
      'record', jsonb_build_object('id', new.id, 'user_id', new.user_id)
    ),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-webhook-secret', v_secret),
    timeout_milliseconds := 30000
  );
  return new;
exception when others then
  -- Moderation must never block a comment.
  raise warning 'moderation webhook failed: %', sqlerrm;
  return new;
end;
$$;

revoke execute on function public.notify_comment_moderation() from public, anon, authenticated;

drop trigger if exists comments_moderation_webhook on public.comments;
create trigger comments_moderation_webhook
  after insert on public.comments
  for each row execute function public.notify_comment_moderation();

-- ---------------------------------------------------------------------
-- Realtime (postgres_changes respects RLS + column grants)
-- ---------------------------------------------------------------------
do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'comments') then
    alter publication supabase_realtime add table public.comments;
  end if;
end;
$$;
