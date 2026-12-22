// facebook-data-deletion: Meta's "Data Deletion Callback".
// Called by Facebook (not by a logged-in user), so it is deployed with --no-verify-jwt and the
// request is trusted only if signed_request is signed with FACEBOOK_APP_SECRET.
//
// POST  (form field signed_request)
//   1. verify signed_request: "<signature>.<payload>", base64url, HMAC-SHA256 with the app secret,
//      constant-time compare, payload.algorithm must be HMAC-SHA256      -> otherwise 400
//   2. find the Supabase user by the Facebook user_id (auth.identities)
//   3. delete that user exactly like delete-account (_shared/delete_user.ts);
//      no user found -> nothing to delete, still success
//   4. save a random confirmation code (no personal data) and return
//      { url, confirmation_code }
// GET   ?code=<confirmation_code>  -> { status: "deleted", confirmation_code }  (404 if unknown)

import { corsHeaders, HttpError, json } from "../_shared/http.ts";
import { admin } from "../_shared/supabase.ts";
import { deleteUserCompletely } from "../_shared/delete_user.ts";

const FUNCTION_NAME = "facebook-data-deletion";
const CODE_PATTERN = /^[a-f0-9]{32}$/;
const MAX_SIGNED_REQUEST = 4096;

// ------------------------------------------------------------------ signed_request
function base64UrlDecode(input: string): Uint8Array {
  if (!/^[A-Za-z0-9_-]*={0,2}$/.test(input)) throw new Error("not base64url");
  let b64 = input.replace(/=+$/, "").replace(/-/g, "+").replace(/_/g, "/");
  while (b64.length % 4) b64 += "=";
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

/** Constant-time comparison (time does not depend on where the bytes differ). */
function timingSafeEqual(a: Uint8Array, b: Uint8Array): boolean {
  let diff = a.length ^ b.length;
  const n = Math.max(a.length, b.length);
  for (let i = 0; i < n; i++) diff |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return diff === 0;
}

async function hmacSha256(secret: string, data: string): Promise<Uint8Array> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
  ]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(data)));
}

/** Returns the Facebook user id from a valid signed_request, or throws 400. */
async function verifySignedRequest(signedRequest: string, secret: string): Promise<string> {
  const invalid = () => new HttpError(400, "Invalid signed_request.");
  if (signedRequest.length > MAX_SIGNED_REQUEST) throw invalid();
  const parts = signedRequest.split(".");
  if (parts.length !== 2 || !parts[0] || !parts[1]) throw invalid();
  const [encodedSig, encodedPayload] = parts;

  let signature: Uint8Array;
  let payload: Record<string, unknown>;
  try {
    signature = base64UrlDecode(encodedSig);
    payload = JSON.parse(new TextDecoder().decode(base64UrlDecode(encodedPayload)));
  } catch {
    throw invalid();
  }
  if (typeof payload !== "object" || payload === null) throw invalid();
  if (String(payload.algorithm ?? "").toUpperCase() !== "HMAC-SHA256") throw invalid();

  const expected = await hmacSha256(secret, encodedPayload); // signed over the encoded payload
  if (!timingSafeEqual(signature, expected)) throw invalid();

  const userId = payload.user_id;
  if (typeof userId !== "string" || !/^[0-9A-Za-z_-]{1,64}$/.test(userId)) throw invalid();
  return userId;
}

// ------------------------------------------------------------------ handlers
function statusUrl(code: string): string {
  const base = (Deno.env.get("SUPABASE_URL") ?? "").replace(/\/$/, "");
  return `${base}/functions/v1/${FUNCTION_NAME}?code=${code}`;
}

async function handleStatus(url: URL): Promise<Response> {
  const code = url.searchParams.get("code") ?? "";
  if (!CODE_PATTERN.test(code)) throw new HttpError(400, "code is missing or not valid.");
  const { data, error } = await admin()
    .from("data_deletion_requests")
    .select("confirmation_code, status")
    .eq("confirmation_code", code)
    .maybeSingle();
  if (error) throw new Error(`Reading the deletion request failed: ${error.message}`);
  if (!data) throw new HttpError(404, "Unknown confirmation code.");
  return json({ status: data.status, confirmation_code: data.confirmation_code });
}

async function handleDeletion(req: Request): Promise<Response> {
  const secret = Deno.env.get("FACEBOOK_APP_SECRET");
  if (!secret) throw new Error("FACEBOOK_APP_SECRET is not set");

  let signedRequest: unknown;
  try {
    const form = await req.formData(); // application/x-www-form-urlencoded or multipart
    signedRequest = form.get("signed_request");
  } catch {
    throw new HttpError(400, "Send signed_request as a form field.");
  }
  if (typeof signedRequest !== "string" || !signedRequest.trim()) {
    throw new HttpError(400, "signed_request is required.");
  }

  const facebookUserId = await verifySignedRequest(signedRequest.trim(), secret);

  const db = admin();
  const { data: userId, error } = await db.rpc("find_user_by_identity", {
    p_provider: "facebook",
    p_provider_id: facebookUserId,
  });
  if (error) throw new Error(`Looking up the user failed: ${error.message}`);
  if (typeof userId === "string" && userId) {
    await deleteUserCompletely(userId);
  } // no user -> nothing to delete

  const code = crypto.randomUUID().replace(/-/g, "");
  const { error: insertError } = await db
    .from("data_deletion_requests")
    .insert({ confirmation_code: code, provider: "facebook", status: "deleted" });
  if (insertError) throw new Error(`Saving the confirmation code failed: ${insertError.message}`);

  return json({ url: statusUrl(code), confirmation_code: code });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    if (req.method === "GET") return await handleStatus(new URL(req.url));
    if (req.method === "POST") return await handleDeletion(req);
    throw new HttpError(405, "Use POST or GET.");
  } catch (e) {
    if (e instanceof HttpError) return json({ error: e.message }, e.status);
    console.error("facebook-data-deletion error:", e instanceof Error ? e.message : String(e));
    return json({ error: "Something went wrong. Please try again." }, 500);
  }
});
