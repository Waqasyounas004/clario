// Google Gemini client with the same model order as the FastAPI version:
// Flash-Lite first (fast), Flash as backup (told to think only a little). Each model gets
// one retry for "busy" errors (429 / 5xx / timeout). The key comes from the GEMINI_API_KEY
// function secret and is never logged.

import { HttpError } from "./http.ts";

const GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models";
export const MODELS = ["gemini-flash-lite-latest", "gemini-flash-latest"];
const ATTEMPT_TIMEOUT_MS = 30_000;
const RETRY_STATUS = new Set([429, 500, 502, 503, 504]);

export interface GeminiRequest {
  contents: { role: "user" | "model"; parts: { text: string }[] }[];
  systemInstruction?: { parts: { text: string }[] };
  generationConfig?: Record<string, unknown>;
}

export interface GeminiResult {
  text: string;
  model: string;
}

/**
 * Calls Gemini and returns the answer text. Throws HttpError(503) when every attempt fails.
 * deadlineMs: stop starting new attempts after this time (Date.now() based).
 */
export async function generate(body: GeminiRequest, deadlineMs: number): Promise<GeminiResult> {
  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) throw new HttpError(503, "AI is not set up on the server.");

  for (const model of MODELS) {
    const modelBody = model.includes("lite") ? body : {
      ...body,
      // Full Flash "thinks" for ~50 s by default - keep it short.
      generationConfig: { ...(body.generationConfig ?? {}), thinkingConfig: { thinkingLevel: "low" } },
    };
    for (let attempt = 0; attempt < 2; attempt++) {
      const timeLeft = deadlineMs - Date.now();
      if (timeLeft < 5_000) break;
      let res: Response;
      try {
        res = await fetch(`${GEMINI_URL}/${model}:generateContent`, {
          method: "POST",
          headers: { "Content-Type": "application/json", "x-goog-api-key": key },
          body: JSON.stringify(modelBody),
          signal: AbortSignal.timeout(Math.min(ATTEMPT_TIMEOUT_MS, timeLeft)),
        });
      } catch (e) {
        console.warn(`Gemini ${model} request failed: ${e instanceof Error ? e.name : "error"}`);
        continue; // timeout / network -> retry
      }
      if (res.ok) {
        const data = await res.json();
        const parts = data?.candidates?.[0]?.content?.parts ?? [];
        const text = parts
          .filter((p: { text?: string; thought?: boolean }) => typeof p.text === "string" && !p.thought)
          .map((p: { text: string }) => p.text)
          .join("")
          .trim();
        if (text) return { text, model };
        console.warn(`Gemini ${model} returned no text (finishReason=${data?.candidates?.[0]?.finishReason})`);
        break; // empty answer (e.g. blocked) -> try the next model
      }
      console.warn(`Gemini ${model} returned HTTP ${res.status}`);
      await res.body?.cancel();
      if (res.status === 400 || res.status === 401 || res.status === 403) {
        throw new HttpError(503, "The AI service rejected the request.");
      }
      if (!RETRY_STATUS.has(res.status)) break;
      await new Promise((r) => setTimeout(r, 1_000));
    }
  }
  throw new HttpError(503, "The AI service is busy right now. Please try again in a minute.");
}
