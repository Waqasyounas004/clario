-- Step 8: better summaries.
-- article_explanations: which prompt version made the explanation (older ones are regenerated),
-- and the result of the automatic quality checks.
-- profiles.preferred_level already exists (Step 2) and users may already update it.

alter table public.article_explanations
  add column if not exists prompt_version integer not null default 1,
  add column if not exists quality text not null default 'ok'
    check (quality in ('ok', 'flagged')),
  add column if not exists quality_issues text[] not null default '{}'
    check (cardinality(quality_issues) <= 10);

comment on column public.article_explanations.prompt_version is
  'Prompt version (supabase/functions/_shared/explain_prompts.json). Rows with an older version are regenerated.';
comment on column public.article_explanations.quality is
  'ok = passed the automatic checks; flagged = still failed after one stricter retry.';
comment on column public.article_explanations.quality_issues is
  'Failed check codes: numbers, summary_short, summary_long, tldr_long.';
