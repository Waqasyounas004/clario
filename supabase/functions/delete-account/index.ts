// delete-account: the logged-in user permanently deletes THEIR OWN account.
// Input:  { confirm: true }
// Steps:  _shared/delete_user.ts (avatars, then auth.admin.deleteUser).
// Output: { deleted: true }

import { HttpError, json, serve } from "../_shared/http.ts";
import { requireUser } from "../_shared/supabase.ts";
import { deleteUserCompletely } from "../_shared/delete_user.ts";

serve(async (req, body) => {
  const user = await requireUser(req); // only ever deletes the caller
  if (body.confirm !== true) {
    throw new HttpError(400, "Send { \"confirm\": true } to delete your account.");
  }
  await deleteUserCompletely(user.id);
  return json({ deleted: true });
});
