-- =====================================================================
-- Clario – Step 3: AI usage limits
--   chat_usage (unused) is replaced by ai_usage, one counter per user, day and kind.
--   increment_ai_usage() is called by the Edge Functions (service role) before each AI call.
-- =====================================================================

drop table if exists public.chat_usage;

create table public.ai_usage (
  user_id uuid not null references auth.users (id) on delete cascade,
  day     date not null default current_date,           -- UTC day
  kind    text not null check (kind in ('chat', 'explain')),
  count   integer not null default 0 check (count >= 0),
  primary key (user_id, day, kind)
);

alter table public.ai_usage enable row level security;
-- No policies: only the service role (bypasses RLS) can read or write.
revoke all on public.ai_usage from anon, authenticated;


-- Atomically add 1 to today's counter. Returns false (and changes nothing) when the
-- counter has already reached p_limit. Two requests at the same time cannot both pass.
create or replace function public.increment_ai_usage(p_user uuid, p_kind text, p_limit int)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  if p_user is null or p_kind not in ('chat', 'explain') then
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

  return v_count is not null;   -- null = the conflict row was at the limit, nothing updated
end;
$$;

-- Give back one use when the AI call failed after the counter was increased.
create or replace function public.refund_ai_usage(p_user uuid, p_kind text)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.ai_usage
     set count = count - 1
   where user_id = p_user and day = current_date and kind = p_kind and count > 0;
$$;

revoke execute on function public.increment_ai_usage(uuid, text, int) from public, anon, authenticated;
revoke execute on function public.refund_ai_usage(uuid, text) from public, anon, authenticated;
grant execute on function public.increment_ai_usage(uuid, text, int) to service_role;
grant execute on function public.refund_ai_usage(uuid, text) to service_role;
