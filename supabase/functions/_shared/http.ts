// Small HTTP helpers shared by all Clario Edge Functions.

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

/** An error with an HTTP status. The message is safe to show to the user. */
export class HttpError extends Error {
  constructor(public status: number, message: string, public extra: Record<string, unknown> = {}) {
    super(message);
  }
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json; charset=utf-8" },
  });
}

/** Wraps a handler: CORS preflight, POST only, JSON body, and error -> JSON response. */
export function serve(handler: (req: Request, body: Record<string, unknown>) => Promise<Response>) {
  Deno.serve(async (req) => {
    if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
    try {
      if (req.method !== "POST") throw new HttpError(405, "Use POST.");
      let body: unknown;
      try {
        body = await req.json();
      } catch {
        throw new HttpError(400, "The request body must be JSON.");
      }
      if (typeof body !== "object" || body === null || Array.isArray(body)) {
        throw new HttpError(400, "The request body must be a JSON object.");
      }
      return await handler(req, body as Record<string, unknown>);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.message, ...e.extra }, e.status);
      console.error("Unhandled error:", e instanceof Error ? e.message : String(e));
      return json({ error: "Something went wrong. Please try again." }, 500);
    }
  });
}

// ------------------------------------------------------------------ validation helpers

// Sanitizer - the same rules as the Flutter app (lib/core/utils/input_sanitizer.dart) and
// FastAPI (backend/app/core/text.py). Character classes are built from code points so this
// file stays plain ASCII.
const charRange = (a: number, b: number) =>
  a === b ? String.fromCharCode(a) : `${String.fromCharCode(a)}-${String.fromCharCode(b)}`;

/** Zero-width chars, soft hyphen, word joiner, BOM and bidi control marks. */
const INVISIBLE = new RegExp(
  "[" + [
    charRange(0x00ad, 0x00ad),
    charRange(0x180e, 0x180e),
    charRange(0x200b, 0x200f),
    charRange(0x202a, 0x202e),
    charRange(0x2060, 0x2064),
    charRange(0x2066, 0x2069),
    charRange(0xfeff, 0xfeff),
  ].join("") + "]",
  "g",
);
/** C0 + DEL + C1 control characters (tabs and new lines become spaces). */
const CONTROL = new RegExp("[" + charRange(0x00, 0x1f) + charRange(0x7f, 0x9f) + "]", "g");
const LETTER_OR_DIGIT = /[\p{L}\p{N}]/u;

/** Trim, remove invisible + control characters, collapse whitespace. "" for non-strings. */
export function clean(v: unknown): string {
  if (typeof v !== "string") return "";
  return v.replace(INVISIBLE, "").replace(CONTROL, " ").replace(/\s+/g, " ").trim();
}

export function hasLetterOrDigit(t: string): boolean {
  return LETTER_OR_DIGIT.test(t);
}

/** Required text: cleaned, min-max characters, and not only spaces / symbols / emoji. */
export function requireText(v: unknown, field: string, min: number, max: number): string {
  if (typeof v !== "string") throw new HttpError(400, `${field} is required and must be text.`);
  const t = clean(v);
  if (t.length < min || t.length > max) {
    throw new HttpError(400, `${field} must be ${min}-${max} characters.`);
  }
  if (!hasLetterOrDigit(t)) {
    throw new HttpError(400, `${field} must contain letters or numbers, not only symbols.`);
  }
  return t;
}

/** Optional text: cleaned; text with no letter or digit is ignored (null). */
export function optionalText(v: unknown, field: string, max: number): string | null {
  if (v === undefined || v === null) return null;
  if (typeof v !== "string") throw new HttpError(400, `${field} must be text.`);
  const t = clean(v);
  if (t.length > max) throw new HttpError(400, `${field} must be at most ${max} characters.`);
  return t && hasLetterOrDigit(t) ? t : null;
}
