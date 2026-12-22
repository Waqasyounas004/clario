-- =====================================================================
-- Clario – Step 6: Facebook login + Meta "Data Deletion Callback"
--   * public.find_user_by_identity(): Facebook user id -> Supabase user id (service role only)
--   * public.data_deletion_requests: confirmation codes for Meta's status URL
--     (no personal data: only a random code, the provider, the status and the time)
-- =====================================================================

-- Find a Supabase user by an OAuth identity (e.g. provider 'facebook', provider_id = the
-- app-scoped Facebook user id from Meta's signed_request). Returns NULL when not found.
create or replace function public.find_user_by_identity(p_provider text, p_provider_id text)
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select i.user_id
    from auth.identities i
   where i.provider = p_provider
     and i.provider_id = p_provider_id
   limit 1;
$$;

revoke execute on function public.find_user_by_identity(text, text) from public, anon, authenticated;
grant execute on function public.find_user_by_identity(text, text) to service_role;


-- Confirmation codes returned to Meta. The status URL shows { status: "deleted" } for a code.
create table if not exists public.data_deletion_requests (
  confirmation_code text primary key check (confirmation_code ~ '^[a-f0-9]{32}$'),
  provider          text not null default 'facebook' check (provider in ('facebook')),
  status            text not null default 'deleted' check (status in ('deleted')),
  created_at        timestamptz not null default now()
);

comment on table public.data_deletion_requests is
  'Meta data-deletion confirmation codes. No personal data. Written and read by the facebook-data-deletion Edge Function (service role) only.';

alter table public.data_deletion_requests enable row level security;
-- No policies: anon / authenticated can never see or change it.
revoke all on table public.data_deletion_requests from public, anon, authenticated;
grant select, insert on table public.data_deletion_requests to service_role;
