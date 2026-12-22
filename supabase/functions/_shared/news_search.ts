// News retrieval for the chat (RAG): decide if a question needs news, build a GNews query,
// fetch up to 5 articles, cache them per normalized query for 30 minutes (news_search_cache).
//
// TODO (Step 10): retrieve from the Supabase articles table (filled by fetch-news) instead of
// calling GNews directly.

import { admin } from "./supabase.ts";

const GNEWS_URL = "https://gnews.io/api/v4";
const MAX_ARTICLES = 5;
const CACHE_MINUTES = 30;
const FETCH_TIMEOUT_MS = 8_000;
const MAX_KEYWORDS = 4;

export interface NewsSource {
  title: string;
  description: string | null;
  source: string;
  url: string;
  published_at: string | null;
  image: string | null;
}

export type NewsStatus = "not_needed" | "fetched" | "cached" | "unavailable";

export interface NewsResult {
  status: NewsStatus;
  articles: NewsSource[];
}

// ------------------------------------------------------------------ does the question need news?

/** Words that ask about current events. */
const NEWS_HINT = new RegExp(
  "\\b(news|headlines?|latest|breaking|today'?s?|tonight|yesterday|this (week|month|year|morning)|" +
    "right now|nowadays|currently|current events?|recent(ly)?|happening|happened|going on|" +
    "updates?|announced?|election results?|who won|final score|ceasefire|20[2-3][0-9])\\b",
  "i",
);

export function needsNews(question: string): boolean {
  return NEWS_HINT.test(question);
}

// ------------------------------------------------------------------ query

const STOP_WORDS = new Set((
  "a an the and or not but if then so of to in on at by for with about from into over under after before " +
  "is are was were be been being do does did done have has had will would can could should may might must " +
  "i me my we our you your he she it its they them their this that these those there here what whats which " +
  "who whom whose when where why how any some all more most much many very just also please tell give show " +
  "explain know think say said says get got let lets me us up out down off again further once " +
  // news / time words: they describe the request, not the topic
  "news headline headlines latest breaking today todays tonight yesterday week month year morning now " +
  "nowadays currently current event events recent recently happening happened going on update updates " +
  "announce announced world new right story stories report reports info information"
).split(/\s+/));

export interface NewsQuery {
  key: string; // cache key
  keywords: string[]; // empty = top headlines
}

/** Keywords from the question (letters/digits in any language). No keywords -> top headlines. */
export function buildQuery(question: string): NewsQuery {
  const words = question
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s'-]/gu, " ")
    .split(/\s+/)
    .map((w) => w.replace(/^['-]+|['-]+$/g, "").replace(/'s$/, ""))
    .filter((w) => w.length >= 2 && !STOP_WORDS.has(w) && !/^(and|or|not)$/i.test(w));
  const keywords = [...new Set(words)].slice(0, MAX_KEYWORDS);
  return keywords.length
    ? { key: `search:${keywords.join(" ")}`, keywords }
    : { key: "top:general", keywords: [] };
}

// ------------------------------------------------------------------ GNews + cache

function toSource(a: Record<string, unknown>): NewsSource | null {
  const title = typeof a.title === "string" ? a.title.trim() : "";
  const url = typeof a.url === "string" ? a.url : "";
  if (!title || !/^https?:\/\//i.test(url)) return null;
  const src = (a.source ?? {}) as Record<string, unknown>;
  const desc = typeof a.description === "string" ? a.description.trim().slice(0, 500) : "";
  return {
    title: title.slice(0, 300),
    description: desc || null,
    source: typeof src.name === "string" && src.name.trim() ? src.name.trim().slice(0, 100) : "Unknown source",
    url,
    published_at: typeof a.publishedAt === "string" ? a.publishedAt : null,
    image: typeof a.image === "string" && /^https?:\/\//i.test(a.image) ? a.image : null,
  };
}

async function callGNews(keywords: string[]): Promise<NewsSource[]> {
  const key = Deno.env.get("GNEWS_API_KEY");
  if (!key) throw new Error("GNEWS_API_KEY is not set");
  const params = new URLSearchParams({ lang: "en", max: String(MAX_ARTICLES), apikey: key });
  let endpoint = `${GNEWS_URL}/top-headlines`;
  if (keywords.length) {
    endpoint = `${GNEWS_URL}/search`;
    params.set("q", keywords.join(" "));
  } else {
    params.set("category", "general");
  }
  const res = await fetch(`${endpoint}?${params}`, { signal: AbortSignal.timeout(FETCH_TIMEOUT_MS) });
  if (!res.ok) {
    await res.body?.cancel();
    throw new Error(`GNews HTTP ${res.status}`); // never includes the key
  }
  const data = await res.json() as { articles?: Record<string, unknown>[] };
  return (data.articles ?? []).map(toSource).filter((a): a is NewsSource => a !== null).slice(0, MAX_ARTICLES);
}

/**
 * Up to 5 articles for [question]. Uses the 30-minute cache first.
 * GNews failure / quota used up -> status "unavailable" (the chat answers without sources).
 * [simulateFailure] is only for the automated tests.
 */
export async function searchNews(question: string, simulateFailure = false): Promise<NewsResult> {
  const query = buildQuery(question);
  const db = admin();

  const { data: hit } = await db
    .from("news_search_cache")
    .select("articles, fetched_at")
    .eq("query_key", query.key)
    .maybeSingle();
  const fresh = hit && Date.now() - new Date(hit.fetched_at).getTime() < CACHE_MINUTES * 60_000;
  if (fresh && Array.isArray(hit.articles) && !simulateFailure) {
    return { status: "cached", articles: hit.articles as NewsSource[] };
  }
  if (simulateFailure) return { status: "unavailable", articles: [] };

  let articles: NewsSource[];
  try {
    articles = await callGNews(query.keywords);
    // Several keywords found nothing: try the two most important ones.
    if (!articles.length && query.keywords.length > 2) articles = await callGNews(query.keywords.slice(0, 2));
  } catch (e) {
    console.warn("News search failed:", e instanceof Error ? e.message : String(e));
    return { status: "unavailable", articles: [] };
  }

  const { error } = await db.from("news_search_cache").upsert(
    { query_key: query.key, articles, fetched_at: new Date().toISOString() },
    { onConflict: "query_key" },
  );
  if (error) console.error("Saving news cache failed:", error.message);
  return { status: "fetched", articles };
}
