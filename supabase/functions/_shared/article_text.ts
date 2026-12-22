// Full text of a news article, shared by explain-article and chat.
// 1. article_texts table (cache, service role)
// 2. otherwise download the page safely (public hosts only, manual redirects, 8 s, 2 MB),
//    extract the main text with Readability, save it (max 12 000 characters)

import { Readability } from "npm:@mozilla/readability@0.6";
import { parseHTML } from "npm:linkedom@0.18";
import { admin } from "./supabase.ts";
import { parsePublicUrl, resolvesToPublic } from "./safe_url.ts";

const FETCH_TIMEOUT_MS = 8_000;
const MAX_PAGE_BYTES = 2 * 1024 * 1024; // 2 MB
const MAX_REDIRECTS = 3;
export const MAX_ARTICLE_CHARS = 12_000;
export const MIN_FULL_TEXT_CHARS = 400; // less = extraction failed

async function readLimited(res: Response): Promise<string> {
  const reader = res.body?.getReader();
  if (!reader) return "";
  const chunks: Uint8Array[] = [];
  let size = 0;
  while (size < MAX_PAGE_BYTES) {
    const { done, value } = await reader.read();
    if (done) break;
    chunks.push(value);
    size += value.byteLength;
  }
  await reader.cancel().catch(() => {});
  const bytes = new Uint8Array(Math.min(size, MAX_PAGE_BYTES));
  let offset = 0;
  for (const c of chunks) {
    const part = c.subarray(0, Math.min(c.byteLength, bytes.byteLength - offset));
    bytes.set(part, offset);
    offset += part.byteLength;
    if (offset >= bytes.byteLength) break;
  }
  const charset = /charset=([\w-]+)/i.exec(res.headers.get("content-type") ?? "")?.[1] ?? "utf-8";
  try {
    return new TextDecoder(charset).decode(bytes);
  } catch {
    return new TextDecoder("utf-8").decode(bytes);
  }
}

/** Downloads the page (public hosts only, manual redirects) and extracts the main text. "" on failure. */
export async function fetchFullText(startUrl: URL): Promise<string> {
  const signal = AbortSignal.timeout(FETCH_TIMEOUT_MS);
  let url = startUrl;
  try {
    for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
      if (!(await resolvesToPublic(url))) return "";
      const res = await fetch(url, {
        redirect: "manual",
        signal,
        headers: {
          "User-Agent": "Mozilla/5.0 (compatible; ClarioBot/1.0; +news explanation)",
          "Accept": "text/html,application/xhtml+xml",
        },
      });
      if (res.status >= 300 && res.status < 400) {
        await res.body?.cancel();
        const next = parsePublicUrl(new URL(res.headers.get("location") ?? "", url).toString());
        if (!next) return "";
        url = next;
        continue;
      }
      if (!res.ok || !(res.headers.get("content-type") ?? "").includes("html")) {
        await res.body?.cancel();
        return "";
      }
      const html = await readLimited(res);
      const { document } = parseHTML(html);
      const article = new Readability(document as unknown as Document).parse();
      return (article?.textContent ?? "").replace(/\s+/g, " ").trim().slice(0, MAX_ARTICLE_CHARS);
    }
  } catch (e) {
    console.info(`Could not read article page: ${e instanceof Error ? e.name : "error"}`);
  }
  return "";
}

/**
 * The article's full text: from article_texts, or downloaded + saved.
 * Returns "" when the page could not be read (too short / blocked / not HTML).
 */
export async function getArticleText(url: URL): Promise<string> {
  const key = url.toString();
  const db = admin();
  const { data: hit } = await db.from("article_texts").select("text").eq("article_url", key).maybeSingle();
  if (hit && typeof hit.text === "string" && hit.text.length >= MIN_FULL_TEXT_CHARS) return hit.text;

  const text = await fetchFullText(url);
  if (text.length < MIN_FULL_TEXT_CHARS) return "";
  const { error } = await db.from("article_texts").upsert(
    { article_url: key, text, fetched_at: new Date().toISOString() },
    { onConflict: "article_url" },
  );
  if (error) console.error("Saving article text failed:", error.message);
  return text;
}
