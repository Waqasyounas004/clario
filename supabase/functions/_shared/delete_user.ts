// Permanently deletes one user. Shared by delete-account (the user themselves) and
// facebook-data-deletion (Meta's Data Deletion Callback).
// Steps: delete files in avatars/<uid>/, then auth.admin.deleteUser(uid).
// profiles, bookmarks, comments, comment_reports (own reports + reports on own comments) and ai_usage
// rows are removed by ON DELETE CASCADE (checked in test_functions.py, Step 9).

import { HttpError } from "./http.ts";
import { admin } from "./supabase.ts";

const AVATARS_BUCKET = "avatars";

/** All file paths under <prefix>/ in the bucket (also inside sub-folders). */
async function listFiles(prefix: string): Promise<string[]> {
  const storage = admin().storage.from(AVATARS_BUCKET);
  const files: string[] = [];
  for (let offset = 0;; offset += 1000) {
    const { data, error } = await storage.list(prefix, { limit: 1000, offset });
    if (error) throw new Error(`Listing avatars failed: ${error.message}`);
    for (const item of data ?? []) {
      const path = `${prefix}/${item.name}`;
      if (item.id === null) files.push(...(await listFiles(path))); // folder
      else files.push(path);
    }
    if (!data || data.length < 1000) break;
  }
  return files;
}

export async function deleteUserCompletely(userId: string): Promise<void> {
  const files = await listFiles(userId);
  if (files.length) {
    const { error } = await admin().storage.from(AVATARS_BUCKET).remove(files);
    if (error) throw new Error(`Deleting avatars failed: ${error.message}`);
  }

  const { error } = await admin().auth.admin.deleteUser(userId);
  if (error) {
    console.error("deleteUser failed:", error.message);
    throw new HttpError(500, "Could not delete the account. Please try again.");
  }
}
