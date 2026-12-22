// deno_bench.ts - Step 10b-1: cold start, memory and speed of model.ts in Deno (the Edge runtime),
// plus a parity check on the live articles.
//   deno run --allow-read deno_bench.ts <parity_dir> [tables_dir]
import { CategoryModel, ClickbaitModel, FakeNewsModel } from "../../supabase/functions/ml-proto/model.ts";

const PAR = Deno.args[0];
const TAB = Deno.args[1] ?? "out";

async function gunzip(path: string): Promise<Uint8Array> {
  const file = await Deno.open(path);
  const plain = file.readable.pipeThrough(new DecompressionStream("gzip"));
  return new Uint8Array(await new Response(plain).arrayBuffer());
}

const mem0 = Deno.memoryUsage();
const load: Record<string, number> = {};
const t0 = performance.now();
const fake = await (async () => { const t = performance.now(); const m = new FakeNewsModel(await gunzip(`${TAB}/fake_news.bin.gz`)); load.fake_news = performance.now() - t; return m; })();
const cb = await (async () => { const t = performance.now(); const m = new ClickbaitModel(await gunzip(`${TAB}/clickbait.bin.gz`)); load.clickbait = performance.now() - t; return m; })();
const cat = await (async () => { const t = performance.now(); const m = new CategoryModel(await gunzip(`${TAB}/category.bin.gz`)); load.category = performance.now() - t; return m; })();
const total = performance.now() - t0;
const mem = Deno.memoryUsage();

const rows = (f: string) => Deno.readTextFileSync(`${PAR}/${f}`).trim().split("\n").map((l) => JSON.parse(l));
const live = rows("fake_news_live.jsonl"), titles = rows("clickbait_live.jsonl"), cats = rows("category_live.jsonl");

// first prediction after load (includes JIT warm-up), then steady state
let t = performance.now();
fake.predict(live[0].text); cb.predict(titles[0].text); cat.predict(live[0].text);
const first = performance.now() - t;

let maxDiff = 0;
for (let i = 0; i < live.length; i++) {
  maxDiff = Math.max(maxDiff, Math.abs(fake.probability(live[i].text) - live[i].p),
    Math.abs(cb.probability(titles[i].text) - titles[i].p),
    ...cat.probabilities(cats[i].text).map((p, j) => Math.abs(p - cats[i].p[j])));
}
let best = Infinity;
for (let r = 0; r < 20; r++) {
  t = performance.now();
  for (let i = 0; i < 10; i++) { fake.predict(live[i].text); cb.predict(titles[i].text); cat.predict(live[i].text); }
  best = Math.min(best, performance.now() - t);
}
const r1 = (x: number) => Math.round(x * 10) / 10;
console.log(JSON.stringify({
  deno: Deno.version.deno,
  cold_load_ms: { fake_news: r1(load.fake_news), clickbait: r1(load.clickbait), category: r1(load.category), all: r1(total) },
  memory_mb: { heap_before: r1(mem0.heapUsed / 1e6), heap_after: r1(mem.heapUsed / 1e6), rss_after: r1(mem.rss / 1e6) },
  first_prediction_all_3_ms: r1(first),
  batch_10_articles_all_3_ms: r1(best),
  live_max_prob_diff_vs_python: maxDiff,
}, null, 1));
