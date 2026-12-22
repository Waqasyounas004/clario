// Daily AI usage limits (table public.ai_usage, functions increment_ai_usage / refund_ai_usage).

import { admin } from "./supabase.ts";

export type UsageKind = "chat" | "explain";

/** Atomically uses one of today's requests. Returns false when the limit is reached. */
export async function consume(userId: string, kind: UsageKind, limit: number): Promise<boolean> {
  const { data, error } = await admin().rpc("increment_ai_usage", {
    p_user: userId,
    p_kind: kind,
    p_limit: limit,
  });
  if (error) throw new Error(`increment_ai_usage failed: ${error.message}`);
  return data === true;
}

/** Gives one use back (the AI call failed after consume()). Errors are only logged. */
export async function refund(userId: string, kind: UsageKind): Promise<void> {
  const { error } = await admin().rpc("refund_ai_usage", { p_user: userId, p_kind: kind });
  if (error) console.error("refund_ai_usage failed:", error.message);
}

/** How many requests of this kind the user has left today. */
export async function remainingToday(userId: string, kind: UsageKind, limit: number): Promise<number> {
  const today = new Date().toISOString().slice(0, 10); // UTC, same as current_date on the database
  const { data, error } = await admin()
    .from("ai_usage")
    .select("count")
    .eq("user_id", userId)
    .eq("kind", kind)
    .eq("day", today)
    .maybeSingle();
  if (error) console.error("Reading ai_usage failed:", error.message);
  return Math.max(0, limit - (data?.count ?? 0));
}
