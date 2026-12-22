// explain-article: AI explanation of a news article at 3 reading levels.
// Replaces FastAPI POST /explain with the SAME response shape:
//   { level, summary, key_points[], hard_words[{word, meaning}], why_it_matters, based_on, cached }
//   + optional (Step 8): tldr, prompt_version, quality ("ok" | "flagged"); impact (prompt v4)
//
// 1. Logged-in user only (401 otherwise).
// 2. Shared cache in article_explanations (url + level) -> cached: true, not counted.
// 3. Daily limit (EXPLAIN_DAILY_LIMIT) -> 429.
// 4. Article text: article_texts cache, or the page (Readability, 8 s, 2 MB) -> saved; else title/description/content.
// 5. Gemini (Flash-Lite, then Flash), strict JSON, validated.
// 6. Quality checks (numbers in the source, length +-25 %): one stricter retry, else saved with quality "flagged".
// 7. Saved with the service role (prompt_version), answer returned.
// 8. In the background (EdgeRuntime.waitUntil): the OTHER two levels are generated from the same
//    article text and cached, one after the other. They cost ONE use together; refunded if both fail.
//    Errors never reach the user.

import { HttpError, json, optionalText, requireText, serve } from "../_shared/http.ts";
import { admin, requireUser } from "../_shared/supabase.ts";
import { consume, refund } from "../_shared/usage.ts";
import { generate } from "../_shared/gemini.ts";
import { parsePublicUrl } from "../_shared/safe_url.ts";
import { getArticleText, MIN_FULL_TEXT_CHARS } from "../_shared/article_text.ts";
import {
  type BasedOn,
  buildPrompt,
  checkQuality,
  type ExplanationText,
  type Level,
  LEVELS,
  LIMITED_SENTENCE,
  PROMPT_VERSION,
  type QualityReport,
  normalizeImpact,
  RESPONSE_SCHEMA,
} from "../_shared/explain_prompts.ts";

// ------------------------------------------------------------------ settings
const EXPLAIN_DAILY_LIMIT = 60;
const TOTAL_BUDGET_MS = 110_000; // stay well under the Edge Function time limit

const BACKGROUND_BUDGET_MS = 120_000;

/** Supabase Edge Runtime: keeps the worker alive for background work after the response. */
declare const EdgeRuntime: { waitUntil(p: Promise<unknown>): void } | undefined;

// ------------------------------------------------------------------ types
interface Explanation extends ExplanationText {
  based_on: BasedOn;
}

interface Generated {
  payload: Explanation;
  model: string;
  quality: "ok" | "flagged";
  report: QualityReport;
  attempts: number;
}

// ------------------------------------------------------------------ validation of the AI answer
function str(v: unknown, max: number): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}

function firstSentence(s: string): string {
  return (/^.*?[.!?](\s|$)/s.exec(s)?.[0] ?? s).trim().slice(0, 300);
}

function validateAnswer(text: string, basedOn: BasedOn): Explanation | null {
  let o: Record<string, unknown>;
  try {
    o = JSON.parse(text);
  } catch {
    return null;
  }
  if (typeof o !== "object" || o === null) return null;
  let summary = str(o.summary, 8000);
  const why = str(o.why_it_matters, 2000);
  if (!summary || !Array.isArray(o.key_points) || !Array.isArray(o.hard_words)) return null;
  // The app must always say when only a preview was available.
  if (basedOn === "summary" && !summary.toLowerCase().includes("details are limited")) {
    summary = `${summary} ${LIMITED_SENTENCE}`;
  }
  const tldr = str(o.tldr, 400) || firstSentence(summary);
  const key_points = o.key_points.map((p) => str(p, 600)).filter(Boolean).slice(0, 10);
  const hard_words = o.hard_words
    .filter((w): w is Record<string, unknown> => typeof w === "object" && w !== null)
    .map((w) => ({ word: str(w.word, 100), meaning: str(w.meaning, 400) }))
    .filter((w) => w.word && w.meaning)
    .slice(0, 10);
  const impact = normalizeImpact(o.impact);
  return { tldr, summary, key_points, hard_words, why_it_matters: why, impact, based_on: basedOn };
}

function isCachedPayload(p: unknown): p is Explanation {
  const o = p as Explanation;
  return !!o && typeof o.summary === "string" && Array.isArray(o.key_points) &&
    Array.isArray(o.hard_words) && typeof o.why_it_matters === "string";
}

// ------------------------------------------------------------------ generation with quality checks
async function askGemini(level: Level, text: string, basedOn: BasedOn, issues: string[], deadline: number) {
  const ai = await generate({
    contents: [{ role: "user", parts: [{ text: buildPrompt(level, text, basedOn, issues) }] }],
    generationConfig: { temperature: 0.3, responseMimeType: "application/json", responseSchema: RESPONSE_SCHEMA },
  }, deadline);
  const payload = validateAnswer(ai.text, basedOn);
  return payload ? { payload, model: ai.model } : null;
}

/** One level: generate, check, retry once with a stricter prompt; keep the better answer. */
async function generateChecked(level: Level, text: string, basedOn: BasedOn, deadline: number): Promise<Generated> {
  const first = await askGemini(level, text, basedOn, [], deadline);
  if (!first) throw new HttpError(502, "The AI could not explain this article. Please try another one.");
  let best: Generated = {
    ...first,
    report: checkQuality(first.payload, text, level, basedOn),
    quality: "ok",
    attempts: 1,
  };
  if (!best.report.ok) {
    try {
      const second = await askGemini(level, text, basedOn, best.report.retryIssues, deadline);
      if (second) {
        const report = checkQuality(second.payload, text, level, basedOn);
        if (report.codes.length <= best.report.codes.length) best = { ...second, report, quality: "ok", attempts: 2 };
        else best = { ...best, attempts: 2 };
      }
    } catch (e) {
      // The retry failed (busy / timeout): keep the first answer, flagged.
      console.warn(`explain retry failed: ${e instanceof Error ? e.message : "error"}`);
      best = { ...best, attempts: 2 };
    }
  }
  best.quality = best.report.ok ? "ok" : "flagged";
  return best;
}

/** Quality log line: codes and counts only, never article text or numbers from it. */
function logQuality(level: Level, basedOn: BasedOn, g: Generated, background: boolean) {
  console.log(JSON.stringify({
    event: "explain_quality",
    prompt_version: PROMPT_VERSION,
    level,
    based_on: basedOn,
    background,
    attempts: g.attempts,
    quality: g.quality,
    issues: g.report.codes,
    unknown_numbers: g.report.unknownNumbers,
    summary_words: g.report.summaryWords,
    tldr_words: g.report.tldrWords,
    model: g.model,
  }));
}

async function save(articleUrl: string, level: Level, g: Generated) {
  const { error } = await admin().from("article_explanations").upsert({
    article_url: articleUrl,
    level,
    payload: g.payload,
    model: g.model,
    prompt_version: PROMPT_VERSION,
    quality: g.quality,
    quality_issues: g.report.codes,
  }, { onConflict: "article_url,level" });
  if (error) {
    console.error("Saving explanation failed:", error.message);
    return false;
  }
  return true;
}

/** The levels that have no up-to-date cached explanation yet. */
async function missingLevels(articleUrl: string, except: Level): Promise<Level[]> {
  const { data, error } = await admin()
    .from("article_explanations")
    .select("level, prompt_version")
    .eq("article_url", articleUrl);
  if (error) throw new Error(`reading cache failed: ${error.message}`);
  const done = new Set((data ?? []).filter((r) => r.prompt_version === PROMPT_VERSION).map((r) => r.level));
  return LEVELS.filter((l) => l !== except && !done.has(l));
}

/** Background: generate + cache the other levels. One use for all of them; never throws. */
async function generateOtherLevels(userId: string, articleUrl: string, level: Level, text: string, basedOn: BasedOn) {
  const deadline = Date.now() + BACKGROUND_BUDGET_MS;
  let charged = false;
  try {
    const todo = await missingLevels(articleUrl, level);
    if (!todo.length) return;
    if (!(await consume(userId, "explain", EXPLAIN_DAILY_LIMIT))) {
      console.log(JSON.stringify({ event: "explain_background", skipped: "daily_limit" }));
      return;
    }
    charged = true;
    const makeOne = async (l: Level) => {
      const g = await generateChecked(l, text, basedOn, deadline);
      logQuality(l, basedOn, g, true);
      if (!(await save(articleUrl, l, g))) throw new Error("save failed");
    };
    // One level after the other (not in parallel) to keep the load on Gemini low.
    // The level next to the one the user opened comes first: it is the most likely next pick.
    const order = [...todo].sort((a, b) =>
      Math.abs(LEVELS.indexOf(a) - LEVELS.indexOf(level)) - Math.abs(LEVELS.indexOf(b) - LEVELS.indexOf(level))
    );
    let failed: Level[] = [];
    for (const l of order) await makeOne(l).catch(() => failed.push(l));
    // Gemini is sometimes briefly overloaded (503 / timeout): one more pass, one level at a time.
    if (failed.length && deadline - Date.now() > 30_000) {
      await new Promise((r) => setTimeout(r, 3_000));
      const again: Level[] = [];
      for (const l of failed) await makeOne(l).catch(() => again.push(l));
      failed = again;
    }
    const saved = todo.length - failed.length;
    console.log(JSON.stringify({ event: "explain_background", levels: todo.length, saved }));
    if (saved === 0) {
      charged = false;
      await refund(userId, "explain");
    }
  } catch (e) {
    console.warn(`explain background failed: ${e instanceof Error ? e.message : "error"}`);
    if (charged) await refund(userId, "explain");
  }
}

// ------------------------------------------------------------------ handler
serve(async (req, body) => {
  const started = Date.now();
  const user = await requireUser(req);

  // ---- validate input
  const rawUrl = requireText(body.url, "url", 8, 2000);
  const url = parsePublicUrl(rawUrl);
  if (!url) throw new HttpError(400, "url must be a public http:// or https:// address.");
  const articleUrl = url.toString();
  const title = requireText(body.title, "title", 3, 500);
  if (!/\p{L}/u.test(title)) throw new HttpError(400, "title must contain letters, not only symbols or numbers.");
  const description = optionalText(body.description, "description", 3000);
  const content = optionalText(body.content, "content", 10000);
  const levelInput = body.level ?? "beginner";
  if (typeof levelInput !== "string" || !(LEVELS as readonly string[]).includes(levelInput)) {
    throw new HttpError(400, "level must be beginner, intermediate or expert.");
  }
  const level = levelInput as Level;

  // ---- shared cache (does not count against the limit). Older prompt versions are regenerated.
  const db = admin();
  const { data: hit } = await db
    .from("article_explanations")
    .select("payload, prompt_version, quality")
    .eq("article_url", articleUrl)
    .eq("level", level)
    .maybeSingle();
  if (hit && hit.prompt_version === PROMPT_VERSION && isCachedPayload(hit.payload)) {
    return json({ level, ...hit.payload, cached: true, prompt_version: PROMPT_VERSION, quality: hit.quality ?? "ok" });
  }

  // ---- daily limit
  if (!(await consume(user.id, "explain", EXPLAIN_DAILY_LIMIT))) {
    throw new HttpError(
      429,
      `You've reached today's limit of ${EXPLAIN_DAILY_LIMIT} AI explanations. Try again tomorrow.`,
    );
  }

  let generated: Generated;
  let text: string;
  let basedOn: BasedOn;
  try {
    // ---- article text
    const full = await getArticleText(url); // cached in article_texts (also used by chat)
    if (full.length >= MIN_FULL_TEXT_CHARS) {
      text = `Title: ${title}\n\n${full}`;
      basedOn = "full_article";
    } else {
      text = [
        `Title: ${title}`,
        description ? `Description: ${description}` : "",
        content && content !== description ? `Text preview: ${content}` : "",
      ].filter(Boolean).join("\n");
      basedOn = "summary";
    }

    // ---- Gemini + quality checks
    generated = await generateChecked(level, text, basedOn, started + TOTAL_BUDGET_MS);
    logQuality(level, basedOn, generated, false);
    await save(articleUrl, level, generated);
  } catch (e) {
    await refund(user.id, "explain"); // the user did not get an explanation
    throw e;
  }

  // ---- the other two levels, after the answer (same article text, no new download)
  const background = generateOtherLevels(user.id, articleUrl, level, text, basedOn);
  if (typeof EdgeRuntime !== "undefined" && EdgeRuntime?.waitUntil) EdgeRuntime.waitUntil(background);

  return json({
    level,
    ...generated.payload,
    cached: false,
    prompt_version: PROMPT_VERSION,
    quality: generated.quality,
  });
});
