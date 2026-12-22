-- =====================================================================
-- Clario – Step 7b: chat with news knowledge (RAG) and full article text
--   * news_search_cache: GNews results per normalized query, 30 min (protects the 100/day quota)
--   * article_texts:     full article text extracted by explain-article / chat (max 12 000 chars)
-- Both are server-side caches: RLS on, no policies, service role only. No personal data.
-- =====================================================================

create table if not exists public.news_search_cache (
  query_key  text primary key check (char_length(query_key) between 1 and 200),
  articles   jsonb not null default '[]'::jsonb check (jsonb_typeof(articles) = 'array'),
  fetched_at timestamptz not null default now()
);

comment on table public.news_search_cache is
  'GNews results used by the chat function (RAG), per normalized query; reused for 30 minutes. Service role only.';

alter table public.news_search_cache enable row level security;
revoke all on table public.news_search_cache from public, anon, authenticated;
grant select, insert, update, delete on table public.news_search_cache to service_role;


create table if not exists public.article_texts (
  article_url text primary key check (char_length(article_url) <= 2000),
  text        text not null check (char_length(text) between 1 and 12000),
  fetched_at  timestamptz not null default now()
);

comment on table public.article_texts is
  'Full text of news articles (from the publisher page), used by explain-article and chat. Service role only.';

alter table public.article_texts enable row level security;
revoke all on table public.article_texts from public, anon, authenticated;
grant select, insert, update on table public.article_texts to service_role;
