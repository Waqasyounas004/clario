// parity_test.mjs - Step 10b-1: compare the TypeScript lookup-table models with the Python models.
//   node parity_test.mjs <parity_dir> [tables_dir]
// <parity_dir> comes from make_parity_data.py; tables from export_tables.py (default ./out).
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { gunzipSync, gzipSync } from "node:zlib";
import { performance } from "node:perf_hooks";
import { CategoryModel, ClickbaitModel, FakeNewsModel } from "../../supabase/functions/ml-proto/model.ts";

const PAR = process.argv[2];
const TAB = process.argv[3] ?? new URL("./out/", import.meta.url).pathname.replace(/^\/(\w:)/, "$1");
const rows = (f) => readFileSync(join(PAR, f), "utf8").trim().split("\n").map((l) => JSON.parse(l));
const classes = JSON.parse(readFileSync(join(PAR, "meta.json"), "utf8")).category_classes;

// ---- load (time it like a cold start: gunzip + parse + build lookup maps)
const load = {};
const models = {};
for (const [name, Cls] of [["fake_news", FakeNewsModel], ["clickbait", ClickbaitModel], ["category", CategoryModel]]) {
  const gz = gzipSync(readFileSync(join(TAB, `${name}.bin`)));
  const mem0 = process.memoryUsage();
  const t = performance.now();
  models[name] = new Cls(new Uint8Array(gunzipSync(gz)));
  load[name] = { ms: +(performance.now() - t).toFixed(1) };
}
const mem = process.memoryUsage();
console.log("cold load (gunzip + parse):", JSON.stringify(load), `heap ${(mem.heapUsed / 1e6).toFixed(0)} MB, rss ${(mem.rss / 1e6).toFixed(0)} MB`);

// ---- per model: Python probability vs TypeScript probability
const report = {};
function compare(name, file, pyLabel, tsProb, pyProb, label, conf, gold) {
  const data = rows(file);
  let same = 0, maxDiff = 0, accPy = 0, accTs = 0, labelled = 0, worst = null;
  const t = performance.now();
  for (const r of data) {
    const pt = tsProb(r.text);
    const lp = label(pyProb(r)), lt = label(pt);
    const d = Math.abs(conf(pyProb(r)) - conf(pt));
    if (d > maxDiff) { maxDiff = d; worst = { text: r.text.slice(0, 80), py: pyProb(r), ts: pt }; }
    if (lp === lt) same++;
    if (r.gold !== null) {
      labelled++;
      if (lp === gold(r)) accPy++;
      if (lt === gold(r)) accTs++;
    }
  }
  const ms = (performance.now() - t) / data.length;
  const out = {
    rows: data.length, identical_labels_pct: +(100 * same / data.length).toFixed(3),
    differing_labels: data.length - same, max_confidence_diff: +maxDiff.toExponential(2),
    ms_per_prediction: +ms.toFixed(3),
  };
  if (labelled) Object.assign(out, { acc_python: +(100 * accPy / labelled).toFixed(2), acc_ts: +(100 * accTs / labelled).toFixed(2) });
  report[`${name} ${file.includes("live") ? "live" : "test"}`] = out;
  if (maxDiff > 1e-4) console.log("  worst", name, JSON.stringify(worst));
}

const fake = models.fake_news, cb = models.clickbait, cat = models.category;
const bin = (p) => (p >= 0.5 ? 1 : 0);
const binConf = (p) => (p >= 0.5 ? p : 1 - p);
const argmax = (ps) => ps.indexOf(Math.max(...ps));
for (const set of ["test", "live"]) {
  compare("fake_news", `fake_news_${set}.jsonl`, null, (t) => fake.probability(t), (r) => r.p, bin, binConf, (r) => r.gold);
  compare("clickbait", `clickbait_${set}.jsonl`, null, (t) => cb.probability(t), (r) => r.p, bin, binConf, (r) => r.gold);
  compare("category", `category_${set}.jsonl`, null, (t) => cat.probabilities(t), (r) => r.p,
    (ps) => classes[argmax(ps)], (ps) => Math.max(...ps), (r) => r.gold);
}

// ---- batch of 10 live articles: all 3 models (what fetch-news would do per page)
const live = rows("fake_news_live.jsonl").slice(0, 10);
const titles = rows("clickbait_live.jsonl").slice(0, 10);
let best = Infinity;
for (let rep = 0; rep < 20; rep++) {
  const t = performance.now();
  live.forEach((r, i) => { fake.predict(r.text); cb.predict(titles[i].text); cat.predict(r.text); });
  best = Math.min(best, performance.now() - t);
}
report.batch_10_articles_all_models_ms = +best.toFixed(2);

// K4: how many live / test articles would become "Uncertain" (confidence < 0.65)
const unc = (f) => { const d = rows(f); return +(100 * d.filter((r) => fake.predict(r.text).label === "Uncertain").length / d.length).toFixed(1); };
report.k4_uncertain_pct = { test: unc("fake_news_test.jsonl"), live: unc("fake_news_live.jsonl") };
const tst = rows("fake_news_test.jsonl");
const sure = tst.filter((r) => fake.predict(r.text).label !== "Uncertain");
report.k4_accuracy_when_not_uncertain_pct = +(100 * sure.filter((r) => bin(fake.probability(r.text)) === r.gold).length / sure.length).toFixed(2);

console.log(JSON.stringify(report, null, 1));
writeFileSync(join(PAR, "parity_report.json"), JSON.stringify({ load, report }, null, 1));
