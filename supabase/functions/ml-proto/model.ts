/**
 * model.ts - Step 10b-1 PROTOTYPE: the 3 linear Clario models as lookup tables (no Python).
 *
 * Every model is "TF-IDF / averaged Word2Vec features -> linear score -> sigmoid calibration".
 * ml/edge_export/export_tables.py writes the weights as tables; this file re-implements the Python
 * preprocessing exactly (Python regex / str.split() / str.lower() semantics) and computes
 * the same probabilities. Pure TypeScript: runs in Supabase Edge Functions (Deno) and in Node.
 */

// ------------------------------------------------------------------ Python text semantics
/** Characters Python's str.split() and regex \s treat as whitespace (str.isspace()). */
const WS = "\\t\\n\\v\\f\\r\\x1c-\\x1f \\x85\\xa0\\u1680\\u2000-\\u200a\\u2028\\u2029\\u202f\\u205f\\u3000";
/** Python's regex \w for str: str.isalnum() or "_". */
const W = "\\p{L}\\p{N}_";
const SPLIT_RE = new RegExp(`[${WS}]+`, "u");

/** Python str.split() without arguments. */
export function pySplit(s: string): string[] {
  return s.split(SPLIT_RE).filter((x) => x.length > 0);
}

const URL_RE = new RegExp(`https?://[^${WS}]+|www\\.[^${WS}]+`, "gu");
const HTML_RE = /<[^>]+>/gu;

function sigmoid(x: number): number {
  return 1 / (1 + Math.exp(-x));
}

/** sklearn _SigmoidCalibration.predict: expit(-(a * f + b)). */
function calibrate(score: number, a: number, b: number): number {
  return sigmoid(-(a * score + b));
}

/** sklearn _char_wb_ngrams (code-point based, like Python slicing). */
function charWbNgrams(text: string, minN: number, maxN: number, out: string[]): void {
  for (const word of pySplit(text)) {
    const w = Array.from(" " + word + " ");
    const len = w.length;
    for (let n = minN; n <= maxN; n++) {
      let offset = 0;
      out.push(w.slice(offset, offset + n).join(""));
      while (offset + n < len) {
        offset += 1;
        out.push(w.slice(offset, offset + n).join(""));
      }
      if (offset === 0) break; // short word: counted once
    }
  }
}

/** sklearn _word_ngrams: unigrams, then "a b" bigrams. */
function wordNgrams(tokens: string[], minN: number, maxN: number, out: string[]): void {
  if (minN === 1) out.push(...tokens);
  const start = Math.max(minN, 2);
  for (let n = start; n <= Math.min(maxN, tokens.length); n++) {
    for (let i = 0; i + n <= tokens.length; i++) out.push(tokens.slice(i, i + n).join(" "));
  }
}

// ------------------------------------------------------------------ binary tables
type Blob = { name: string; kind: "str" | "f32"; offset: number; bytes: number; count: number };
type Parsed = { meta: Record<string, any>; str: Map<string, string[]>; f32: Map<string, Float32Array> };

function parse(buf: Uint8Array): Parsed {
  const magic = new TextDecoder().decode(buf.subarray(0, 4));
  if (magic !== "CLML") throw new Error("not a Clario model file");
  const view = new DataView(buf.buffer, buf.byteOffset, buf.byteLength);
  const hlen = view.getUint32(4, true);
  const header = JSON.parse(new TextDecoder().decode(buf.subarray(8, 8 + hlen)));
  const base = 8 + hlen;
  const str = new Map<string, string[]>();
  const f32 = new Map<string, Float32Array>();
  for (const b of header.blobs as Blob[]) {
    const bytes = buf.subarray(base + b.offset, base + b.offset + b.bytes);
    if (b.kind === "str") {
      str.set(b.name, b.count === 0 ? [] : new TextDecoder().decode(bytes).split("\n"));
    } else {
      // copy if the buffer is not 4-byte aligned (Float32Array needs alignment)
      const aligned = (bytes.byteOffset & 3) === 0 ? bytes : bytes.slice();
      f32.set(b.name, new Float32Array(aligned.buffer, aligned.byteOffset, b.count));
    }
  }
  return { meta: header.meta, str, f32 };
}

/** One TF-IDF block (sublinear tf, smooth idf, l2 norm) with K weights per term. */
class TfidfBlock {
  index = new Map<string, number>();
  idf: Float32Array;
  w: Float32Array;
  K: number;

  constructor(terms: string[], idf: Float32Array, w: Float32Array, K: number) {
    terms.forEach((t, i) => this.index.set(t, i));
    this.idf = idf;
    this.w = w;
    this.K = K;
  }

  /** Adds this block's contribution (normalized tf-idf . weights) to scores. */
  addScores(features: string[], scores: Float64Array): void {
    const counts = new Map<number, number>();
    for (const f of features) {
      const i = this.index.get(f);
      if (i !== undefined) counts.set(i, (counts.get(i) ?? 0) + 1);
    }
    let norm = 0;
    const vals: [number, number][] = [];
    for (const [i, c] of counts) {
      const v = (1 + Math.log(c)) * this.idf[i];
      vals.push([i, v]);
      norm += v * v;
    }
    if (norm === 0) return;
    norm = Math.sqrt(norm);
    for (const [i, v] of vals) {
      const x = v / norm;
      for (let k = 0; k < this.K; k++) scores[k] += x * this.w[i * this.K + k];
    }
  }
}

function block(p: Parsed, prefix: string, K: number): TfidfBlock {
  return new TfidfBlock(p.str.get(`${prefix}.terms`)!, p.f32.get(`${prefix}.idf`)!, p.f32.get(`${prefix}.w`)!, K);
}

// ------------------------------------------------------------------ fake news (SVM + LR)
const DATELINE_RE = /\((reuters|ap|afp)\)/giu;
const ALLCAPS_RE = new RegExp(`(?<![${W}])[A-Z]{3,}(?![${W}])`, "gu");
const ALPHA_RUN_RE = /[a-z]+/g;

export type FakeResult = { label: "Real" | "Fake" | "Uncertain"; confidence: number; leaning: "Real" | "Fake" };

export class FakeNewsModel {
  meta: Record<string, any>;
  word: TfidfBlock;
  char: TfidfBlock;
  w2v = new Map<string, number>();
  w2vScores: Float32Array;
  stop: Set<string>;
  lemma = new Map<string, string>();

  constructor(buf: Uint8Array) {
    const p = parse(buf);
    this.meta = p.meta;
    const K = p.meta.K;
    this.word = block(p, "word", K);
    this.char = block(p, "char", K);
    p.str.get("w2v.words")!.forEach((w, i) => this.w2v.set(w, i));
    this.w2vScores = p.f32.get("w2v.scores")!;
    this.stop = new Set(p.str.get("stopwords")!);
    const to = p.str.get("lemma.to")!;
    p.str.get("lemma.from")!.forEach((f, i) => this.lemma.set(f, to[i]));
  }

  /** preprocess.py: URLs / HTML / datelines removed, before the other steps. */
  private strip(text: string): string {
    return String(text).replace(URL_RE, " ").replace(HTML_RE, " ").replace(DATELINE_RE, " ");
  }

  /** preprocess.clean_tokens: style tokens first, then lemmatized words. */
  tokens(text: string): string[] {
    const t = this.strip(text);
    const max = this.meta.max_style;
    const out: string[] = [];
    const count = (re: RegExp) => (t.match(re) ?? []).length;
    const push = (tok: string, n: number) => {
      for (let i = 0; i < Math.min(n, max); i++) out.push(tok);
    };
    push("exclmark", t.split("!").length - 1);
    push("qmark", t.split("?").length - 1);
    push("allcapsword", count(ALLCAPS_RE));
    // [^a-z\s] -> " " then split()  ==  every run of a-z letters
    for (const w of t.toLowerCase().match(ALPHA_RUN_RE) ?? []) {
      if (w.length >= 2 && !this.stop.has(w)) out.push(this.lemma.get(w) ?? w);
    }
    return out;
  }

  /** preprocess.light_clean + first MAX_CHARS code points (features._raw). */
  private raw(text: string): string {
    return Array.from(pySplit(this.strip(text)).join(" ")).slice(0, this.meta.max_chars).join("");
  }

  /** The 4 raw linear scores: [LR, SVM fold 0, 1, 2]. */
  scores(text: string): Float64Array {
    const m = this.meta;
    const s = Float64Array.from(m.intercepts as number[]);
    const toks = this.tokens(text);
    const words: string[] = [];
    wordNgrams(toks, m.word_ngram[0], m.word_ngram[1], words);
    this.word.addScores(words, s);
    const chars: string[] = [];
    charWbNgrams(this.raw(text), m.char_ngram[0], m.char_ngram[1], chars);
    this.char.addScores(chars, s);
    // standardized averaged Word2Vec: mean(word score) - const (zero vector if no known word)
    const sum = new Float64Array(m.K);
    let n = 0;
    for (const t of toks) {
      const i = this.w2v.get(t);
      if (i === undefined) continue;
      n++;
      for (let k = 0; k < m.K; k++) sum[k] += this.w2vScores[i * m.K + k];
    }
    for (let k = 0; k < m.K; k++) s[k] += (n ? sum[k] / n : 0) - m.w2v_const[k];
    return s;
  }

  /** Fake probability = mean(LR probability, calibrated SVM probability). */
  probability(text: string): number {
    const m = this.meta;
    const s = this.scores(text);
    const pLr = sigmoid(s[m.lr_index]);
    const svm = m.svm_indices as number[];
    const pSvm = svm.reduce((acc: number, k: number, j: number) => acc + calibrate(s[k], m.sigmoid_a[j], m.sigmoid_b[j]), 0) / svm.length;
    return (pLr + pSvm) / 2;
  }

  /** K4: confidence below 0.65 -> "Uncertain" (leaning keeps the Real/Fake side). */
  predict(text: string): FakeResult {
    const p = this.probability(text);
    const leaning = p >= this.meta.threshold ? "Fake" : "Real";
    const confidence = leaning === "Fake" ? p : 1 - p;
    const label = confidence < this.meta.uncertain_below ? "Uncertain" : leaning;
    return { label, confidence: Math.round(confidence * 1e4) / 1e4, leaning };
  }
}

// ------------------------------------------------------------------ clickbait (headline only)
const WORD_RUN_RE = new RegExp(`[${W}]+`, "gu");

export class ClickbaitModel {
  meta: Record<string, any>;
  word: TfidfBlock;
  char: TfidfBlock;

  constructor(buf: Uint8Array) {
    const p = parse(buf);
    this.meta = p.meta;
    this.word = block(p, "word", p.meta.K);
    this.char = block(p, "char", p.meta.K);
  }

  /** clickbait_text.clean_headline */
  static clean(text: string): string {
    const t = String(text).replace(URL_RE, " ").replace(HTML_RE, " ")
      .replaceAll("â€™", "'").replaceAll("â€˜", "'")
      .replaceAll("â€œ", '"').replaceAll("â€\u009d", '"'); // exactly as in Python (U+009D)
    return pySplit(t.toLowerCase()).join(" ");
  }

  probability(text: string): number {
    const m = this.meta;
    const clean = ClickbaitModel.clean(text);
    const s = Float64Array.from(m.intercepts as number[]);
    const words: string[] = [];
    wordNgrams(clean.match(WORD_RUN_RE) ?? [], m.word_ngram[0], m.word_ngram[1], words);
    this.word.addScores(words, s);
    const chars: string[] = [];
    charWbNgrams(clean, m.char_ngram[0], m.char_ngram[1], chars);
    this.char.addScores(chars, s);
    let p = 0;
    for (let k = 0; k < m.K; k++) p += calibrate(s[k], m.sigmoid_a[k], m.sigmoid_b[k]);
    return p / m.K;
  }

  predict(text: string): { label: "Clickbait" | "Not Clickbait"; confidence: number } {
    const p = this.probability(text);
    const label = p >= this.meta.threshold ? "Clickbait" : "Not Clickbait";
    return { label, confidence: Math.round((label === "Clickbait" ? p : 1 - p) * 1e4) / 1e4 };
  }
}

// ------------------------------------------------------------------ category (10 classes)
const AGENCY_RE = new RegExp(
  `\\(?(?<![${W}])(reuters|ap|afp|canadian press|spacedaily|space\\.com)(?![${W}])\\)?[${WS}]*-`, "giu");
const AGENCY_PAREN_RE = /\((reuters|ap|afp)\)/giu;
const ENTITY_RE = new RegExp(`&[${W}]+;|#\\p{Nd}+;`, "gu");
const TOKEN2_RE = new RegExp(`[${W}]{2,}`, "gu");

export type CategoryResult = {
  category: string;
  confidence: number;
  low_confidence: boolean;
  top3: { category: string; confidence: number }[];
};

export class CategoryModel {
  meta: Record<string, any>;
  word: TfidfBlock;
  stop: Set<string>;

  constructor(buf: Uint8Array) {
    const p = parse(buf);
    this.meta = p.meta;
    this.word = block(p, "word", p.meta.K);
    this.stop = new Set(p.str.get("stopwords")!);
  }

  /** category_text.clean_text */
  static clean(text: string): string {
    const t = String(text).replace(URL_RE, " ").replace(HTML_RE, " ").replace(AGENCY_RE, " ")
      .replace(AGENCY_PAREN_RE, " ").replaceAll("\\", " ").replace(ENTITY_RE, " ");
    return pySplit(t.toLowerCase()).join(" ");
  }

  /** Calibrated probabilities in meta.classes order (normalized per fold, then averaged). */
  probabilities(text: string): number[] {
    const m = this.meta;
    const C = m.classes.length;
    const s = Float64Array.from(m.intercepts as number[]);
    const toks = (CategoryModel.clean(text).match(TOKEN2_RE) ?? []).filter((t) => !this.stop.has(t));
    const words: string[] = [];
    wordNgrams(toks, m.word_ngram[0], m.word_ngram[1], words);
    this.word.addScores(words, s);
    const mean = new Array(C).fill(0);
    for (let f = 0; f < m.folds; f++) {
      const p = new Array(C);
      let sum = 0;
      for (let c = 0; c < C; c++) {
        const k = f * C + c;
        p[c] = calibrate(s[k], m.sigmoid_a[k], m.sigmoid_b[k]);
        sum += p[c];
      }
      for (let c = 0; c < C; c++) mean[c] += (sum !== 0 ? p[c] / sum : 1 / C) / m.folds;
    }
    return mean;
  }

  /** Same shape as the FastAPI /category response ("general" below 0.35). */
  predict(text: string): CategoryResult {
    const probs = this.probabilities(text);
    const ranked = (this.meta.classes as string[]).map((c, i) => ({ category: c, confidence: probs[i] }))
      .sort((a, b) => b.confidence - a.confidence);
    const r4 = (x: number) => Math.round(x * 1e4) / 1e4;
    const low = ranked[0].confidence < this.meta.min_confidence;
    return {
      category: low ? "general" : ranked[0].category,
      confidence: r4(ranked[0].confidence),
      low_confidence: low,
      top3: ranked.slice(0, 3).map((x) => ({ category: x.category, confidence: r4(x.confidence) })),
    };
  }
}
