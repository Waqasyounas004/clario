// ml-proto - Step 10b-1 PROTOTYPE (not deployed): the 3 Clario models inside Supabase.
//
// POST {"task": "classify" | "clickbait" | "category", "text": "..."}   -> same JSON as FastAPI
// POST {"task": "analyze", "articles": [{"title", "description"}, ...]} -> up to 10 articles
//
// The lookup tables (ml/edge_export/export_tables.py -> *.bin.gz, 12.8 MB) live in the PRIVATE
// Storage bucket "ml-models". They are downloaded once per worker (cold start) and kept in memory.
// The caller must be a logged-in user (same check as the other Clario functions).

import { CategoryModel, ClickbaitModel, FakeNewsModel } from "./model.ts";
import { HttpError, json, requireText, optionalText, serve } from "../_shared/http.ts";
import { admin, requireUser } from "../_shared/supabase.ts";

const BUCKET = "ml-models";
const MIN_TEXT = 10; // same limits as FastAPI / the app
const MAX_TEXT = 5000;

async function download(name: string): Promise<Uint8Array> {
  const { data, error } = await admin().storage.from(BUCKET).download(`${name}.bin.gz`);
  if (error || !data) throw new Error(`model ${name} could not be downloaded`);
  const plain = data.stream().pipeThrough(new DecompressionStream("gzip"));
  return new Uint8Array(await new Response(plain).arrayBuffer());
}

// Lazy, per worker: a Check-screen call only loads the model it needs.
const cache = new Map<string, Promise<unknown>>();
function model<T>(name: string, make: (b: Uint8Array) => T): Promise<T> {
  if (!cache.has(name)) {
    const p = download(name).then(make);
    p.catch(() => cache.delete(name)); // retry on the next request after a failed download
    cache.set(name, p);
  }
  return cache.get(name) as Promise<T>;
}
const fakeNews = () => model("fake_news", (b) => new FakeNewsModel(b));
const clickbait = () => model("clickbait", (b) => new ClickbaitModel(b));
const category = () => model("category", (b) => new CategoryModel(b));

/** Same text FastAPI gives the fake news / category models: "title. description". */
const articleText = (title: string, desc: string | null) => [title, desc].filter((p) => p).join(". ");

serve(async (req, body) => {
  await requireUser(req);
  switch (body.task) {
    case "classify":
      return json((await fakeNews()).predict(requireText(body.text, "text", MIN_TEXT, MAX_TEXT)));
    case "clickbait":
      return json((await clickbait()).predict(requireText(body.text, "text", MIN_TEXT, MAX_TEXT)));
    case "category":
      return json((await category()).predict(requireText(body.text, "text", MIN_TEXT, MAX_TEXT)));
    case "analyze": {
      const list = body.articles;
      if (!Array.isArray(list) || list.length < 1 || list.length > 10) {
        throw new HttpError(400, "articles must be a list of 1-10 items.");
      }
      const [f, c, k] = await Promise.all([fakeNews(), clickbait(), category()]);
      const results = list.map((a: Record<string, unknown>) => {
        const title = requireText(a?.title, "title", 3, 500);
        const text = articleText(title, optionalText(a?.description, "description", 2000));
        return { analysis: f.predict(text), clickbait: c.predict(title), category: k.predict(text) };
      });
      return json({ results });
    }
    default:
      throw new HttpError(400, "task must be classify, clickbait, category or analyze.");
  }
});
