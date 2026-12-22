// Supabase clients and user verification for Edge Functions.
//
// verify_jwt is OFF for these functions (the platform check only understands the legacy JWT
// keys, and Clario uses the new sb_publishable_/sb_secret_ keys). Every function therefore
// verifies the caller itself with requireUser().

import { createClient, type SupabaseClient, type User } from "npm:@supabase/supabase-js@2";
import { HttpError } from "./http.ts";

function secretKey(): string {
  // New keys: JSON object of named secret keys, e.g. {"default": "sb_secret_..."}
  const raw = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (raw) {
    try {
      const keys = JSON.parse(raw) as Record<string, string>;
      const key = keys["default"] ?? Object.values(keys)[0];
      if (key) return key;
    } catch {
      // fall through to the legacy key
    }
  }
  const legacy = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacy) return legacy;
  throw new Error("No Supabase secret key available in the function environment");
}

let _admin: SupabaseClient | null = null;

/** Client with the secret (service role) key. Bypasses RLS - server use only. */
export function admin(): SupabaseClient {
  if (!_admin) {
    _admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKey(), {
      auth: { persistSession: false, autoRefreshToken: false },
    });
  }
  return _admin;
}

/** Returns the logged-in user from "Authorization: Bearer <access token>", or throws 401. */
export async function requireUser(req: Request): Promise<User> {
  const header = req.headers.get("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7).trim() : "";
  // A user access token is a JWT (3 parts). The publishable key alone is not a login.
  if (!token || token.split(".").length !== 3) {
    throw new HttpError(401, "Please log in again.");
  }
  // getUser() asks the Auth server, so expired, revoked or deleted users are rejected too.
  const { data, error } = await admin().auth.getUser(token);
  if (error || !data?.user) throw new HttpError(401, "Please log in again.");
  return data.user;
}
