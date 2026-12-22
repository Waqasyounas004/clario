-- Step 12 – Profile photos visible to other users (comments).
--
-- Simplest safe option: the avatars bucket becomes PUBLIC for reading (a profile photo is meant to
-- be seen; the URL contains only the user id). Writing is unchanged: the Step 2 policies still allow
-- insert / update / delete ONLY in the caller's own "<uid>/" folder, 2 MB max, jpg / png / webp only.
-- Listing a folder still needs the "read own folder" policy, so nobody can list other users' files.

update storage.buckets
   set public = true
 where id = 'avatars';
