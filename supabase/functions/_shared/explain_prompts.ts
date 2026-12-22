// Prompts + automatic quality checks for explain-article.
// The prompt texts live in explain_prompts.json, which the FastAPI /explain fallback reads too
// (backend/app/services/explain_service.py builds the prompt the same way).

import PROMPTS from "./explain_prompts.json" with { type: "json" };

export const LEVELS = ["beginner", "intermediate", "expert"] as const;
export type Level = typeof LEVELS[number];
export type BasedOn = "full_article" | "summary";

/** Bump (in the JSON) when the prompts change: older cached explanations are regenerated. */
export const PROMPT_VERSION: number = PROMPTS.version;
export const LIMITED_SENTENCE: string = PROMPTS.limited_sentence;
export const IMPACT_AREAS: string[] = PROMPTS.impact_areas; // political, economic, social, environmental
export const NO_IMPACT: string = PROMPTS.no_impact_sentence;
export type Impact = Record<string, string>;

/** Possible impact per area; a missing or empty area gets the "no clear impact" sentence. */
export function normalizeImpact(raw: unknown): Impact {
  const o = (typeof raw === "object" && raw !== null ? raw : {}) as Record<string, unknown>;
  return Object.fromEntries(IMPACT_AREAS.map((a) => {
    const v = typeof o[a] === "string" ? (o[a] as string).trim().slice(0, 600) : "";
    return [a, v || NO_IMPACT];
  }));
}

export interface Targets {
  tldr_max_words: number;
  summary_min_words: number;
  summary_max_words: number;
}

export function targetsFor(level: Level): Targets {
  return PROMPTS.levels[level].targets;
}

/** Allowed difference from the target length (+-25 %). */
export const LENGTH_TOLERANCE = 0.25;

export const RESPONSE_SCHEMA = {
  type: "OBJECT",
  properties: {
    tldr: { type: "STRING" },
    summary: { type: "STRING" },
    key_points: { type: "ARRAY", items: { type: "STRING" } },
    hard_words: {
      type: "ARRAY",
      items: {
        type: "OBJECT",
        properties: { word: { type: "STRING" }, meaning: { type: "STRING" } },
        required: ["word", "meaning"],
      },
    },
    why_it_matters: { type: "STRING" },
    impact: {
      type: "OBJECT",
      properties: Object.fromEntries(PROMPTS.impact_areas.map((a: string) => [a, { type: "STRING" }])),
      required: PROMPTS.impact_areas,
    },
  },
  required: ["tldr", "summary", "key_points", "hard_words", "why_it_matters", "impact"],
};

function fill(template: string, values: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (m, k) => (k in values ? String(values[k]) : m));
}

/** The full prompt. [retryIssues] = problems found in the first answer (stricter second try). */
export function buildPrompt(level: Level, articleText: string, basedOn: BasedOn, retryIssues: string[] = []): string {
  const t = targetsFor(level);
  const parts = [
    PROMPTS.common.join("\n"),
    basedOn === "summary" ? PROMPTS.limited.join("\n") : "",
    PROMPTS.levels[level].rules.map((r: string) => fill(r, { ...t })).join("\n"),
    retryIssues.length ? `${PROMPTS.retry_header}\n${retryIssues.join("\n")}` : "",
    `=== ARTICLE START ===\n${articleText}\n=== ARTICLE END ===`,
  ];
  return parts.filter(Boolean).join("\n\n");
}

// ------------------------------------------------------------------ quality checks

export function countWords(s: string): number {
  return s.split(/\s+/).filter((w) => /[\p{L}\p{N}]/u.test(w)).length;
}

const NUMBER_WORDS: Record<string, string> = {
  one: "1", two: "2", three: "3", four: "4", five: "5", six: "6", seven: "7", eight: "8", nine: "9",
  ten: "10", eleven: "11", twelve: "12", thirteen: "13", fourteen: "14", fifteen: "15", sixteen: "16",
  seventeen: "17", eighteen: "18", nineteen: "19", twenty: "20", thirty: "30", forty: "40", fifty: "50",
  hundred: "100", thousand: "1000", first: "1", second: "2", third: "3", fourth: "4", fifth: "5",
  half: "50", dozen: "12",
};

/** Numbers written with digits, normalised ("1,200" -> "1200", "3.50" -> "3.5"). */
export function numbersIn(s: string): string[] {
  return [...s.matchAll(/\d+(?:[.,]\d+)*/g)].map((m) => {
    let n = m[0].replace(/,(?=\d{3}\b)/g, "");
    if (n.includes(".")) n = n.replace(/0+$/, "").replace(/\.$/, "");
    return n;
  });
}

/** Every number the source contains (digits, also split parts, plus simple number words). */
function sourceNumbers(source: string): Set<string> {
  const set = new Set<string>();
  for (const n of numbersIn(source)) {
    set.add(n);
    for (const part of n.split(/[.,]/)) set.add(part.replace(/^0+(?=\d)/, ""));
  }
  for (const w of source.toLowerCase().match(/\p{L}+/gu) ?? []) {
    if (NUMBER_WORDS[w]) set.add(NUMBER_WORDS[w]);
  }
  return set;
}

export interface ExplanationText {
  tldr: string;
  summary: string;
  key_points: string[];
  hard_words: { word: string; meaning: string }[];
  why_it_matters: string;
  impact?: Impact;
}

export interface QualityReport {
  ok: boolean;
  /** Short codes, safe to log: numbers, summary_short, summary_long, tldr_long. */
  codes: string[];
  /** Human sentences for the stricter retry prompt (may contain article numbers - never log). */
  retryIssues: string[];
  unknownNumbers: number;
  summaryWords: number;
  tldrWords: number;
}

/** Numbers must appear in the source; summary / tldr length within +-25 % of the level's target. */
export function checkQuality(e: ExplanationText, source: string, level: Level, basedOn: BasedOn): QualityReport {
  const t = targetsFor(level);
  const known = sourceNumbers(source);
  const output = [e.tldr, e.summary, ...e.key_points, e.why_it_matters, ...e.hard_words.map((w) => w.meaning),
    ...Object.values(e.impact ?? {})]
    .join("\n").replace(LIMITED_SENTENCE, "");
  const unknown = [...new Set(numbersIn(output))].filter((n) => !known.has(n) && !known.has(n.replace(/^0+(?=\d)/, "")));

  const summaryWords = countWords(e.summary);
  const tldrWords = countWords(e.tldr);
  const min = Math.floor(t.summary_min_words * (1 - LENGTH_TOLERANCE));
  const max = Math.ceil(t.summary_max_words * (1 + LENGTH_TOLERANCE));
  const tldrMax = Math.ceil(t.tldr_max_words * (1 + LENGTH_TOLERANCE));

  const codes: string[] = [];
  const retryIssues: string[] = [];
  if (unknown.length) {
    codes.push("numbers");
    retryIssues.push(fill(PROMPTS.issue_numbers, { numbers: unknown.slice(0, 10).join(", ") }));
  }
  // A short preview cannot fill the minimum length, so only the maximum is checked then.
  if (basedOn === "full_article" && summaryWords < min) {
    codes.push("summary_short");
    retryIssues.push(fill(PROMPTS.issue_summary_short, { words: summaryWords, min: t.summary_min_words }));
  }
  if (summaryWords > max) {
    codes.push("summary_long");
    retryIssues.push(fill(PROMPTS.issue_summary_long, { words: summaryWords, max: t.summary_max_words }));
  }
  if (!tldrWords || tldrWords > tldrMax) {
    codes.push("tldr_long");
    retryIssues.push(fill(PROMPTS.issue_tldr_long, { words: tldrWords, max: t.tldr_max_words }));
  }
  return { ok: codes.length === 0, codes, retryIssues, unknownNumbers: unknown.length, summaryWords, tldrWords };
}
