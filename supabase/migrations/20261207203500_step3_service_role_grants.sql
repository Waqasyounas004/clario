-- =====================================================================
-- Clario – Step 3 fix: explicit grants for the service role
--   This project does not auto-grant new public tables to the Data API roles, so the
--   service role (used only inside Edge Functions) needs explicit privileges.
--   RLS is unchanged; anon/authenticated grants from Step 2 are unchanged.
-- =====================================================================
grant select, insert, update, delete on public.profiles             to service_role;
grant select, insert, update, delete on public.article_explanations to service_role;
grant select, insert, update, delete on public.bookmarks            to service_role;
grant select, insert, update, delete on public.comments             to service_role;
grant select, insert, update, delete on public.ai_usage             to service_role;
