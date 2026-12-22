# Clario – System Audit

Audit date: 2026-12-06 · Scope: read-only review of `D:\FYP Calrio` (Flutter app, FastAPI backend, ML, Supabase project).
No code was changed for this audit. Secret values are never shown in this file – only their names and locations.

---

## 1. Project structure

```
D:\FYP Calrio
├── frontend/            Flutter app (package: calrio_app) – Android + Web, MVVM with provider
│   ├── lib/
│   │   ├── main.dart, app.dart          start-up, Supabase init, providers, MaterialApp
│   │   ├── core/
│   │   │   ├── config/                  env_config.dart (reads .env)
│   │   │   ├── constants/               api_endpoints, app_strings, news_countries, storage_keys
│   │   │   ├── network/                 api_client.dart, api_exception.dart (calls FastAPI)
│   │   │   ├── routes/                  app_routes.dart, route_generator.dart
│   │   │   ├── services/                storage_service.dart (SharedPreferences)
│   │   │   ├── theme/                   app_colors, app_theme
│   │   │   └── utils/                   formatters, validators
│   │   ├── data/
│   │   │   ├── models/                  news_article, news_explanation, user_model, job_model*, paginated_response*
│   │   │   ├── services/                auth_service (Supabase Auth), news_service (FastAPI), job_service*
│   │   │   └── repositories/            auth_repository, news_repository, job_repository*
│   │   ├── viewmodels/                  auth, news, explain, check, base, job*
│   │   └── views/
│   │       ├── screens/                 splash, auth, main, news, search, check, profile, home*, job_detail*
│   │       └── widgets/                 news_card, analysis_badges, analysis_result_tiles, article_list, ...
│   ├── android/                         deep link com.calrio.app://login-callback, INTERNET, cleartext allowed
│   ├── web/, assets/, test/
│   ├── .env (public config, bundled into the app), .env.example
│   └── build/web/                       last web build (served at http://localhost:5000)
├── backend/             FastAPI
│   ├── app/
│   │   ├── main.py                      app, lifespan (loads 3 ML models), CORS, UTF-8 middleware
│   │   ├── core/                        config.py (reads backend/.env), countries.py
│   │   ├── routes/                      health, news, classify, clickbait, category, explain
│   │   ├── schemas/                     classify.py, news.py, explain.py (pydantic)
│   │   └── services/                    news_service (GNews/NewsAPI), classifier, clickbait, category,
│   │                                    explain_service (Gemini), model_loader
│   ├── tests/test_api.py                22 live checks against the running server
│   ├── .env (PRIVATE, gitignored), .env.example, requirements.txt, README.md
├── ml/                  trained models + training code
│   ├── fake_news/       SVM + LR + LSTM ensemble (81.5 % accuracy)
│   ├── clickbait/       SVM (98.1 %)
│   └── category/        SVM, 10 categories (79.3 %)
├── datasets/            training data (not used at runtime)
└── .venv/               Python 3.14 venv with NO packages – do not use (use global Python 3.12)
```

`*` = legacy code from the old "jobs" template, still compiled but not part of Clario (see §7).

**Supabase folder:** there is **no `supabase/` folder** (no migrations, no SQL, no Edge Functions in the repo), and the Supabase CLI is not installed.

---

## 2. Flutter screens

| Screen | File | What it does |
|---|---|---|
| Splash | `lib/views/screens/splash/splash_screen.dart` | Restores the Supabase session, then goes to Home (logged in) or Login. |
| Login | `lib/views/screens/auth/login_screen.dart` | Email + password login, "Continue with Google", link to Register. |
| Register | `lib/views/screens/auth/register_screen.dart` | Name, email, password, confirm password; Google sign-up. |
| Main shell (bottom navbar) | `lib/views/screens/main/main_shell.dart` | `NavigationBar` with 4 tabs (Home, Search, Check, Profile) in an `IndexedStack`. Route `/home`. |
| Home – news feed | `lib/views/screens/news/news_feed_screen.dart` | 8 category tabs (Trending, World, Business, Technology, Entertainment, Sports, Science, Health), country picker (Worldwide + 30 countries), pull-to-refresh. Each card shows Real/Fake %, Clickbait badge, Category. |
| News detail | `lib/views/screens/news/news_detail_screen.dart` | Image, title, source/time, summary, AI analysis cards (fake news, clickbait, category with confidence bars), "Read full article" (url_launcher). |
| └ Explain section | `lib/views/screens/news/widgets/explain_section.dart` | Beginner / Intermediate / Expert buttons → Gemini explanation, key points, difficult words, why it matters. |
| Search | `lib/views/screens/search/search_screen.dart` | Worldwide keyword search + popular topic chips; results are analysed like the feed. |
| Check | `lib/views/screens/check/check_screen.dart` | User pastes a headline/text → `/classify`, `/clickbait`, `/category` run in parallel; 3 examples to try. |
| Profile | `lib/views/screens/profile/profile_screen.dart` | Initial-letter avatar, name, email, feature list, About dialog, Logout (with confirm). Read-only. |
| Home (jobs) – legacy | `lib/views/screens/home/home_screen.dart` | Old job list. **Not reachable** (route `/home` now opens MainShell). |
| Job detail – legacy | `lib/views/screens/job_detail/job_detail_screen.dart` | Old job detail. Route `/job-detail` still registered; calls `/jobs/{id}` which does not exist. |

---

## 3. FastAPI endpoints (`backend/app/routes/`)

| Method | Path | Purpose | Auth |
|---|---|---|---|
| GET | `/` | Welcome JSON with links to the docs | none |
| GET | `/health` | `{"status":"ok"}` | none |
| GET | `/news` | News from GNews (main) / NewsAPI (backup). Params: `category`, `country` (code or name), `q`, `max` 1–10, `provider` auto/gnews/newsapi/both, `analyze`. Each article gets fake news + clickbait + category results. Cached 15 min in memory. | none |
| POST | `/classify` | Fake news model on `{"text"}` → `{label, confidence}` | none |
| POST | `/clickbait` | Clickbait model on `{"text"}` → `{label, confidence}` | none |
| POST | `/category` | Category model on `{"text"}` → `{category, confidence, low_confidence, top3}` | none |
| POST | `/explain` | Gemini explanation `{title, description?, content?, url?, level}` → `{summary, key_points, hard_words, why_it_matters, based_on, cached}`. Downloads full article text (trafilatura, private IPs blocked). Cached 24 h in memory. | none |

Interactive docs: `http://localhost:8000/docs`.

---

## 4. Supabase

Checked read-only against the live project, using only the public publishable key the app already ships.

| Item | Finding |
|---|---|
| **Tables** | **None found.** The app code never calls `.from(...)`, `.rpc(...)` or Storage. Probing common names (`profiles, users, news, articles, bookmarks, saved_articles, comments, jobs, history, feedback, chats, messages`) returns `PGRST205` (table does not exist). The full schema list cannot be read with the public key (401), so a table with another name could exist – confirm in Dashboard → Table Editor. |
| **Columns** | n/a (no tables). User name and role are stored in **Auth user metadata** (`raw_user_meta_data.name`, `role`). |
| **RLS policies** | Cannot be read with the public key. With no tables, there is nothing to protect yet. **Every new table must have RLS enabled.** |
| **Auth providers enabled** | `email`, `google`. Facebook is **not** enabled. Sign-ups are open. `mailer_autoconfirm = true`, meaning email confirmation is **off** (users are logged in right after sign-up). |
| **Redirect URLs** | Not readable with the public key. The app uses `Uri.base.origin` on web (e.g. `http://localhost:5000`) and `com.calrio.app://login-callback` on Android. Both must be listed in Auth → URL Configuration. |
| **Storage buckets** | None (list returns `[]`). |
| **Edge Functions** | None in the repo; a probe of `/functions/v1/...` returns `NOT_FOUND`. |

---

## 5. API keys and secrets

| Secret | Where it is stored | In the Flutter app? | Status |
|---|---|---|---|
| `GNEWS_API_KEY` | `backend/.env` | No | ✅ Server-only, gitignored |
| `NEWSAPI_KEY` | `backend/.env` | No | ✅ Server-only. Note: the NewsAPI free plan only works from localhost. |
| `GEMINI_API_KEY` | `backend/.env` | No | ⚠️ Server-only, **but it was pasted into a chat conversation → rotate it** (AI Studio → delete + create new). |
| `SUPABASE_URL` | `frontend/.env` | **Yes** (bundled asset) | ✅ Public by design |
| `SUPABASE_ANON_KEY` | `frontend/.env` | **Yes** (bundled asset) | ✅ It is a **publishable** key (`sb_publishable_…`), public by design. It is safe **only if RLS is enabled on every table**. |
| Supabase service_role / secret key | Not present anywhere | No | ✅ Good |

**Flags**
- 🚩 `frontend/.env` is listed under `flutter: assets:` in `pubspec.yaml`, so it is shipped inside the APK and is **publicly downloadable from the web build** (`build/web/assets/.env`). Today it holds only public values (app name, backend URLs, Supabase URL + publishable key). **Any secret added to this file in the future would leak.** LLM keys must never go there (this is why the chatbot needs a server-side proxy).
- No hard-coded keys were found in `lib/`, `web/` or `android/`.
- The backend `.gitignore` covers `.env`; the frontend `.gitignore` covers `.env`.

---

## 6. Feature status

| Feature | Status | Details | Files |
|---|---|---|---|
| **Email login / register** | ✅ Working | Supabase `signInWithPassword` / `signUp` (name + role saved in metadata), session restore, logout, friendly error mapping. Email confirmation is off in the project, so the "confirm your email" branch is not used. | `lib/data/services/auth_service.dart`, `lib/viewmodels/auth_viewmodel.dart`, `lib/views/screens/auth/*` |
| **Google login** | 🟡 Partly working | Code is complete (`signInWithOAuth(google)`), the provider is enabled in Supabase, and the Android deep link is declared. **Not verified end-to-end:** the web redirect origin (`localhost:5000`) and the Android scheme must be in Supabase Redirect URLs, and the Google Cloud OAuth client must list the Supabase callback URL. | `auth_service.dart` (signInWithGoogle), `android/app/src/main/AndroidManifest.xml`, `lib/views/widgets/social_buttons.dart` |
| **Facebook login** | ❌ Missing | Not in code, provider not enabled. Facebook requires a **data-deletion** URL/flow (see Edge Function `delete-account`). | – |
| **Input validation** | 🟡 Partly working | Login/register: email regex, password ≥ 6, name required, confirm match. Check tab: ≥ 10 letters, max 5000. Backend: pydantic (3–5000 chars, ≥ 3 letters, country/max/level validated, private URLs blocked). Gaps: 1-character search bug (§7), weak password rule, no max length on name. | `lib/core/utils/validators.dart`, `lib/viewmodels/check_viewmodel.dart`, `backend/app/schemas/*` |
| **Error messages** | 🟡 Mostly working | ApiClient turns FastAPI `detail` into readable text (502/timeout/no internet handled). Auth errors are mapped to friendly text, but unknown Supabase errors fall back to the raw message. A failed pull-to-refresh when articles are already shown fails **silently**. | `lib/core/network/api_client.dart`, `auth_service.dart` (_friendly), `views/widgets/article_list.dart` |
| **Chatbot** | ❌ Missing | No chatbot screen, endpoint or LLM proxy. | – |
| **Summarization / 3-level explanation** | 🟡 Partly working | `/explain` works (tested at all 3 levels, about 12–15 s with Gemini Flash-Lite, Flash as backup). Gaps: in-memory cache lost on restart; no auth or rate limit (anyone who can reach the server can use the Gemini quota); some sites block full-text extraction (falls back to the summary); no automated test; only available on the article detail screen. | `backend/app/services/explain_service.py`, `routes/explain.py`, `lib/views/screens/news/widgets/explain_section.dart`, `lib/viewmodels/explain_viewmodel.dart` |
| **User profile** | 🟡 Partly working | Shows name, email, initial avatar and logout. No edit name, no avatar upload, no `profiles` table, no delete account, no saved/bookmarked news. Leftover `role` (`candidate`/`recruiter`) from the jobs template. | `lib/views/screens/profile/profile_screen.dart`, `lib/data/models/user_model.dart` |

---

## 7. Test results, bugs and glitches

### Test runs (2026-12-06)
- **Backend** `python tests/test_api.py` → **22/22 passed** (health, UTF-8, classify, clickbait, category, news via GNews + NewsAPI, cache, country, search, validation errors). `/explain` is **not covered** by tests.
- **Flutter** `flutter analyze` → **0 errors, 0 warnings, 34 info**:
  - 32 × `package:flutter/material.dart is deprecated – use package:material_ui` (Flutter 3.50 change; affects every view file; not blocking).
  - 1 × `anonKey is deprecated – use publishableKey` (`lib/main.dart:22`).
  - 1 × unnecessary braces in string interpolation (`lib/viewmodels/base_viewmodel.dart:36`).
- **Flutter** `flutter test` → **3/3 passed** (validators and an old "salary formatter" test from the jobs template).

### Bugs and glitches found
| # | Severity | Issue | Where |
|---|---|---|---|
| 1 | High | **Backend has no authentication, and CORS is `*`.** Uvicorn runs on `0.0.0.0`, so anyone on the same network can call `/explain` (uses up the Gemini quota) and `/news` (uses up the GNews quota of 100 requests/day). | `backend/app/main.py`, all routes |
| 2 | High | **Gemini key was pasted into a chat** → rotate it. | `backend/.env` |
| 3 | High | **Backend only runs on the laptop** (`localhost` / `10.0.2.2`). A real phone needs the LAN IP, and nothing works when the laptop is off. There is no deployed backend. The NewsAPI free plan does not work outside localhost. | `frontend/.env`, `env_config.dart` |
| 4 | Medium | **Search with 1 character** sets the query and then returns without loading, so the previous search results are shown under the new query. | `lib/viewmodels/news_viewmodel.dart` → `search()` |
| 5 | Medium | **Legacy jobs code is still wired in:** `JobRepository` and `JobViewModel` providers in `app.dart`; route `/job-detail` calls `/jobs/{id}` (404); unused `home_screen.dart`, `job_card.dart`, `job_model.dart`, `paginated_response.dart`; `UserModel.role`/`isRecruiter`; `test/widget_test.dart` "salary formatter"; `naukri_guest_app.iml`. | `frontend/lib/...` |
| 6 | Medium | **All caches are in memory** (news 15 min, explanations 24 h), so they are lost on every backend restart and spend the API quotas again. | `news_service.py`, `explain_service.py` |
| 7 | Medium | Gemini **Flash is often overloaded (503)** and slow (about 50–70 s when "thinking"). Flash-Lite is the main model (about 12–15 s). The first explanation is still slow. | `explain_service.py` |
| 8 | Low | A failed refresh is silent when articles are already on screen (no snackbar). | `views/widgets/article_list.dart` |
| 9 | Low | The selected country is not saved; it resets to Worldwide on every start, and each country change triggers new GNews calls per tab. | `news_viewmodel.dart` |
| 10 | Low | Name is inconsistent: "Clario" in the UI, "Calrio" in `APP_NAME`, package `calrio_app`, scheme `com.calrio.app`. | `frontend/.env`, `pubspec.yaml`, Android manifest |
| 11 | Low | `frontend/.env` is served publicly in the web build (safe today, risky later – see §5). | `pubspec.yaml` assets |
| 12 | Info | The root `.venv` (Python 3.14, no packages) causes "No module named uvicorn" if activated. Use global Python 3.12. | `D:\FYP Calrio\.venv` |
| 13 | Info | Deprecated `anonKey` parameter, `material.dart` deprecation (see analyze results). | `main.dart`, all views |

---

## 8. Proposed Supabase Edge Functions

**Principle:** FastAPI keeps everything that needs **Python ML** (fake news ensemble with TensorFlow/LSTM, clickbait SVM, category SVM, plus `/news` which runs them). These cannot run in Deno Edge Functions and **are not proposed to move**.
Edge Functions are proposed for work that must **hide a secret**, must be **tied to the logged-in Supabase user**, needs the **service-role key**, or must **run on a schedule or a database event** – all of which the laptop-hosted FastAPI cannot do reliably today.

Common benefits over FastAPI for these jobs:
- They run 24/7 on Supabase.
- They verify the user's Supabase JWT out of the box.
- Secrets live in the Supabase secrets store (never in the app).
- They have direct access to the database with the service role.
- pg_cron and database webhooks can call them.

### 8.1 `chat` – chatbot proxy
| | |
|---|---|
| **Purpose** | News chatbot ("Ask about this article" / general news Q&A). Forwards messages to Gemini and streams the answer back. Adds a system prompt (neutral, cite the article, no invented facts) and per-user rate limits. |
| **Trigger** | HTTP from the app (`supabase.functions.invoke('chat')`), JWT required. |
| **Inputs** | `{ messages: [{role, content}], article?: {title, description, url} or article_id, level?: "beginner"/"intermediate"/"expert" }` |
| **Outputs** | Streamed text (SSE) or `{ reply }`; `429` when the user's daily limit is reached. |
| **Secrets** | `GEMINI_API_KEY` (`SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` are provided automatically to count usage in a `chat_usage` table). |
| **Why Edge Function** | The LLM key must never be in the Flutter app (`.env` is public, §5). The function knows *which user* is asking (JWT), so it can rate-limit per user and stop strangers from spending the quota, which FastAPI cannot do today (no auth, §7 #1). It works even when the laptop is off. |

### 8.2 `explain-article` – summarization / 3-level explanation
| | |
|---|---|
| **Purpose** | Replaces `POST /explain`. Generates the beginner/intermediate/expert explanation with Gemini and stores it in a table (`article_explanations`), so every user afterwards gets it instantly and it survives restarts. |
| **Trigger** | HTTP from the app (JWT required). Optionally pre-generated for top articles by `fetch-news` (§8.3). |
| **Inputs** | `{ article_id }` (preferred, once articles are in the database) or `{ title, description, content, url }`, plus `level`. |
| **Outputs** | `{ summary, key_points[], hard_words[{word, meaning}], why_it_matters, based_on, cached }` (same shape as today, so the Flutter model stays the same). |
| **Secrets** | `GEMINI_API_KEY`; service role (automatic) to write the cache table. |
| **Why Edge Function** | Hides the Gemini key, requires login, gives a persistent shared cache in Postgres (today's in-memory cache is lost on restart, §7 #6), and adds per-user limits. **Trade-off:** full-text extraction uses Python `trafilatura` today. In Deno, use `@mozilla/readability` + `linkedom`, or keep a small FastAPI `/extract` endpoint and call it from the function. |

### 8.3 `fetch-news` – scheduled news ingestion
| | |
|---|---|
| **Purpose** | Every N minutes, call FastAPI `GET /news` for each category (and a few countries) and **upsert** the analysed articles into an `articles` table. The app then reads news from Supabase (fast, works offline-ish, supports bookmarks/comments by `article_id`). |
| **Trigger** | Cron: `pg_cron` + `pg_net`, e.g. every 30 minutes (about 8 categories × 48 = 384 calls/day). Must be tuned to the GNews free limit of 100/day, e.g. every 2 h for 8 categories (96/day) or fewer categories. |
| **Inputs** | None (the schedule decides), or `{ categories[], countries[] }` for manual runs. |
| **Outputs** | Rows in `articles` (id, url, title, description, image, source, published_at, category, country, fake_label, fake_confidence, clickbait_label, clickbait_confidence, category_pred, top3, fetched_at). Old rows are pruned. Returns `{ inserted, updated }`. |
| **Secrets** | `FASTAPI_BASE_URL`, `FASTAPI_INTERNAL_TOKEN` (shared secret FastAPI checks), service role (automatic). |
| **Why Edge Function** | News API usage becomes **fixed and predictable** (per schedule, not per user), protecting the 100/day quota. FastAPI has no scheduler and isn't running when the laptop is off. The ML still runs in FastAPI. **Requirement:** FastAPI must be **deployed on a public URL** (e.g. Render/Railway/VPS) – a cloud function cannot reach `localhost`. |

### 8.4 `delete-account` (+ `facebook-data-deletion`)
| | |
|---|---|
| **Purpose** | Lets a user permanently delete their account and data: deletes rows in `profiles`, `bookmarks`, `comments`, `chat_usage`, the avatar files in Storage, then `auth.admin.deleteUser(uid)`. A second endpoint, `facebook-data-deletion`, implements Facebook's **Data Deletion Callback** (verifies `signed_request`, deletes the user, returns `{ url, confirmation_code }`). |
| **Trigger** | `delete-account`: HTTP from the Profile screen (JWT required, the user can only delete **themselves**). `facebook-data-deletion`: HTTP POST from Facebook (no JWT; signature verified). |
| **Inputs** | `delete-account`: none (user from JWT), optional `{ confirm: true }`. Facebook: `signed_request` form field. |
| **Outputs** | `{ deleted: true }`. Facebook: `{ url, confirmation_code }` plus a status page. |
| **Secrets** | Service role (automatic, needed for `auth.admin.deleteUser`), `FACEBOOK_APP_SECRET` (to verify `signed_request`). |
| **Why Edge Function** | Deleting an auth user needs the **service-role key**, which must never be in the app. Facebook Login (and the Google Play / App Store policies) require in-app account deletion and a deletion callback URL that is always online. |

### 8.5 Profile & avatar handling
| | |
|---|---|
| **Purpose** | (a) Create a `profiles` row (id, name, avatar_url, preferred_level, country, created_at) for every new user. (b) Upload, resize and replace the avatar. |
| **Trigger** | (a) **Plain Postgres trigger** on `auth.users` insert – no Edge Function needed. (b) The app uploads directly to a Storage bucket `avatars` with RLS (`path = uid/…`). An optional **`process-avatar`** Edge Function, called by a Storage/database webhook, resizes to 256 px, checks type/size, deletes the old file and updates `profiles.avatar_url`. |
| **Inputs** | (b) `{ path }` of the uploaded file (from the webhook record). |
| **Outputs** | Updated `profiles.avatar_url`; the old object is removed. |
| **Secrets** | Service role (automatic). |
| **Why Edge Function** | Only the *processing* part (resize, validate, clean up old files) needs server code. Simple profile reads/writes are better done **directly from the app with RLS** (`auth.uid() = id`) – no function needed. This keeps the design minimal. |

### 8.6 `moderate-comment`
| | |
|---|---|
| **Purpose** | Checks every new comment on an article for abuse, hate, spam or links, using Gemini (or a free moderation API) plus simple rules (length, banned words, link count). Sets `comments.status` to `approved`, `flagged` or `rejected`; only `approved` comments are visible (RLS). |
| **Trigger** | **Database webhook** on `INSERT` into `comments` (asynchronous). Alternatively an HTTP call before insert, if comments must be checked before they appear. |
| **Inputs** | The webhook payload: `{ record: { id, user_id, article_id, body } }`. |
| **Outputs** | Updates `comments.status` and `moderation_reason`; optionally increments a per-user strike count. |
| **Secrets** | `GEMINI_API_KEY`, service role (automatic). |
| **Why Edge Function** | Moderation must run **server-side** so users can't bypass it from a modified app. It reacts to database events directly and keeps the LLM key hidden. FastAPI would need polling and a public URL. |

### 8.7 Prerequisites (database work these functions rely on)
Proposed tables, each with **RLS enabled**: `profiles`, `articles`, `article_explanations`, `bookmarks`, `comments`, `chat_usage`. Storage bucket: `avatars`. Supabase CLI and a `supabase/` folder (migrations + functions) in the repo, so the schema is versioned.

### 8.8 Stays in FastAPI (not proposed to move)
`/classify`, `/clickbait`, `/category`, `/news` (runs the 3 models), model loading. Recommended changes on the FastAPI side only: deploy it on a public URL, and require an internal token (or Supabase JWT) so only the app and Edge Functions can call it.

---

## Step 2 changes (2026-12-08)

Database foundation, legacy cleanup and quick bug fixes. Working features (news feed, Check, Explain, email/Google login, ML endpoints) were not changed except where listed. The backend code was **not** changed.

### A. Supabase setup
- **Supabase CLI 3.5.0** installed as a project dev dependency (`npm i -D supabase`; run with `npx supabase …`). Global npm installs are not supported by Supabase; Scoop and Docker are not installed. **Note:** this CLI targets the local stack by default, so pass `--remote` for the linked project (e.g. `npx supabase db push --remote`).
- `supabase init` created `supabase/`; the user ran `supabase login` and `supabase link`.
- **Migration** `supabase/migrations/20261207195613_step2_foundation.sql`, pushed to the linked project:

| Table | Key columns | RLS policies (role `authenticated`) | Grants |
|---|---|---|---|
| `profiles` | `id` uuid PK → `auth.users` on delete cascade, `name` (≤100), `avatar_url`, `preferred_level` default `beginner` (beginner/intermediate/expert), `country` (2-letter), `created_at`, `updated_at` (auto via trigger) | select own, update own | select; update **only** name, avatar_url, preferred_level, country |
| `article_explanations` | `id`, `article_url`, `level`, `payload` jsonb, `model`, `created_at`, **unique(article_url, level)** | select for all logged-in users; no write policies → service role only | select |
| `bookmarks` | `id`, `user_id` (default `auth.uid()`), `article_url`, `title`, `image`, `source`, `saved_at`, **unique(user_id, article_url)** | select / insert / delete own | select, insert, delete |
| `comments` | `id`, `user_id` (default `auth.uid()`), `article_url`, `body` **check length 1–1000**, `status` default `approved` (approved/pending/flagged/rejected), `created_at`; index on (article_url, created_at) | read `approved` **or own** (so authors see their pending comments later); insert own; delete own | select, delete; insert **only** article_url, body (users cannot set `status` or `user_id`) |
| `chat_usage` | `user_id`, `day`, `count`, **PK(user_id, day)** | none → service role only | none |

  - `anon` has **all privileges revoked** on every table (defence in depth on top of RLS).
  - Trigger `on_auth_user_created` (function `public.handle_new_user`, `security definer`, empty `search_path`, execute revoked from API roles) creates a `profiles` row from `raw_user_meta_data.name` (falls back to `full_name` for Google).
  - **Backfill** inserted profiles for the existing users.
  - Storage bucket **`avatars`**: private, 2 MB limit, jpeg/png/webp only. Policies on `storage.objects` (select/insert/update/delete) only allow paths whose first folder is the user's uid: `<uid>/…`.
- **Verification**
  - `python supabase/tests/verify_rls_anon.py` (uses only the public publishable key) → **23/23 passed**. An anonymous user gets `401 / 42501 permission denied` on select/insert/update/delete for all 5 tables; avatar upload is rejected by RLS; listing the bucket returns nothing; the public URL does not work.
  - Read-only SQL check: 2 auth users → 2 profiles (both with a name); trigger present; 5 public tables with RLS; 13 policies; `avatars.public = false`.
  - Not tested yet: own-row access as a **logged-in** user (needs a test account; the app does not use these tables until Step 3).

### B. Cleanup (legacy jobs template removed)
Deleted:
- `lib/data/repositories/job_repository.dart`
- `lib/viewmodels/job_viewmodel.dart`
- `lib/data/services/job_service.dart`
- `lib/data/models/job_model.dart`
- `lib/data/models/paginated_response.dart`
- `lib/views/screens/home/home_screen.dart`
- `lib/views/screens/job_detail/job_detail_screen.dart`
- `lib/views/widgets/job_card.dart`
- `test/widget_test.dart` (salary formatter test)
- `naukri_guest_app.iml`

Also removed:
- the empty `screens/home` and `screens/job_detail` folders
- the `/job-detail` route
- the `JobRepository` and `JobViewModel` providers
- the `/jobs` endpoint constants
- the job strings
- `Formatters.salary` and `salaryRange`
- `UserModel.role` and `isRecruiter`
- the `role` sign-up metadata
- the `.idea/modules.xml` entry for the deleted `.iml`

Still present and harmless:
- the unused `/auth/*` endpoint constants
- `StorageService` token methods
- `android/naukri_guest_app_android.iml` (IDE file)

### C. Bug fixes (AUDIT §7)
| Bug | Fix |
|---|---|
| #4 Search with 1 character | `NewsViewModel.search()` now starts a fresh result state for every new query (old or in-flight results can't show under a new query). Under 2 characters, results are cleared and the Search tab shows "Type at least 2 characters to search." Pull-to-refresh with the same query keeps the current list while loading. |
| #8 Silent refresh failure | `ArticleList` shows a snackbar ("Couldn't refresh. <reason>") when a refresh fails while articles are on screen; the old list stays. |
| #9 Country not saved | Country is saved in `StorageService` (`news_country`) and restored when `NewsViewModel` is created; Worldwide = key removed. |
| #10 Calrio/Clario | "Clario" in `APP_NAME` (`.env`, `.env.example`), `EnvConfig` default, Android `android:label`, web `<title>`, apple title, `manifest.json` name/short_name, web descriptions, pubspec description. **Not renamed:** package `calrio_app`, Android scheme `com.calrio.app` (Google login deep link). |
| #13 (part) `anonKey` | `Supabase.initialize(publishableKey: …)` in `main.dart`. |

### D. Results
- Backend `python tests/test_api.py` → **22/22 passed** (backend untouched).
- `flutter analyze` → **0 errors, 0 warnings**, 30 info (29 × `material.dart` deprecation, 1 × braces in `base_viewmodel.dart`; the `anonKey` info is gone).
- `flutter test` → **2/2 passed**.
- Web app rebuilt (`flutter build web`), served at http://localhost:5000.

### Files changed in Step 2
**Created**
- `package.json`, `package-lock.json`, `node_modules/` (Supabase CLI dev dependency, project root). There is no root `.gitignore` yet, so add `node_modules/` before using git.
- `supabase/config.jsonc`, `supabase/.gitignore`, `supabase/.temp/` (by `supabase init` / `link`)
- `supabase/migrations/20261207195613_step2_foundation.sql`
- `supabase/tests/verify_rls_anon.py`

**Deleted** – the 10 files listed in B.

**Modified (frontend)**
- `lib/app.dart` – removed job providers; `NewsViewModel` now gets `StorageService`
- `lib/main.dart` – `publishableKey`
- `lib/core/routes/app_routes.dart`, `lib/core/routes/route_generator.dart` – removed `/job-detail`
- `lib/core/constants/api_endpoints.dart` – removed `/jobs`
- `lib/core/constants/app_strings.dart` – removed job strings; added `searchTooShort`, `refreshFailed`
- `lib/core/constants/storage_keys.dart` – `newsCountry`
- `lib/core/constants/news_countries.dart` – `NewsCountries.byCode()`
- `lib/core/services/storage_service.dart` – `newsCountry` / `saveNewsCountry()`
- `lib/core/utils/formatters.dart` – removed salary helpers
- `lib/core/config/env_config.dart` – default app name "Clario"
- `lib/data/models/user_model.dart` – removed `role` / `isRecruiter`
- `lib/data/services/auth_service.dart` – sign-up no longer sends `role`
- `lib/viewmodels/news_viewmodel.dart` – search fix, country save/restore
- `lib/views/screens/search/search_screen.dart` – "type at least 2 characters" message
- `lib/views/widgets/article_list.dart` – refresh-failure snackbar
- `.env` (APP_NAME line only), `.env.example`, `pubspec.yaml` (description)
- `web/index.html`, `web/manifest.json`, `android/app/src/main/AndroidManifest.xml` (label only)
- `.idea/modules.xml`

**Modified (other)** – `AUDIT.md` (this section). Backend: none.

### Still open after Step 2
Bugs #1 (no backend auth / CORS `*`), #2 (rotate the Gemini key), #3 (backend not deployed), #6 (in-memory caches), #7 (Gemini latency), #11 (`.env` served in web build), plus the `material.dart` deprecation. The app does not use the new tables yet; that is the next step (Edge Functions and app wiring).

---

## Step 3 changes (2026-12-08) – Edge Functions, batch 1

### 0. Housekeeping
- Root `.gitignore` added: `node_modules/`, `supabase/.temp/`, `supabase/.env`, `supabase/functions/.env`.
  - ⚠️ `node_modules/` (999 files) was **already committed** in the earlier commits. The ignore rule does not untrack it. To remove it from git (files stay on disk): `git rm -r --cached node_modules` then commit.
  - Checked: no `.env` file is tracked by git.
- `GEMINI_API_KEY` function secret was set by the user (`supabase secrets set`); it is never printed or logged. The backend `.env` Gemini key was also rotated by the user.

### 1. Auth inside functions
- Current Supabase docs: the platform `verify_jwt` check only understands the **legacy JWT keys**, not `sb_publishable_` / `sb_secret_` keys. So `verify_jwt` is **off** for `explain-article`, `chat` and `delete-account` (in `supabase/config.jsonc` and `--no-verify-jwt` at deploy).
- Each function calls `requireUser()` (`supabase/functions/_shared/supabase.ts`):
  - It needs `Authorization: Bearer <user access token>` (a JWT).
  - It verifies the token with `auth.getUser()`, so expired, revoked and deleted users are rejected.
  - Otherwise it returns **401 "Please log in again."** The publishable key alone is not accepted.
- Service key: taken from `SUPABASE_SECRET_KEYS` (`default`), falling back to `SUPABASE_SERVICE_ROLE_KEY`.

### 2. Usage limits
- **Migration** `20261207202022_step3_ai_usage.sql`:
  - drops `chat_usage`
  - creates `ai_usage(user_id, day, kind check in ('chat','explain'), count, PK(user_id, day, kind))` with RLS on, no policies, and all privileges revoked from `anon` / `authenticated`
- `increment_ai_usage(p_user, p_kind, p_limit) returns boolean`:
  - `security definer`, empty `search_path`
  - atomic `insert … on conflict do update … where count < limit`; returns false at the limit
- `refund_ai_usage(p_user, p_kind)` gives one use back when the AI call fails after counting.
- Execute on both functions: `service_role` only (anon RPC → `401 / 42501`).
- Limits (constants at the top of each function): **chat 40/day, explain 60/day** (UTC day).
- **Fix migration** `20261207203500_step3_service_role_grants.sql`:
  - This project does **not** auto-grant new tables to the API roles, so the service role had no table privileges. Symptom: the explanation cache was never saved, and `remaining_today` always read 40.
  - Fix: explicit `select, insert, update, delete` to `service_role` on all 5 tables. RLS and the anon/authenticated grants are unchanged.

### 3. `explain-article` (replaces FastAPI `/explain`; FastAPI `/explain` kept as fallback)
- **Input** `{ url, title, description?, content?, level }`:
  - `url`: 8–2000 characters, http/https only, no credentials, no localhost / `.local` / `.internal` / private, loopback, link-local or CGNAT IPs.
  - `title`: 3–500 characters.
  - `description`: ≤ 3000 characters.
  - `content`: ≤ 10 000 characters.
  - `level`: beginner / intermediate / expert.
- **Cache first:** `article_explanations` (url + level) → `cached: true`, **not counted**.
- **Then** `increment_ai_usage('explain', 60)` → 429 when the limit is reached.
- **Article page:**
  - fetched with manual redirects (max 3; every hop re-checked, including DNS resolution to private IPs)
  - 8 s timeout, max 2 MB, HTML only
  - text extracted with `@mozilla/readability` + `linkedom`
  - at least 400 characters → `based_on: "full_article"`; otherwise title + description + content → `"summary"`
- **Gemini** (`_shared/gemini.ts`):
  - Flash-Lite first, Flash (thinking level low) as backup
  - 30 s timeout per attempt, 1 retry per model for 429 / 5xx / timeout, overall budget 110 s
  - strict JSON (`responseMimeType` + `responseSchema`)
  - same prompts as FastAPI, including the prompt-injection rule
  - the answer is validated and trimmed before saving
- **Save** with the service role (`upsert` on `article_url, level`), then return.
- **Response shape** is the same as FastAPI: `{ level, summary, key_points, hard_words, why_it_matters, based_on, cached }`.
- **Errors:** Gemini failure → 503 (and the use is refunded); invalid AI JSON → 502.

### 4. `chat` (backend only; the chat screen is Step 7)
- **Input** `{ messages: [{ role: user|assistant, content }], article?: { title, description?, url? } }`:
  - 1–20 messages, each 1–2000 characters
  - the last message must be from the user
  - only the last 10 messages are sent, starting with a user message
- **System prompt:**
  - Clario news assistant; neutral and factual; simple explanations
  - answers about the article if one is given
  - says "I'm not sure" instead of inventing facts
  - no medical / legal / financial advice
  - politely refuses harmful or unrelated requests
  - the article and the messages are treated as content, not instructions
- Limit 40/day → **429** `"You've reached today's limit of 40 chat messages. Try again tomorrow."` with `remaining_today: 0`.
- **Returns** `{ reply, remaining_today }`. No streaming.

### 5. `delete-account`
- Logged-in user only; deletes **only the caller** (the uid comes from the verified token, never from the body).
- Requires `{ "confirm": true }`, otherwise 400.
- Deletes all files under `avatars/<uid>/` (recursive listing), then `auth.admin.deleteUser(uid)`. `profiles`, `bookmarks`, `comments` and `ai_usage` are removed by ON DELETE CASCADE.
- **Returns** `{ deleted: true }`.
- **Profile screen:**
  - a red **"Delete account"** text button at the bottom
  - confirmation dialog: "This permanently deletes your account, bookmarks and comments. This can't be undone."
  - a blocking progress dialog while it runs
  - on success: local sign-out → Login; on error: a snackbar

### 6. App wiring
- New `lib/data/services/edge_functions_service.dart`:
  - `supabase.functions.invoke`, 75 s timeout
  - maps **401 → "Please log in again."** and **429 → "You've reached today's limit. Try again tomorrow."**; other 4xx show the function's message
  - network errors, timeouts and **5xx** → `EdgeFunctionUnavailable`
- `NewsRepository.explain()` calls `explain-article` first; on `EdgeFunctionUnavailable` it **falls back to FastAPI `/explain`**. `ExplainViewModel` and the `NewsExplanation` model are unchanged.
- `AuthRepository.deleteAccount()` → `delete-account`, then `AuthService.clearLocalSession()` (local sign-out that cannot fail). No fallback: if the function can't be reached, nothing is deleted and a message is shown.
- `app.dart`: one shared `EdgeFunctionsService` provider injected into `AuthRepository` and `NewsRepository`.

### 7. Deployment
- `npx supabase functions deploy explain-article chat delete-account --use-api --no-verify-jwt` (server-side bundling, no Docker). `facebook-data-deletion` is **not** built (Step 6).
- CORS: `OPTIONS` preflight returns 200 with `Access-Control-Allow-Origin: *` for all three (needed for the web app).

### 8. Tests
| Test | Result |
|---|---|
| `python supabase/tests/test_functions.py` (new) | **29/29 passed**. Covers: throwaway user sign-up and login; 401 for no header, publishable key only and fake JWT (×3 functions); 400 for 12 invalid inputs; explain first call 200 with FastAPI shape, `cached: false`, `full_article`, about 5–9 s; second call `cached: true` (0.3 s); chat reply with `remaining_today = 39`; delete-account `deleted: true`; login afterwards fails (400); old token → 401. |
| `python supabase/tests/verify_rls_anon.py` (updated: `ai_usage` + RPC checks) | **25/25 passed** (anonymous: no table access, no RPC, no avatar upload/list, bucket private). `chat_usage` no longer exists (404). |
| `python backend/tests/test_api.py` | **22/22 passed** |
| `flutter analyze` | **0 errors, 0 warnings**, 30 info (unchanged: `material.dart` deprecation + 1 braces) |
| `flutter test` | **2/2 passed** |

Not covered by automated tests:
- the 429 path, by actually reaching 40/60 uses
- the FastAPI fallback inside the running app
- the Profile "Delete account" button, clicked in the UI (the function itself is tested)

Each test run leaves one harmless row in `article_explanations` (a unique test URL).

### Files changed in Step 3
**Created**
- `.gitignore` (root)
- `supabase/migrations/20261207202022_step3_ai_usage.sql`
- `supabase/migrations/20261207203500_step3_service_role_grants.sql`
- `supabase/functions/_shared/http.ts` – CORS, JSON responses, POST-only wrapper, input validation helpers
- `supabase/functions/_shared/supabase.ts` – service-role client, `requireUser()`
- `supabase/functions/_shared/usage.ts` – `consume()`, `refund()`, `remainingToday()`
- `supabase/functions/_shared/gemini.ts` – model order, retries, timeouts
- `supabase/functions/_shared/safe_url.ts` – public-URL and private-IP checks
- `supabase/functions/explain-article/index.ts`
- `supabase/functions/chat/index.ts`
- `supabase/functions/delete-account/index.ts`
- `supabase/tests/test_functions.py`
- `frontend/lib/data/services/edge_functions_service.dart`

**Modified**
- `supabase/config.jsonc` – `functions.*.verify_jwt = false`
- `supabase/tests/verify_rls_anon.py` – `ai_usage` instead of `chat_usage`, RPC checks
- `frontend/lib/app.dart` – `EdgeFunctionsService` provider
- `frontend/lib/data/repositories/news_repository.dart` – Edge Function first, FastAPI fallback
- `frontend/lib/data/repositories/auth_repository.dart` – `deleteAccount()`
- `frontend/lib/data/services/auth_service.dart` – `clearLocalSession()`
- `frontend/lib/viewmodels/auth_viewmodel.dart` – `deleteAccount()`
- `frontend/lib/views/screens/profile/profile_screen.dart` – Delete account button + dialogs
- `frontend/lib/core/constants/app_strings.dart` – delete-account strings
- `AUDIT.md` – this section

Backend and ML: unchanged. Web app rebuilt (`build/web`).

### Bugs from §7 after Step 3
- **#1** (no auth) is fixed for the AI features used through the app, because `explain-article` requires login and has limits. The FastAPI `/explain` fallback and the ML endpoints are still open.
- **#6** is partly fixed: explanations are now cached permanently in Postgres.
- **#2** is done by the user (key rotated).

---

## Step 4 – Input validation

### 4.0 Limits found BEFORE Step 4 (mismatches ❌)
Target limits (single source of truth to create: `lib/core/constants/input_limits.dart`): name 2–50, email ≤ 254, password 8–72, search 2–100, check text 10–5000, comment 1–1000, chat message 1–2000.

| Input | Target | Flutter (before) | FastAPI (before) | Edge Functions (before) | Database (before) | Supabase Auth |
|---|---|---|---|---|---|---|
| Name | 2–50, letters | ❌ required only, no max, no char rules | – | – | ❌ `profiles.name` ≤ 100, no minimum; trigger cuts at 100 | ❌ no limit (metadata) |
| Email | ≤ 254, lowercased | ❌ simple regex, no max, not trimmed/lowercased before sending | – | – | (auth.users) | validates format |
| Password (register) | 8–72, letter + digit, ≠ email | ❌ ≥ 6 only | – | – | – | ❌ min 6 (Supabase default; not readable with the public key), no character rules |
| Password (login) | required only | ❌ ≥ 6 (would be fine for old users, but wrong rule) | – | – | – | – |
| Search | 2–100 | ❌ min 2, no max | ✅ `q` 2–100 + ≥ 2 letters/digits | – | – | – |
| Check text | 10–5000 | ❌ ≥ 10 **ASCII** letters (rejects Urdu etc.), max 5000 | ❌ 3–5000 chars, ≥ 3 letters | – | – | – |
| Comment | 1–1000 | (no UI yet) | – | – | ✅ `body` 1–1000, ❌ whitespace-only allowed | – |
| Chat message | 1–2000 | (no UI yet) | – | ✅ 1–2000 | – | – |
| Explain fields | title 3–500, description ≤ 3000, content ≤ 10000, url ≤ 2000 | (filled from news API) | ✅ same | ✅ same (url min 8) | ✅ url ≤ 2000 | – |
| **Sanitizer** | trim, strip control + zero-width chars, collapse spaces | ❌ none | ❌ whitespace collapse only | ❌ whitespace collapse only | ❌ none | – |
| Only-symbols text | rejected | ❌ partly (check screen only) | ✅ classify/clickbait/category (≥ 3 letters); ❌ explain title | ❌ not checked | – | – |

### 4.1 Step 4 changes – final limits (all layers now match ✅)

| Field | Limit | Flutter | FastAPI | Edge Functions | Database | Supabase Auth |
|---|---|---|---|---|---|---|
| Name | 2–50, ≥ 2 letters, letters (any language) + space ' - . | ✅ `Validators.name` | – | – | ✅ `profiles_name_check` 2–50 + clean | – |
| Email | trim, lowercase, format, ≤ 254 (local ≤ 64) | ✅ `Validators.email` | – | – | – | (Auth checks format) |
| Register password | 8–72 (≤ 72 bytes), letter + digit, ≠ email, live checklist | ✅ `Validators.newPassword` + `PasswordChecklist` | – | – | – | ⚠️ user sets in Dashboard (min 8, letters + digits) |
| Login password | required only (old 6-char passwords still work) | ✅ `Validators.loginPassword` | – | – | – | – |
| Confirm password | must match | ✅ | – | – | – | – |
| Search | 2–100 | ✅ `Validators.search` + maxLength | ✅ `/news q` (clean first) | – | – | – |
| Check text | 10–5000, ≥ 3 letters, counter | ✅ `Validators.checkText` | ✅ `TextRequest` (clean before length) | – | – | – |
| Comment | 1–1000, clean | ✅ `Validators.comment` (no UI yet) | – | – | ✅ `body` 1–1000 + `comments_body_clean_check` | – |
| Chat message | 1–2000, letters/digits | ✅ `Validators.chatMessage` (no UI yet) | – | ✅ `requireText` | – | – |
| Explain title | 3–500, ≥ 1 letter | (from news API) | ✅ | ✅ | – | – |
| Explain description / content | ≤ 3000 / ≤ 10000; symbols-only → ignored | – | ✅ | ✅ | – | – |
| **Sanitizer** | trim, remove control + zero-width/bidi chars, collapse spaces | ✅ `InputSanitizer` | ✅ `core/text.py` | ✅ `_shared/http.ts clean()` | ✅ `public.clean_text()` | – |

Passwords are never sanitized (sent exactly as typed). Response shapes and non-validation error messages are unchanged.

**Files – Flutter:** `core/constants/input_limits.dart` (new), `core/utils/input_sanitizer.dart` (new), `core/utils/validators.dart`, `core/constants/app_strings.dart` (removed unused `checkTooShort`), `views/widgets/custom_text_field.dart`, `views/widgets/password_checklist.dart` (new), `views/screens/auth/login_screen.dart`, `views/screens/auth/register_screen.dart`, `viewmodels/news_viewmodel.dart`, `views/screens/search/search_screen.dart`, `viewmodels/check_viewmodel.dart`, `views/screens/check/check_screen.dart`, `test/validators_test.dart`.
Forms: validate on submit, then `AutovalidateMode.onUserInteraction`; keyboard type, input action, autofill hints, maxLength, password show/hide, no autocorrect on email/password; submit and fields disabled while busy.

**Files – Backend:** `app/core/text.py` (new), `app/schemas/classify.py`, `app/schemas/explain.py`, `app/routes/news.py`.

**Files – Edge Functions (redeployed):** `_shared/http.ts` (sanitizer, symbols-only rejected), `explain-article/index.ts` (title needs letters).

**Files – Database (pushed):**
- `20261208100000_step4_input_validation.sql` – `clean_text()`, `is_clean_text()`, name CHECK 2–50 + clean, comment clean CHECK, `handle_new_user` cleans/cuts the name (sign-up never fails, incl. Google).
- `20261208101000_step4_fix_is_clean_text.sql` – fix: `is_clean_text` returned NULL (CHECK passed) → now `coalesce(..., false)`.

**Tests:**
| Test | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings (31 info) |
| `flutter test` (validators + sanitizer: empty, spaces, emoji, Urdu/Hindi name, 72/73-char password, uppercase email …) | 47/47 ✅ |
| Backend tests | 22/22 ✅ |
| `supabase/tests/test_functions.py` (+16 new: name/comment CHECKs, symbols-only, zero-width) | 45/45 ✅ |
| `verify_rls_anon.py` | 25/25 ✅ |

**Supabase Dashboard – for the user to change (not changed by Claude):** Authentication → Sign In / Providers → Email → *Minimum password length* = **8**, *Password requirements* = **Letters and digits**. Applies only to new sign-ups and password changes: existing users still log in; Google users have no password and are not affected.

---

## Step 5 – Error messages

### 5.0 Inventory BEFORE Step 5 – where errors reach the user (❌ = bad)

| # | Source | Where it shows | What the user sees today | |
|---|---|---|---|---|
| 1 | Supabase Auth – wrong email/password | Login snackbar | "Incorrect email or password." (matched on English text, not the error code) | ⚠️ |
| 2 | Supabase Auth – user exists | Register snackbar | "An account with this email already exists." – no "Log in instead" action | ⚠️ |
| 3 | Supabase Auth – weak_password, same_password, signup_disabled, validation_failed, email_address_invalid, otp_expired … | Snackbar | **Raw Supabase English** (`e.message`). Known bad example on Register: weak_password showed the raw list "abcdefghijklmnopqrstuvwxyz, ABCDEFGHIJKLMNOPQRSTUVWXYZ, 0123456789, !@#$…" | ❌ |
| 4 | Supabase Auth – rate limits | Snackbar | "Too many attempts right now. Please wait a while and try again." | ⚠️ |
| 5 | Supabase Auth – any non-Auth error (network, timeout) | Snackbar | "Unable to reach Supabase. Check your internet connection." (names the vendor; shown even for non-network bugs) | ❌ |
| 6 | Auth state stream errors (token refresh offline, OAuth error in redirect URL) | – | **No `onError` handler → unhandled exception**; OAuth errors silently lost | ❌ |
| 7 | Session expired (refresh token invalid) | – | User silently becomes logged-out while still on Home; no message, no redirect to Login | ❌ |
| 8 | Google sign-in cancelled | – | Nothing (OK); a failed redirect error in the URL is not shown at all | ⚠️ |
| 9 | Edge Function 401 | Explain card | "Please log in again." – but the user stays logged in, nothing happens | ❌ |
| 10 | Edge Function 429 | Explain card | Function's text "You've reached today's limit of 60 AI explanations. Try again tomorrow." | ✅ |
| 11 | Edge Function 400/403/404 | Explain card | Function's raw text, lower-case field names ("title must be 3-500 characters.") | ⚠️ |
| 12 | Edge Function 5xx / network / timeout | – | Falls back to FastAPI (OK); for delete-account: "Could not reach the server. Check your internet connection and try again." even for 5xx | ⚠️ |
| 13 | FastAPI 422 (pydantic) | Check card / feed | First `msg` of the pydantic list, e.g. **"String should have at least 10 characters"** (library English) | ❌ |
| 14 | FastAPI 502 `/news` | Feed ErrorView | **"News providers failed: gnews: HTTP 429 …"** (provider names, status codes) | ❌ |
| 15 | FastAPI 503 `/explain` | Explain card | Can be **"AI explanation is not set up on the server (GEMINI_API_KEY missing)."** or "Check the Gemini API key." | ❌ |
| 16 | FastAPI 500 (unhandled) | Feed / check | Starlette plain text "Internal Server Error" → client shows **"Request failed (500)"** | ❌ |
| 17 | FastAPI 404/405 (wrong route) | – | "Not Found" / "Method Not Allowed" | ❌ |
| 18 | Any other HTTP status | Anywhere | **"Request failed (NNN)"** | ❌ |
| 19 | Network – backend down / offline | Feed / check / explain | **"Unable to reach the server. Is the backend running?"** (developer text) | ❌ |
| 20 | Timeout | Feed / check | "Request timed out. Check your connection." | ⚠️ |
| 21 | PostgREST (23514 / 23505 / 42501 / PGRST116) | (no UI yet – comments/bookmarks come later) | Would show raw `PostgrestException` text via generic catch | ❌ |
| 22 | Unknown exception | Anywhere | "Something went wrong. Please try again." + debugPrint (also in release builds) | ⚠️ |
| 23 | Pull-to-refresh failed | Snackbar | "Couldn't refresh. <message>" – no Retry button | ⚠️ |
| 24 | Logout while offline | – | `signOut` throws → **unhandled exception**, user stays on Profile | ❌ |
| 25 | Delete account failed | Snackbar | Message only, no Retry | ⚠️ |
| 26 | Unknown route | Page | **"404 - Page not found"** | ❌ |
| 27 | Form validation (Step 4) | Under the field | Clear texts (Step 4) | ✅ |
| 28 | Forgot password | – | **Feature missing** | ❌ |
| 29 | Login / register failure display | Snackbar (disappears, no action) | – | ⚠️ |

### 5.1 Step 5 changes

**How errors work now**
- `lib/core/errors/error_messages.dart` – style guide (top of file) + **every** user-visible error text.
- `lib/core/errors/app_error.dart` – `AppError { message, kind (network/auth/validation/limit/server/notFound/unknown), canRetry, action?, sessionExpired, silent }`.
- `lib/core/errors/error_mapper.dart` – `ErrorMapper.map()` turns ANY exception into an AppError (Supabase Auth codes, PostgREST codes, HTTP statuses, network, timeout, unknown). Server text is only kept when it is short and plain (never a pydantic list, never 5xx text). Unknown errors → generic text; the real error goes to `debugPrint` in debug builds only. `ErrorMapper.handle()` also reports an expired session.
- Used in: `ApiClient`, `AuthService`, `EdgeFunctionsService`, `BaseViewModel.runSafe`, News/Check/Explain ViewModels. `ApiException` was removed.
- **Display:** field → under the field; login/sign-up/reset/check → `ErrorBanner` above the button with its action ("Log in instead", "Try again"); feed/search failed → `ErrorView` with Retry + icon (offline `wifi_off` / server `cloud_off` / …); refresh, explain and delete-account failures → snackbar with "Retry" when `canRetry`.
- **Session expired anywhere** (401 from FastAPI/Edge, invalid refresh token): local sign-out → Login screen shows "Your session has expired. Please log in again." (`SessionEvents` + `AuthEventListener` above the Navigator).
- Auth stream now has an `onError` handler (no more unhandled exception on an offline token refresh); logout always works offline.
- **Forgot password:** Login → "Forgot password?" dialog (Step 4 email validator) → `resetPasswordForEmail(redirectTo: web origin / com.calrio.app://login-callback)` → always "If an account exists for this email, we've sent a reset link." (only offline / rate-limit errors are shown). The link fires `passwordRecovery` → "Set a new password" screen (Step 4 `newPassword` validator + checklist) → `updateUser(password)` → "Your password has been updated." → Home.
- **Backend:** `app/core/errors.py` – every error is `{"detail": "<human message>"}`: 422 → first problem as one sentence; Starlette defaults ("Not Found") → plain sentences; 500 → generic text, real error only in the server log. Success shapes unchanged. Edge Functions keep `{error}`.

**Error → old text → new text**

| Error | Old text | New text |
|---|---|---|
| invalid_credentials | Incorrect email or password. | Email or password is incorrect. |
| user_already_exists / email_exists | An account with this email already exists. | An account with this email already exists. **+ "Log in instead"** |
| weak_password (Register) | raw list "abcdefghijklmnopqrstuvwxyz, ABCDEFGHIJKLMNOPQRSTUVWXYZ, 0123456789, !@#$…" | Please choose a stronger password: at least 8 characters with a letter and a number. |
| weak_password (pwned) | raw Supabase English | This password has appeared in a data leak. Please choose a different one. |
| same_password | raw Supabase English | Your new password must be different from your old one. |
| over_request / over_email_send_rate_limit | Too many attempts right now. Please wait a while and try again. | Too many attempts. Please wait a few minutes and try again. |
| email_not_confirmed | Please confirm your email first. Check your inbox for the link. | (same) |
| signup_disabled | raw Supabase English | New sign-ups are turned off right now. Please try again later. |
| validation_failed | raw Supabase English | Some details are not valid. Please check them and try again. |
| email_address_invalid | raw Supabase English | Please enter a valid email address. |
| otp_expired (old reset link) | – | This link has expired. Please ask for a new one. |
| flow_state_not_found / bad_code_verifier | – | This link didn't work. Open it on the same device and browser, or ask for a new one. |
| session_expired / refresh_token_not_found / 401 | nothing, or "Please log in again." (user stayed logged in) | Your session has expired. Please log in again. (+ sign-out → Login) |
| Google sign-in cancelled | nothing | nothing (silent) |
| Google page could not open | raw text | Google sign-in didn't work. Please try again. |
| PostgREST 23514 | raw DB text | Some details are not valid. Please check them and try again. |
| PostgREST 23505 | raw DB text | This already exists. |
| PostgREST 42501 / HTTP 403 | raw DB text / raw text | You don't have permission to do that. |
| PostgREST PGRST116 / HTTP 404 | raw text / "Not Found" | We couldn't find what you were looking for. |
| HTTP 400 | raw function text | the function's text if plain (e.g. "Title must contain letters, not only symbols or numbers."), else "This request couldn't be completed. Please check it and try again." |
| HTTP 408 / 504 / timeout | Request timed out. Check your connection. | This is taking longer than usual. Please try again. |
| HTTP 413 | Request failed (413) | This is too long to send. Please shorten it and try again. |
| HTTP 422 | "String should have at least 10 characters" | Text must be at least 10 characters. (first problem, one sentence) |
| HTTP 429 | function text / Request failed (429) | function text if plain ("You've reached today's limit of 60 AI explanations. Try again tomorrow."), else "Too many requests right now. Please wait a moment and try again." |
| HTTP 500 | Request failed (500) | Something went wrong on our side. Please try again in a moment. |
| HTTP 502 `/news` | News providers failed: gnews: HTTP 429 … | This service isn't available right now. Please try again in a few minutes. |
| HTTP 503 `/explain` | …(GEMINI_API_KEY missing) / Check the Gemini API key. | This service isn't available right now. Please try again in a few minutes. |
| Offline (Socket/ClientException, Edge fetch) | Unable to reach the server. Is the backend running? / Unable to reach Supabase … | You're offline. Check your internet connection and try again. |
| Unknown | Something went wrong. Please try again. (+ log in release) | Something went wrong. Please try again. (log in debug only) |
| Refresh failed | Couldn't refresh. <message> | <message> + **Retry** |
| Unknown route | 404 - Page not found | This page doesn't exist. Go back and try again. |
| Logout offline | unhandled exception | logs out on this device |

**Files – Flutter:** new `core/errors/{error_messages,app_error,error_mapper,session_events}.dart`, `views/widgets/auth_event_listener.dart`, `views/screens/auth/{forgot_password_dialog,reset_password_screen}.dart`, `test/error_mapper_test.dart`; changed `core/network/api_client.dart` (deleted `api_exception.dart`), `data/services/{auth_service,edge_functions_service}.dart`, `data/repositories/auth_repository.dart`, `viewmodels/{base,auth,news,check,explain}_viewmodel.dart`, `views/widgets/{error_view,article_list,auth_redirect_mixin}.dart`, `views/screens/auth/{login,register}_screen.dart`, `views/screens/{check/check_screen,news/widgets/explain_section,profile/profile_screen,splash/splash_screen}.dart`, `core/routes/{app_routes,route_generator}.dart`, `app.dart`, `core/constants/app_strings.dart`.

**Files – Backend:** new `app/core/errors.py`, `tests/test_errors.py`; changed `app/main.py`, `app/routes/news.py` (502 + q texts), `app/services/explain_service.py` (no key/model hints in messages), `tests/test_api.py` (+2 checks).

**Tests**

| Test | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings (only Flutter's material.dart deprecation infos) |
| `flutter test` (validators 47 + ErrorMapper 66, incl. "weak_password never shows the raw character list") | 113/113 ✅ |
| Backend `tests/test_api.py` | 24/24 ✅ (22 + 2 error-format checks) |
| Backend `tests/test_errors.py` (422, 404, 405, 500 handlers, no leak, success shape) | 13/13 ✅ |
| `supabase/tests/test_functions.py` | 45/45 ✅ |
| `verify_rls_anon.py` | 25/25 ✅ |

**Not tested end-to-end:** sending a real reset email + the link (needs the Dashboard settings below; free plan sends very few emails per hour).

**Supabase Dashboard – for the user (not changed by Claude):**
1. Authentication → URL Configuration → **Redirect URLs**: make sure these are listed: `http://localhost:5000`, the dev port you use with `flutter run -d chrome` (e.g. `http://localhost:8080`), your deployed web URL later, and `com.calrio.app://login-callback`.
2. Authentication → Emails → Templates → **Reset Password**: default template is fine (it uses `{{ .ConfirmationURL }}`); optionally change the subject/text to "Reset your Clario password".
3. Built-in email (free plan) is limited to **2 emails per hour** for the whole project, and only to team members' addresses unless custom SMTP is set (Authentication → Emails → SMTP Settings). For real users, add custom SMTP (e.g. Resend, Brevo) and then raise Authentication → Rate Limits → emails per hour.

---

## Step 6 – Facebook login

### 6.1 Step 6 changes

**Flutter**
- `AuthService.signInWithFacebook()` – `signInWithOAuth(OAuthProvider.facebook, scopes: 'email public_profile', redirectTo: web origin / com.calrio.app://login-callback)`, same pattern as Google; wired through `AuthRepository` and `AuthViewModel` (busy state, double taps ignored).
- `views/widgets/social_buttons.dart` – new `SocialSignInButtons` (Google + Facebook) used on Login and Register. One shared style: height 54, radius 16, same padding, 16 px / w600 font, 24 px logo. Facebook: #1877F2, white text "Continue with Facebook", white round "f" logo (`Icons.facebook`), no gradient. Google: white/outlined. Accessible labels (`Semantics`, logo excluded).
- `ErrorMapper` + `ErrorMessages`: Facebook cancelled → silent; "Error getting user email from external provider" → "We couldn't get an email address from Facebook. Please sign up with email or Google instead."; app in Development mode, user without a role → "Facebook login is still in testing and only works for invited testers. Please use email or Google for now."; page could not open → "Facebook sign-in didn't work. Please try again."

**Supabase**
- Migration `20261209100000_step6_facebook_data_deletion.sql`:
  - `public.find_user_by_identity(p_provider, p_provider_id) returns uuid` – security definer, reads `auth.identities`, execute for `service_role` only.
  - `public.data_deletion_requests (confirmation_code, provider, status, created_at)` – no personal data, RLS on, no policies, `service_role` select/insert only.
- `_shared/delete_user.ts` – `deleteUserCompletely(uid)` (avatars, then `auth.admin.deleteUser`), now used by **both** `delete-account` and `facebook-data-deletion` (no duplicate code).
- Edge Function `facebook-data-deletion` (deployed with `--no-verify-jwt`; works without any Supabase key, like Meta calls it):
  - `POST` form field `signed_request` → split `signature.payload`, base64url-decode, HMAC-SHA256 with `FACEBOOK_APP_SECRET`, constant-time compare, `algorithm` must be `HMAC-SHA256`, `user_id` required → else 400.
  - Finds the user via `find_user_by_identity('facebook', user_id)`, deletes them; unknown user → still success.
  - Returns `{ url, confirmation_code }`; `GET ?code=…` → `{ status: "deleted", confirmation_code }` (404 unknown, 400 invalid code).
- New-user trigger: already takes `name` / `full_name` from the provider metadata (Facebook sends both). Not yet verified with a real Facebook login (0 Facebook users so far).

**Docs:** `PRIVACY.md` (for GitHub Pages, not published).

**Tests**

| Test | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings (only material.dart deprecation infos) |
| `flutter test` (validators 47 + ErrorMapper 73 + social buttons 4) | 124/124 ✅ |
| Backend `test_api.py` / `test_errors.py` | 24/24 ✅ / 13/13 ✅ |
| `test_functions.py` (+2: user can't call `find_user_by_identity`, can't read `data_deletion_requests`; delete-account via shared code) | 47/47 ✅ |
| `verify_rls_anon.py` (+5: new table ×4, new RPC) | 30/30 ✅ |
| `test_facebook_deletion.py` without the secret (missing field, garbage, bad signature, JSON body, unknown/invalid code, PUT) | 7/7 ✅ |
| `test_facebook_deletion.py` with `FACEBOOK_APP_SECRET` in the terminal (valid → 200 url + code, status URL, wrong algorithm, tampered payload, no user_id) | ⏳ user runs it (secret is only in the user's terminal) |
| Real Facebook login (name in profile, cancel, no-email account) | ⏳ user tests |

---

## Step 7 – Chatbot screen

### 7.1 Step 7 changes

**Architecture (MVVM, no backend changes)**
- `data/models/chat_message.dart` – `ChatMessage { id, role (user/assistant), text, createdAt, status (sending/sent/failed), error }`, `ChatArticle` (title, description, url – cut to the function's limits), `ChatReply { reply, remainingToday }`, `ChatApi` interface (lets tests use a fake).
- `EdgeFunctionsService.chat(messages, article?)` → `ChatReply`; errors through the Step 5 `ErrorMapper` (401 → session expired, 429 → limit, network, timeout, 5xx). No FastAPI fallback. `data/repositories/chat_repository.dart` wraps it.
- `viewmodels/chat_viewmodel.dart`:
  - `ChatViewModel` – ONE conversation; input sanitized + `Validators.chatMessage`; sends the last 20 non-failed messages; can't send while waiting; keeps `remainingToday`; 429 → `isLimited` (input disabled); failed message → `retry(id)`; `clear()` (New chat) ignores late replies.
  - `ChatStore` – general chat + one conversation per article (by URL), in memory only; cleared on logout / user change (`ChangeNotifierProxyProvider<AuthViewModel, ChatStore>`). Nothing is stored in the database.
- **Bug found and fixed on the client:** assistant replies can be ~4000 characters (1024 tokens) but the chat function rejects any history message over 2000 characters → the 2nd question after a long answer would fail with 400. Older replies are now cut to 2000 characters in the history that is sent (the full reply stays on screen).

**Entry points**
- New 5th tab **Ask** (chat bubble outline) in `MainShell` → general chat.
- News detail → **"Ask about this article"** → chat with the article as context; app bar shows the title (1 line, ellipsis). Route `/article-chat`.
- Search with no results → **"Ask Clario about '<query>'"** → opens the Ask tab with the query in the input (not sent).

**Chat screen** (`views/screens/chat/chat_screen.dart`, theme-based): user right / assistant left, max width 80% (≤ 560), selectable text, long-press/right-click menu with "Copy message", auto-scroll to the newest (reversed list); empty state with intro + suggestion chips (general 3, article 4); typing bubble; send button spinner + disabled while waiting or when empty; failed message with error text + Retry (when `canRetry`); multiline input (max 5 lines), maxLength 2000 with counter only from 1800; Enter sends on web/desktop, Shift+Enter new line; `SafeArea` + resize so the keyboard never covers the input; "X messages left today" only below 10; on 429 the input is disabled and the limit banner is shown; "New chat" with confirm; fixed note "Clario's assistant can make mistakes. Check important facts."; semantic labels "You said: …" / "Clario said: …", "Clario is typing", send tooltip.

**Tests**

| Test | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings (only material.dart deprecation infos) |
| `flutter test` (+14 ChatViewModel/ChatStore, +6 chat widget tests) | 144/144 ✅ |
| Backend `test_api.py` / `test_errors.py` | 24/24 ✅ / 13/13 ✅ |
| `test_functions.py` | 47/47 ✅ |
| `verify_rls_anon.py` | 30/30 ✅ |
| `test_facebook_deletion.py` (without the secret) | 7/7 ✅ |

### 7.2 Step 7b changes

**1. Bubbles cut off on wide screens (bug)**
- The chat column (messages + input) is centred with max width 900 px.
- Each bubble sits in `Row` + `Flexible` + `ConstrainedBox(maxWidth = min(70 % of the column, 640 px))`, so the text always wraps inside the bubble (was: a `Column` child with a width based on the whole screen).
- New `test/chat_layout_test.dart`: a long message on wide desktop (1600 px, 1.0x and 1.3x), phone (390 px, 1.0x and 1.3x) and tablet – the bubble stays inside the column, ≤ 70 % / 640 px, wraps over several lines, no overflow; the column is centred and ≤ 900 px. (The test was written together with the fix; it was not run against the old layout.)

**2. General chat with news knowledge (RAG)** – `chat` Edge Function
- `_shared/news_search.ts`: `needsNews()` (time / news words: today, latest, news, happening, …), `buildQuery()` (keywords without stop words / time words, max 4; none → top headlines), GNews `search` / `top-headlines` (5 articles, 8 s timeout; if several keywords find nothing, retry with 2), title + description + source + url + publishedAt (+ image).
- New table `news_search_cache` (query_key PK, articles jsonb, fetched_at; RLS on, service role only): results reused for 30 minutes per normalized query to protect the 100 requests/day quota. Failures are not cached.
- GNews failure / quota used / key missing → `news_status: "unavailable"`, no sources; the prompt tells the assistant to say live news is unavailable and give only general background.
- Prompt: answer current-event facts ONLY from the numbered articles, cite them as [1], mention dates, say clearly when the articles don't cover the question, never invent sources; today's date is in the prompt.
- Response (backwards compatible): `{ reply, remaining_today, sources?: [{ title, source, url, published_at, description, image, index }], news_status }`. `sources` = the articles the answer cites (all of them if it cites none).
- Test hook: header `x-clario-test: gnews-fail` simulates a GNews failure, honoured only for the throwaway `@example.com` test accounts (it can only make the caller's own answer come without news).
- App: `ChatSource` model; compact source cards under the answer (citation number, title, source · time ago); tap → news detail screen. Articles without model results are analysed there with the same FastAPI endpoints as the feed (`NewsService.analyze`: /classify + /category on "title. description", /clickbait on the title), via an `ArticleAnalyzer` interface.
- **Step 10 note:** retrieval should switch to the Supabase `articles` table (filled by `fetch-news`) instead of calling GNews directly (TODO in `_shared/news_search.ts`).

**3. "Ask about this article" uses the full article**
- New table `article_texts` (article_url PK, text ≤ 12 000 chars, fetched_at; RLS on, service role only).
- `_shared/article_text.ts` (moved out of explain-article, no duplicate): safe download (public hosts only, manual redirects, 8 s, 2 MB) + Readability; `getArticleText(url)` reads the cache or downloads and saves. explain-article now saves the text it extracts; chat loads it (or downloads it) and adds our cached explanation summary (intermediate → beginner → expert) if one exists.
- Prompt: answer from the article text; if the article doesn't cover the question, say so and suggest what to look up; don't invent facts.

**Tests**

| Test | Result |
|---|---|
| `flutter analyze` | 0 errors, 0 warnings (only material.dart deprecation infos) |
| `flutter test` (+6 layout, +1 source cards → detail screen with analysis) | 151/151 ✅ |
| Backend `test_api.py` / `test_errors.py` | 24/24 ✅ / 13/13 ✅ |
| `verify_rls_anon.py` (+8: news_search_cache, article_texts) | 38/38 ✅ |
| `test_facebook_deletion.py` (without the secret) | 7/7 ✅ |
| `test_functions.py` (+2 table checks, +7 chat RAG/article checks) | 53/55 – the 2 news checks (sources, cache hit) wait for the `GNEWS_API_KEY` secret; failure path, non-news question and article full-text (+ control without the text) ✅ |

---

## Step 8 – Better summaries (explain-article)

### 8.1 Step 8 changes

**Speed**
- The "AI summary" card loads **automatically** when the news detail screen opens, at `profiles.preferred_level`
  (default beginner). No tap needed.
- The level the user picks is remembered: saved to `profiles.preferred_level` (column + user UPDATE grant already
  existed since Step 2) and kept in memory, so the next article opens at that level at once
  (`data/services/profile_service.dart`, `LevelPreference` interface for tests).
- After answering, `explain-article` uses `EdgeRuntime.waitUntil` to generate and cache the **other two levels** in the
  background, from the same article text already in memory (from `article_texts`, no second download).
  - The two levels are generated **one after the other**, not in parallel, to reduce load on Gemini (changed after
    approval). The level next to the opened one comes first (beginner → intermediate → expert).
  - Both background levels together cost **one** use. Skipped if the daily limit is reached; refunded if both fail.
  - A level that fails (Gemini 503 / timeout) gets one more try, one at a time. Errors never reach the user.
  - Result: switching level after the first answer is a cache hit (about 0.3 s instead of 10–15 s).
- Loading UI: progressive messages "Reading the article…" → "Writing your summary…" (3 s) → "Almost done…" (9 s)
  plus a static skeleton in the layout of the result (`ExplainLoadingView`).

**Quality (prompt version 3; v2 was the first Step 8 version, v3 = tuned after the evaluation)**
- One shared prompt file: `supabase/functions/_shared/explain_prompts.json`.
  - Read by the Edge Function (`_shared/explain_prompts.ts`) **and** by FastAPI `/explain`
    (`explain_service.py`, same prompt builder and checks, ported to Python).
  - No duplicated prompt text. Step 10 note: a backend deployed without the `supabase/` folder must copy the JSON
    and set `EXPLAIN_PROMPTS_FILE`.
- New field `tldr` (one-sentence headline summary) at every level.
- Targets per level:

| Level | tldr | summary | readability |
|---|---|---|---|
| Beginner | ≤ 20 words | 60–100 words, 1 paragraph | grade 6–8, 8–12-word sentences |
| Intermediate | ≤ 25 words | 120–180 words, 2 paragraphs | grade 9–11 |
| Expert | ≤ 30 words | 200–300 words, 2–3 paragraphs | grade ≥ 12 |

- Faithfulness rule: every number, name, date and quote must appear in the article. Numbers are copied exactly, with
  no new maths.
- Preview only (`based_on: "summary"`): the prompt says so; the summary always ends with "Details are limited because
  only a preview of the article was available." (added by the server if the model leaves it out).
  - The app shows: "Based on the article preview – the full article couldn't be read."
- The card is labelled **"AI summary"** with the note "Generated by AI from the article. Read the full article for
  complete details."
- `article_explanations` has new columns: `prompt_version`, `quality` (`ok` / `flagged`) and `quality_issues`.
  - Migration: `20261209120000_step8_explain_quality.sql`.
  - The cache only counts a row whose `prompt_version` is current, so old (v1) explanations are regenerated on the
    next request.
- New optional response fields: `tldr`, `prompt_version`, `quality`. The old fields are unchanged.

**Automatic quality checks (before caching)**
- Numbers: every number in the output (digits; "1,200" = "1200"; number words in the source such as "three" count)
  must appear in the article text the model was given.
- Length: the summary must be within ±25 % of the level's range, and the tldr ≤ max + 25 %.
  - For preview-only articles only the maximum is checked.
- If a check fails, the server regenerates **once** with a stricter instruction listing the problems. The better
  answer is kept; if it still fails, it is saved with `quality = 'flagged'` and the failed codes.
- Log line `explain_quality`: level, version, based_on, attempts, issue codes, counts, word counts and model.
  It never contains article text or numbers from it.

**Files**
- New:
  - `_shared/explain_prompts.json`, `_shared/explain_prompts.ts`
  - `data/services/profile_service.dart`
  - `test/explain_section_test.dart`
  - `backend/tests/test_explain_prompts.py`
  - `supabase/tests/eval_summaries.py`, `eval_articles.json`, `results/`
- Changed:
  - `explain-article/index.ts`
  - `explain_service.py`, `schemas/explain.py`
  - `news_explanation.dart` (`tldr`, `promptVersion`, `quality`)
  - `explain_viewmodel.dart` (`start()`, remember level), `explain_section.dart`, `app_strings.dart`, `app.dart`
  - `test_functions.py`, `chat_sources_test.dart`

**Known limitation:** if the user switches level while the background generation is still running, that level is
generated twice and costs one more use.

### 8.2 Tests

| Suite | Result |
|---|---|
| `flutter test` (incl. 6 new: auto-load, default beginner, level memory, progressive loading + skeleton, preview notice, model parsing) | 157/157 |
| `flutter analyze` | 0 errors, 0 warnings |
| `backend/tests/test_api.py` / `test_errors.py` | 24/24, 13/13 |
| `backend/tests/test_explain_prompts.py` (new: shared file, prompts, number/length checks, one stricter retry, preview note, old shape) | 16/16 |
| `supabase/tests/test_functions.py` (+4: tldr/prompt_version/quality, background levels cached, expert from cache, background = 1 use) | 59/59 |
| `supabase/tests/verify_rls_anon.py` | 38/38 |
| Web build (`flutter build web --release`) | ✅ |

### 8.3 Summary evaluation (reusable for the report)

**Method**
- 20 real news articles from 8 categories (world, business, technology, science, health, sports, entertainment,
  nation), from a fixed URL list (`supabase/tests/eval_articles.json`, GNews, 8 Dec 2026).
- Script: `supabase/tests/eval_summaries.py`.
  - A throwaway test user calls the deployed `explain-article` function; the user is deleted afterwards.
  - Each run adds a unique URL fragment, so every explanation is freshly generated.
  - Article *i* opens at level *i* mod 3, as the detail screen does, so first-answer times cover all levels. The other
    two levels come from the background job; then all three levels are requested again for cache-hit times.
- Metrics per article and level:
  - Flesch-Kincaid grade and Flesch Reading Ease of the summary (`textstat`)
  - summary length vs the target (±25 %)
  - number faithfulness: % of numbers in the explanation that appear in the article text the model was given
  - time to first answer, and cache-hit time
- Gemini quota care (added after the first runs):
  - **Throttled:** at most 1 Gemini request every 6 s. A first call triggers up to 3 requests (its level plus 2
    background levels), so the next generating call waits 18 s. Cache hits are not throttled.
  - **Backoff** on 503 / 502 / 504 / network errors: 10 s, 20 s, 40 s, then the item is left for the next run.
    429 means the test user's daily limit, so the run stops.
  - **Reuse:** a fixed URL tag (default = prompt version, e.g. `#clario-eval-v3`; `--tag` reuses an older run), so
    explanations already cached on the server come back as free cache hits.
  - **Resumable:** results are saved after every article in `results/eval_state_<tag>.json`. A re-run skips finished
    articles and levels.
  - Tested: re-running on the cached v3 run made 0 Gemini requests (60/60 cache hits, 42 s); a second re-run had
    0 articles to do. Backoff and pacing were tested offline (503, 503, 200 waits 10 s + 20 s; four 503s give up after
    10 + 20 + 40 s; 429 stops the run).
- Outputs:
  - `supabase/tests/results/summary_evaluation.csv` (v3)
  - `summary_evaluation_v2.csv` (first run)
  - `readability_by_level.png`

**Results (averages per level, prompt v3): 20/20 articles completed successfully (all 3 levels) = 60 explanations**

| Level | FK grade (target) | Flesch Reading Ease | Summary words (target) | Within ±25 % | Numbers in source | 1st answer | Cache hit | Flagged |
|---|---|---|---|---|---|---|---|---|
| Beginner | **6.6** (6–8) | 72.3 | 69 (60–100) | 100 % | 100 % | 10.4 s | 0.40 s | 0 |
| Intermediate | **10.9** (9–11) | 46.2 | 134 (120–180) | 100 % | 100 % | 7.4 s | 0.23 s | 0 |
| Expert | **16.6** (≥ 12) | 21.4 | 229 (200–300) | 94 % | 100 % | 9.6 s | 0.31 s | 1 |

- The levels differ clearly: 6.6 < 10.9 < 16.6, with a gap of at least 1.5 grades each (script check PASS).
- The beginner text is easy to read (Flesch 72, "fairly easy"); the expert text is university-level (Flesch 21).

**Prompt tuning (v2 → v3)**
- The first run (v2: **19/20 articles completed**; one failed with Gemini 503) already differed by level, but two
  levels missed their targets:

| Level | v2 FK grade | v3 FK grade |
|---|---|---|
| Beginner | 7.0 | 6.6 |
| Intermediate | 12.6 (too high) | 10.9 |
| Expert | 20.7 (Flesch 4, hard to read) | 16.6 |

- v3 changes:
  - intermediate: sentences of 12–18 words, common words, short explanation of technical terms
  - expert: grade 12–16, sentences of 18–25 words, no stacked clauses
- Bumping the version made the server regenerate all v2 cache rows.

**Limitations**
- Flesch-Kincaid measures sentence and word length, not correctness.
- The number check only covers digits (names and quotes rely on the prompt rule).
- Times depend on Gemini load: the first answer took 2–25 s.
- Gemini errors on 8 Dec 2026 (Edge Function logs): 57 in total.
  - 49 were HTTP 503 "overloaded" (42 Flash-Lite, 7 Flash); 8 were timeouts (3 Flash-Lite, 5 Flash).
  - There were **0** HTTP 429 (rate limit), so the failures were Google's capacity, not our request rate.
  - The server's retry and fallback model recovered most of them: only 1 eval request (v2) and 1 test background
    level failed for the user.
- 2 of the 20 articles (v3) could only be read as a preview (`based_on: summary`). Their summaries are allowed to be
  shorter.

## Step 9 – Comments + moderation

### 9.1 Step 9 changes

**Database (migration `20261209130000_step9_comments_moderation.sql`)**
- `get_comment_authors(uuid[])`: a security-definer function that returns ONLY `id, name, avatar_url`.
  - Only for users who have a comment the caller can see; at most 100 ids.
  - Logged-in users only: anon gets 401, and inside the function `auth.uid()` must not be null.
  - Never returns email or other profile columns.
- `comments.moderation_reason`: users must not read it.
  - The table-level SELECT grant is replaced by column grants: `id, user_id, article_url, body, status, created_at`.
  - Side effect: `select=*` and `return=representation` without a column list now get 403. The app always names its
    columns (comments had no UI before this step); the old test calls were updated.
- `comment_reports` (`comment_id`, `reporter_id`, `reason`), with `unique (comment_id, reporter_id)`.
  - RLS: users insert their own report only, about an approved comment that is not theirs.
  - Users cannot read reports.
  - Trigger: 3 reports set the comment to `flagged` ("Reported by 3 or more users").
- Daily limit of 30 comments per user (`ai_usage` kind `comment`, counted on insert, so deleting a comment does not
  give it back).
  - A BEFORE INSERT trigger raises `PT429`, so PostgREST returns HTTP 429 "You've reached today's limit of 30
    comments. Please try again tomorrow." The app maps PT429 to a limit error.
- Moderation webhook: an AFTER INSERT trigger calls `pg_net` `net.http_post` to `moderate-comment` with header
  `x-webhook-secret`.
  - The secret is read from **Supabase Vault** (`moderation_webhook_secret`), never written in a file.
  - It is asynchronous and wrapped in an exception handler, so it never blocks or slows a comment.
  - Without the Vault secret, comments simply stay approved.
- Realtime: `comments` was added to the `supabase_realtime` publication (RLS and column grants apply).

**Edge Function `moderate-comment`** (verify_jwt off; deployed with `--no-verify-jwt`)
- Rejects requests without the right `x-webhook-secret`: 401, constant-time compare of SHA-256 digests. If the
  function secret is missing, everything is rejected.
- Reads the comment again with the service role; only the id from the payload is trusted.
- Cheap rules first, no AI (all of these flag the comment):
  - more than 2 links
  - banned words or phrases (after simple leetspeak clean-up)
  - 10+ repeated characters, or repeated-word spam
  - the same text 3+ times in 10 minutes by the same user
- Otherwise Gemini (Flash-Lite first, strict JSON schema): hate, harassment, threat, sexual, spam or personal data
  means `flagged` with a short reason.
  - If Gemini fails, the comment stays `approved` and `moderation AI failed` is logged.
- Only a comment that is still `approved` is updated, so a flag from reports is never overwritten.
- Log line `comment_moderated`: id, status, by (rules / ai / ai_failed) and the rule. Never the comment text.

**App (news detail screen, at the end of the page below the AI summary and analysis)**
- `CommentsSection`, `CommentsViewModel`, `CommentService` (`CommentApi` interface for tests) and the `Comment` model.
- "Comments (N)", newest first, 20 at a time with "Show more" (cursor: `created_at` + `id`).
- Each comment shows the avatar or initial, the name ("Clario reader" if no name, "(You)" for own comments), time
  ago and the text.
  - Own comments: delete with a confirm dialog.
  - Others' comments: Report with a confirm dialog, then shown as "Reported".
  - Own hidden comments: "Hidden: this comment may break our community guidelines."
- Input: sanitized and checked with `Validators.comment`; counter from 900 characters (`maxLength` 1000).
  - Post is disabled when the box is empty or busy.
  - `scrollPadding` keeps the box above the keyboard (the screen is a ListView with resizeToAvoidBottomInset).
- Empty state: "No comments yet. Be the first to share your thoughts."
- Live updates: Realtime INSERT events for this article from other users.
  - After 3 s (time for moderation) the comment is fetched again under RLS, so a comment flagged by moderation never
    appears.
- All errors go through the ErrorMapper (PT429 → limit message, the text is kept in the box).

**Delete account / Facebook deletion**
- Comments (`user_id`) and reports (`reporter_id`, and `comment_id` of the user's comments) are removed by
  ON DELETE CASCADE.
- Both functions use `deleteUserCompletely`, so the same applies. Checked in `test_functions.py` (0 rows left).

**Owner setup still needed (moderation only):** the same random secret must be set as the function secret
`MODERATION_WEBHOOK_SECRET` and as the Vault secret `moderation_webhook_secret` (commands are in the Step 9 summary
message). Until then, comments work and stay approved, and the moderation checks in `test_functions.py` show SKIP.

### 9.2 Tests

| Suite | Result |
|---|---|
| `flutter test` (+9 comments: empty state, post disabled when empty, post, counter from 900, delete with confirm, report with confirm, flagged note, limit 429 message, Show more, live insert with flagged one skipped) | 166/166 |
| `flutter analyze` | 0 errors, 0 warnings |
| `supabase/tests/test_functions.py` (+15: post, read with author name, authors function returns only 3 columns, moderation_reason hidden, cannot delete others, delete own, webhook without / with wrong secret → 401, cannot report own, one report per user (409), users cannot read reports, 3 reports → flagged, 30/day → 429, cascade on account deletion) | **77/77** after the owner set the secret (moderation: spam rule, flagged invisible to others, clean comment stays approved, plus the cascade check) |
| `supabase/tests/verify_rls_anon.py` (+6: comment_reports select/insert/update/delete, get_comment_authors, moderate-comment without secret) | 44/44 |
| `test_facebook_deletion.py` | 7/7 |
| backend `test_api.py` / `test_errors.py` / `test_explain_prompts.py` | 24/24, 13/13, 16/16 |
| Web build | ✅ |

### 9.3 Test-script fix: Supabase CLI calls on Windows

- **Problem:** on the owner's PowerShell, `db_number()` silently returned None. The checks then printed `[SKIP] … (Supabase CLI not logged in)`, so the 3 moderation checks and the cascade check never ran.
- **Real cause:** `subprocess.run(text=True)` decodes CLI output with the Windows code page (cp1252). npx can print progress/prompt characters (for example `⠐` = bytes E2 A0 90), and cp1252 cannot decode byte 0x90. Decoding fails in the reader thread (`UnicodeDecodeError: 'charmap' codec can't decode byte 0x90`), stdout comes back empty, and a bare `except` turned that into "not logged in". The CLI itself was logged in and working.
- **Fix:**
  - One `run_cli()` helper with `encoding="utf-8", errors="replace"` and `stdin=DEVNULL`, so npx can never wait for an answer. All 3 `subprocess.run` calls use it, including `eval_summaries.py`. `sys.stdout` is set to UTF-8 too.
  - **SKIP vs FAIL:** a missing precondition (CLI not installed, not logged in, project not linked, secret not set) prints `[SKIP]` with the CLI's own message. Any other error is a `[FAIL]` showing the CLI's error code and message, for example `DbQueryUnexpectedStatusError: … 42P01 relation … does not exist`.
- **Secret check:** names only. The function secret `MODERATION_WEBHOOK_SECRET` and the Vault secret `moderation_webhook_secret` are both reported as present. Values and digests are never printed.

## Step 10a – Deployment preparation (2026-12-09)

Nothing was deployed and no accounts were created. Docker was installed **inside WSL Ubuntu** (`apt install docker.io`, local only) to build and test the image; remove with `sudo apt remove docker.io`.

### 10a.1 Measurements (FastAPI with all 3 models)

Two setups were measured on the same laptop (8 cores). Linux numbers come from the production Docker image in WSL2, using cgroup `memory.current` / `memory.peak`; "anon" is the process's own memory without the file cache. Windows numbers are RSS (working set) of `uvicorn` on Windows.

| | Full ensemble (SVM + LR + LSTM) | Light ensemble (SVM + LR, no TensorFlow) |
|---|---|---|
| Startup until `/health` answers (Linux / Windows) | 47.1 s / 49.0 s | 17.8 s / 16.1 s |
| RAM at idle, Linux cgroup (incl. file cache) | 1,323 MB | 559 MB |
| RAM peak (startup + `/news?analyze=true`, 10 articles), Linux cgroup | **1,801 MB** | **728 MB** |
| Process memory after `/news`, Linux "anon" | 845 MB | 383 MB |
| Windows RSS idle / peak | 875 / 1,458 MB | 312 / 474 MB |
| First `/news?analyze=true` (10 articles, incl. GNews) | 13.9 s | 9.8 s |
| `/classify` per request (warm, Windows) | 205 ms | 18 ms |
| Model files | 238 MB (LSTM 160, Word2Vec 39, category 27, clickbait 5, SVM/LR/features 7) | 78 MB |
| Python dependencies (venv in the image) | 1.9 GB (TensorFlow 1.4 GB) | 441 MB |
| Docker image (uncompressed / compressed) | 3.35 GB / 733 MB | 1.17 GB / 308 MB |

**Accuracy without the LSTM:** the same test split as `train.py` (seed 42, 10,033 rows) was used. The full ensemble reproduces the published 81.51 %, which confirms the split is identical.

| Test set | Accuracy | Precision | Recall | F1 | Short texts (< 30 words, 5,845 rows) |
|---|---|---|---|---|---|
| Full (SVM + LR + LSTM) | **81.51 %** | 82.04 % | 77.94 % | 79.94 % | 74.05 % |
| Light (SVM + LR) | 80.93 % | 81.10 % | 77.77 % | 79.40 % | 73.29 % |
| Difference | −0.58 pt | −0.94 pt | −0.17 pt | −0.54 pt | −0.76 pt |

The two give the same label on 95.85 % of test rows. The light ensemble saves about 1.1 GB of peak RAM (−60 %), about 30 s of startup and 2.2 GB of image. Switch: `FAKE_NEWS_LSTM=false` (env) or `--build-arg WITH_LSTM=false` (image). The default is unchanged (full).

### 10a.2 Free hosts (checked on the official pages on 2026-12-09)

| | Hugging Face Spaces (Docker) | Render free | Google Cloud Run | Railway free |
|---|---|---|---|---|
| RAM / CPU | CPU basic: 16 GB, 2 vCPU | **512 MB, 0.1 CPU** | Up to 4 GiB on 1 vCPU (we would use 2 GiB) | **0.5 GB**, 1 vCPU |
| Free amount | Free hardware, **but** "Gradio and Docker Spaces … require a paid plan to create: PRO for personal accounts" (PRO $9/month) | 750 instance hours/month | Per month: 180,000 vCPU-s, 360,000 GiB-s, 2 M requests (request-based billing) | $5 of usage/month |
| Sleep / cold start | Sleeps "after a period of time if unused" | Spins down after 15 min without traffic; "about one minute" to spin up (plus our model loading) | Scales to 0 (min instances 0). Cold start = our startup: about 47 s full, about 18 s light | Sleeps after 5–10 min without outbound traffic |
| Credit card | — (PRO needs payment) | Not required | **Billing account with card required** (no charge inside the free tier) | Not required |
| Model files | Git + Xet/LFS upload to the Space repo | Docker build from a Git repo (models need Git LFS) | `gcloud run deploy --source .` uploads the folder (`.gcloudignore`), Cloud Build builds the Dockerfile, image goes to Artifact Registry | Docker build from GitHub or CLI upload, image limit 4 GB |
| Public URL | `https://<user>-<space>.hf.space` | `https://<name>.onrender.com` | `https://<service>-<hash>.<region>.run.app` | `https://<name>.up.railway.app` |
| Fits our backend? | ❌ not free any more | ❌ full needs 1.8 GB; light (728 MB peak) also exceeds 512 MB; 0.1 CPU would make startup minutes long | ✅ full ensemble fits with room | ❌ full impossible; light peak 728 MB > 0.5 GB |

Sources: [HF Spaces overview](https://huggingface.co/docs/hub/en/spaces-overview), [HF Docker Spaces](https://huggingface.co/docs/hub/en/spaces-sdks-docker), [HF pricing](https://huggingface.co/pricing), [Render free](https://render.com/docs/free), [Google Cloud free features](https://docs.cloud.google.com/free/docs/free-cloud-features), [Cloud Run memory](https://docs.cloud.google.com/run/docs/configuring/services/memory-limits), [billing settings](https://docs.cloud.google.com/run/docs/configuring/billing-settings), [min instances](https://docs.cloud.google.com/run/docs/configuring/min-instances), [container contract](https://docs.cloud.google.com/run/docs/container-contract), [source deploy](https://docs.cloud.google.com/run/docs/deploying-source-code), [Cloud Build pricing](https://cloud.google.com/build/pricing), [Railway free plan](https://docs.railway.com/pricing/free-plan), [Railway plans](https://docs.railway.com/pricing/plans). The Cloud Run and Artifact Registry pricing pages could not be read automatically, so the free-tier page was used instead.

**Recommendation: Google Cloud Run**, full ensemble, 2 GiB / 1 vCPU, request-based billing, min instances 0, max instances 1.
- It is the only one of the four where the real model fits. 1.8 GB peak in 2 GiB; 4 GiB is possible if needed.
- No sleep penalty beyond our own startup (about 47 s, cold only).
- Free-tier budget: 360,000 GiB-s ÷ 2 GiB = 50 h of active instance time per month, and 180,000 vCPU-s = 50 h. CPU is only billed while requests are processed. With the data-flow plan below (8 batch runs/day + light user traffic), the estimate is about 10–15 h/month, well inside the free tier.
- Cost risks, both small:
  - **Artifact Registry**: 0.5 GB free, but the full image is 733 MB compressed, so about 0.25 GB over (a few cents per month). Keep only the latest image (cleanup policy). The light image (308 MB) would stay fully free.
  - **Cloud Build**: 2,500 free build-minutes/month (e2-standard-2); one build ≈ 10–15 min.
- Protection: a $1 budget alert, and `--max-instances 1`.
- Fallback without a card: none of the others can run the full model for free. The closest is Railway or Render **paid** (about $5–7/month), or the light model on a 1 GB plan.

### 10a.3 Exact account steps (owner)

1. https://console.cloud.google.com → sign in with your Google account → accept the terms.
2. Create a project, for example **clario-fyp**, and write down the **Project ID**.
3. **Billing** → create a billing account (card required, no charge inside the free tier; the $300/90-day trial is optional) → link it to the project.
4. **Billing → Budgets & alerts** → budget **$1** for this project, email alerts at 50 / 90 / 100 %.
5. Install the **Google Cloud CLI** for Windows (https://cloud.google.com/sdk/docs/install), then in a new terminal run `gcloud init` (log in, pick the project) and `gcloud config set run/region europe-west1`. europe-west1 is the closest low-price region to Pakistan; us-central1 also works.
6. Enable the services: `gcloud services enable run.googleapis.com cloudbuild.googleapis.com artifactregistry.googleapis.com secretmanager.googleapis.com`
7. Create the 3 secrets (Secret Manager: 6 versions free). Each `Read-Host` asks for the value without echoing; for the internal token, use the generator below.
   ```powershell
   # FASTAPI_INTERNAL_TOKEN: random, never printed
   $b = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
   -join ($b | % { $_.ToString('x2') }) | gcloud secrets create FASTAPI_INTERNAL_TOKEN --data-file=-
   Remove-Variable b
   # GNEWS_API_KEY / GEMINI_API_KEY: type the value when asked (not shown on screen)
   (Read-Host 'GNEWS key' -AsSecureString | % { [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($_)) }) | gcloud secrets create GNEWS_API_KEY --data-file=-
   (Read-Host 'GEMINI key' -AsSecureString | % { [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($_)) }) | gcloud secrets create GEMINI_API_KEY --data-file=-
   ```
8. Tell me the Project ID and region. Step 10b (after approval) deploys with `gcloud run deploy clario-api --source . --memory 2Gi --cpu 1 --min-instances 0 --max-instances 1 --cpu-boost --set-secrets …` and sets `SUPABASE_URL` / `CORS_ORIGINS` as plain env vars.

### 10a.4 Files prepared

| File | What |
|---|---|
| `Dockerfile` (project root) | Two stages. python:3.12-slim, venv from the **pinned lock**, NLTK data downloaded at build time, **non-root user `app` (uid 1000)**, `PORT` from env (default 8080), `HEALTHCHECK` on `/health` (start period 180 s), one uvicorn worker, `--proxy-headers`. `APP_ENV=production` is set in the image. `--build-arg WITH_LSTM=false` builds the light image (no TensorFlow, no `lstm.keras`). Secrets only at run time. |
| `.dockerignore` (project root) | **Whitelist**: only `backend/app`, the requirement files, `ml/{fake_news,clickbait,category}` code + models and `explain_prompts.json`. Explicitly excludes `.env*`, `tests/`, `results/`, `datasets/`, `__pycache__`, `train.py`/`load_data.py`/`evaluate.py`. Verified: the image contains no `.env`, tests, datasets or results. |
| `.gcloudignore` | The same whitelist for `gcloud run deploy --source .`, so datasets (about 400 MB), the Flutter app and `.env` files are never uploaded. |
| `backend/requirements-prod.txt` | Direct production dependencies, pinned to the versions the models were trained with (e.g. scikit-learn 1.9.1, which must match the pickles), + `pyjwt[crypto]`. No pandas/matplotlib/seaborn. |
| `backend/requirements-prod.lock.txt` | All 52 packages pinned (resolved in python:3.12-slim). The Dockerfile installs this. |
| `backend/requirements-lstm.txt` | `tensorflow-cpu==2.22.0`, `keras==3.15.1`; only for the full image. |
| `backend/app/core/config.py` | `APP_ENV=production` defaults: `ENABLE_DOCS=false` (docs/redoc/openapi off unless `ENABLE_DOCS=true`), `NEWSAPI_ENABLED=false` (the NewsAPI free plan works only on localhost), `REQUIRE_AUTH=true`, `RATE_LIMIT=true`, `CORS_ORIGINS` required. Each can be overridden. `check_production_settings()` stops startup on unsafe settings: token shorter than 32 characters, no auth method, `*` CORS in production. |
| `backend/app/core/security.py` (new) | Auth + rate limits (below). |
| `backend/app/main.py` | App-wide dependencies `require_auth` + `rate_limit`; CORS from the config; docs switch; startup log line with the active settings. |
| `backend/app/services/news_service.py` | NewsAPI is skipped when `NEWSAPI_ENABLED=false`. Users get the normal friendly 502 text; provider details stay in the log. |
| `ml/fake_news/predict.py` | `FAKE_NEWS_LSTM=false` → SVM + LR only, TensorFlow never imported. Default unchanged. |
| `frontend/lib/data/services/news_service.dart` | All 6 FastAPI calls send the Supabase access token (`auth: true`). Ignored locally; required in production. |
| `backend/.env.example` | Production settings documented (placeholders only). |

### 10a.5 Production security (fixes K2) – ON in production, OFF locally

- **Auth (every endpoint except `/health`)**, one of:
  - `X-Internal-Token: <FASTAPI_INTERNAL_TOKEN>` for Edge Functions and the scheduled job. Constant-time compare (`hmac.compare_digest`).
  - `Authorization: Bearer <Supabase user access token>`. The project uses the **new asymmetric signing keys** (JWKS has one ES256 key). Tokens are verified locally against the public JWKS (`/auth/v1/.well-known/jwks.json`), as Supabase recommends for these keys: signature (ES256/RS256 only), `exp`, `iat`, `iss = <SUPABASE_URL>/auth/v1`, `aud = authenticated`, `role = authenticated`, 30 s leeway. No secret and no network call per request.
  - Keys are cached for 10 min. An unknown `kid` re-reads the JWKS at most once per minute; test: 50 forged tokens → 1 download.
  - Failures return 401 "Your session has expired. Please log in again." (the app's existing session-expired handling). If the JWKS can't be loaded, 503.
- **CORS:** only `CORS_ORIGINS` (the app's web origins), methods GET/POST/OPTIONS, headers Authorization/Content-Type/Accept/X-Internal-Token. Mobile apps are not affected by CORS.
- **Rate limits** (sliding 60 s window, per user id, else per client IP from `X-Forwarded-For`; internal calls are exempt):
  - `/classify`, `/clickbait`, `/category`: 90/min (one feed screen = up to 30 calls).
  - `/news`: 20/min.
  - Over the limit: 429 with `Retry-After` and "Too many requests. Please wait a minute and try again."
  - The limits are in-memory, which is fine with `max-instances 1`.
- **Docs off:** `/docs`, `/redoc`, `/openapi.json` → 404 unless `ENABLE_DOCS=true`.

### 10a.6 Tests

| Suite | Result |
|---|---|
| `tests/test_security.py` (new), against the **production Docker image**, 27 checks: /health open; `/`, `/news`, `/classify`, `/clickbait`, `/category`, `/explain` → 401 without a token; wrong internal token, fake JWT, publishable key as bearer, JWT signed by a foreign key → 401; internal token → 200 (`/classify`, `/news` analysed); NewsAPI disabled → friendly 502; **real Supabase user token** (throwaway user) → 200 on the 3 ML endpoints and `/news`; rate limits 90/min and 20/min → 429 + Retry-After; internal token not limited; user deleted; CORS allowed vs other origin; `/docs` and `/openapi.json` → 404 | **27/27** |
| `tests/test_api.py` against the full production image (internal token; NewsAPI checks skipped by design) | **22/22** |
| `tests/test_api.py` against the light production image | **22/22** |
| Container | runs as `app` (uid 1000), Docker health = healthy, not OOM-killed |
| Local development server (no token, NewsAPI on), `test_api.py` / `test_errors.py` / `test_explain_prompts.py` | 24/24, 13/13, 16/16 (unchanged) |
| Flutter `flutter test` / `flutter analyze` | 166/166; 0 errors, 0 warnings |

Note for running containers in WSL: WSL shuts the Ubuntu VM down when no `wsl` session is open, which stops Docker. Keep one session open (for example `wsl -d Ubuntu -- sleep 7200`) while testing.

### 10a.7 Plan: data flow after deployment (not built yet)

**Goal:** the feed no longer calls FastAPI per user. News is fetched on a schedule, analysed once, and stored in Postgres. GNews (100 requests/day) is shared through one budget table.

1. **Table `articles`** (public read for logged-in users, writes by the service role only)
   - Columns: `id` (md5 of url, as today), `url` unique, `title`, `description`, `content`, `image`, `source_name`, `source_url`, `published_at`, `category` (GNews feed category), `country` (null = worldwide), `lang`, `analysis` jsonb (fake news), `clickbait` jsonb, `model_category` jsonb, `fetched_at`.
   - Generated `search tsvector` (`english`, title weighted A, description B) with a GIN index; index on `(category, country, published_at desc)`.
   - Retention: a daily pg_cron job deletes articles older than 14 days. Comments and bookmarks keep the URL, so nothing breaks.
2. **Table `news_feeds`** (what to fetch): `(category, country, every_hours, last_fetched_at)`. Proposed 50 requests/day:
   - Worldwide (no country): `general` every 3 h (8); `world`, `business`, `technology`, `sports` every 6 h (16); `science`, `health`, `entertainment` every 12 h (6) → 30.
   - Pakistan (`pk`, main audience): `general` every 3 h (8); `business`, `sports`, `technology` every 12 h (6) → 14.
   - `us`, `gb`, `in`: `general` every 12 h → 6.
3. **GNews budget table `gnews_budget(day date, bucket text, used int, primary key(day, bucket))`** + `consume_gnews_budget(p_bucket)` (security definer, service role only). It atomically increments only while the bucket limit **and** a total cap are not reached.
   - Buckets: `scheduled` 50, `chat` 25, `on_demand` 20; total cap 95 (5 spare for manual tests).
   - The day is UTC; check when GNews resets its counter.
   - Every GNews call (fetch-news, chat RAG, on-demand) must get `true` first. FastAPI's own `/news` GNews calls (only used on demand) go through the same budget via the Edge Function below, not directly.
4. **Edge Function `fetch-news`**, run by **pg_cron + pg_net every hour at :05**, with the `X-Internal-Token`-style shared secret from Vault, the same pattern as the moderation webhook:
   - Picks the feeds that are due (by `every_hours`).
   - For each: `consume_gnews_budget('scheduled')` → GNews `top-headlines` (max 10).
   - Sends all new articles of the run in **one** request to FastAPI (new internal-only `POST /analyze-batch`, up to 100 articles, runs the 3 models). That means one cold start per run, not per article.
   - Upserts into `articles`. If FastAPI is down, articles are saved without analysis and analysed on the next run.
   - Logs counts only.
5. **Feed in the app:** `NewsService.fetchNews` reads `articles` with supabase-flutter: `category`, `country`, `order published_at desc`, 20 per page, keyset paging as in comments.
   - Same `NewsArticle` model (analysis fields mapped from the jsonb columns). FastAPI `/news` stays as a fallback if the table read fails.
   - Effect: an instant feed, no GNews use per user, and no FastAPI cold start for normal browsing.
6. **Chat RAG** (`_shared/news_search.ts`):
   - First: Postgres full-text search on `articles` (`websearch_to_tsquery('english', keywords)`, last 72 h, `ts_rank` ≥ threshold, top 5).
   - If ≥ 2 relevant hits → answer with them (no GNews).
   - Otherwise → `consume_gnews_budget('chat')` → GNews search as today (30-min cache kept), and the results are also upserted into `articles` (analysed by the next batch run).
   - Budget used up → the existing "live news unavailable" answer.
7. **Countries that aren't scheduled** (the other 26 GNews countries):
   - The app calls a new Edge Function `news-on-demand(category, country)`.
   - If `articles` has rows for that pair fetched within the last 3 h → return them.
   - Otherwise, if `consume_gnews_budget('on_demand')` succeeds → GNews → FastAPI `/analyze-batch` → upsert → return. The pair is then cached for everyone for 3 h.
   - Budget used up → return the newest stored rows for that country (if any), else the worldwide feed with a note "Showing worldwide news – <country> news will be available later today."
   - Search (`q`) uses the same function, with the `on_demand` bucket and a 30-min cache.

## Step 10b – STOPPED (2026-12-10): the demo runs locally

Change of plan: the final demo runs on the laptop (FastAPI on localhost:8000 + web app on localhost:5000).
Nothing was deployed for 10b and nothing in the app uses the prototype.

### 10b-1 feasibility result (prototype only, kept for the report)
- All 3 production models are linear (LinearSVC / Logistic Regression, sigmoid calibration, 3 folds each), so they
  can be converted to lookup tables: `ml/edge_export/export_tables.py` → 19.9 MB (12.7 MB gzip).
- TypeScript port: `supabase/functions/ml-proto/model.ts` (+ `index.ts`, **not deployed**).
- Parity with Python (`ml/edge_export/parity_test.mjs`): **100 % identical labels** on all test sets
  (fake news 10,033 rows, clickbait 6,400, category 20,885) and 50 live GNews articles; max probability
  difference 2e-7; accuracy identical (80.93 / 98.09 / 79.25 %). 3,000 Unicode fuzz texts: also identical.
- Speed (Deno 2.9): about 1 ms per article, 10.6 ms for 10 articles × 3 models. Cold load of all 3 tables
  1.3 s and 35 MB heap (limits: 2 s CPU, 256 MB). That works, but the CPU margin is thin, so models must be loaded lazily.
- Recommendation was GO (with lazy loading); not built because of the deadline.

## Future work (not built)
- **Hosting (10a / Option B):** run the light ensemble inside Supabase (the 10b-1 prototype above), or run FastAPI on Cloud Run
  (10a.3; needs a billing card).
- **News pipeline (10a.7):** an `articles` table filled by a `fetch-news` Edge Function on pg_cron. A shared GNews budget table
  (100/day, split between scheduled fetches, chat and on-demand). The feed reads from Supabase, chat RAG searches the
  articles table first (Postgres full-text search) and only then GNews, and countries outside the schedule are fetched on demand and cached for 3 hours.
- **The Check screen** calls the in-Supabase models.
- **K4:** more tech-news training data.

## Step 11 – Last-day changes (2026-12-10)
- **Impact analysis** (proposal objective): explain prompts v4 (`explain_prompts.json`, shared by explain-article and FastAPI
  /explain) add `impact = {political, economic, social, environmental}`, 1–2 sentences each from the article only, or
  "No clear impact mentioned in the article." It is optional in the response: old cached rows without it still work and the app hides
  the section. The app shows it under the AI summary as "Possible impact" (4 rows: icon + title + text).
  Impact text is included in the numbers-in-source check.
- **K4:** `FakeNewsResult.isUncertain` (confidence < 0.65) → "Uncertain" in neutral grey with a "?" icon on the feed card,
  the detail screen and the Check screen.
- **K5:** chat honours `x-clario-test` only when the function secret `CLARIO_TEST_MODE=true` is set (off by default) AND the
  caller is a test account. test_functions.py checks that the header is ignored when the secret is off; with it on, it runs the
  GNews-failure test.
- **Deployed:** explain-article and chat. **Tests:** Flutter 168/168 (+2 new), test_functions 77/77, backend 24/24, 13/13, 16/16.
  Web app rebuilt.

## Step 12 – Profile + saved articles (2026-12-10)
- **Profile screen:**
  - **Photo:** the uploaded photo, else the Google / Facebook photo, else the first letter of the name. A camera button picks
    an image (`image_picker`, web + Android), max 2 MB, jpg / png / webp checked from the file bytes. It is saved as
    `avatars/<uid>/avatar.<ext>` (upsert, older photos with another extension are removed), and the public URL plus `?v=<time>`
    goes in `profiles.avatar_url`, so the new photo shows at once.
  - **Name:** edit with `Validators.name`; saved to `profiles.name` and the auth metadata, with a "Name updated" message.
  - **Saved articles:** title, source, time saved and image. Tap opens the detail screen, where the 3 models run; each row has a remove button,
    and there is an empty state.
  - **Preferences:** default explanation level (`profiles.preferred_level`) and default news country (`profiles.country` + the
    local setting). The country picker on the News screen saves to the profile too. At login a saved profile country is applied.
  - About, Logout and Delete account are kept. Delete account already removes `avatars/<uid>/`.
- **Google / Facebook users:** the provider photo is shown, and is saved to `profiles.avatar_url` if the user has no photo, so
  commenters see it.
- **Avatars bucket** (migration `20261210100000_step12_public_avatars.sql`): **public read** is the simplest safe option. A
  profile photo is meant to be seen, and uploads, updates and deletes are still only allowed in the user's own folder (2 MB, jpg / png / webp).
  Listing other users' folders is still not allowed.
- **Bookmark icon** on news cards and the article detail: saves or removes the article with a "Saved" / "Removed" snackbar. It uses
  one `BookmarksViewModel`, so the icon state is the same everywhere.
- **Tests:**
  - Flutter: 171/171 (+3 new).
  - test_functions.py: 86/86 (+9 profile checks: bookmarks own rows only, upload own folder only, public read,
    over 2 MB / GIF refused, profile update).
  - Web rebuilt.

## Step 13 – UI/UX polish (2026-12-10)
Visual only: no feature, logic, route or backend changes.
- **Design system in one place:** `lib/core/theme/app_colors.dart` (colours, `AppSpacing` 4/8/12/16/24/32, `AppRadius` 12)
  and `lib/core/theme/app_theme.dart` (type scale and all component themes). Light theme only, no gradients or blobs, flat
  cards with a 1 px border, 48 px buttons, no emoji. `gradient_background.dart` was removed.
- **Palette:** analogous purple scheme (purple = insight/intelligence, fits an AI analysis app), signal colours reserved for
  credibility labels, 60-30-10 rule.
  - Primary dark `#2E1A47` (headers, logo, app bar title, user chat bubble).
  - Action violet `#6D28D9` (buttons, links, selected states).
  - Indigo `#4338CA` (info notices such as "Based on the article preview", used sparingly).
  - Tint `#F3EEFC` (selected nav items and chips, AI summary background).
  - Background `#F8F7FB`, surface `#FFFFFF`, border `#E3E6EB`, text `#111827` / `#4B5563`.
  - Signals only: Real `#15803D`, Fake `#B91C1C`, Clickbait `#B45309`, Uncertain `#6B7280`.
  - All text colours are at least 4.5:1 on white (WCAG AA).
- **Fonts (bundled, SIL OFL, licences in `assets/fonts/`):** Inter for all UI text; Source Serif 4 only for headlines
  (news cards, article title).
- **Logo:** an SVG mark (open "C" plus a violet dot) and wordmark in `assets/brand/` and `report_assets/logo/`. It is used on the splash,
  login/register and the web navigation rail. The favicon, web icons (192/512 + maskable) and Android launcher icons were regenerated
  from it.
- **Layout:** NavigationRail with the logo at widths of 900 px and above, bottom NavigationBar on phones. Social buttons stay brand-correct
  (official Google G, Facebook blue `#1877F2`).
- **Screenshots:** `report_assets/screenshots/web_01..19_*.png` (1280 px) and `phone_01..19_*.png` (390 px). They cover splash, login, forgot,
  register, feed, saved, article detail / AI summary / impact / analysis / comments, search, Ask, Check, profile and preferences.
- **Tests:** Flutter 171/171 (the social button test now expects 48 px); `flutter analyze` shows no errors or warnings (only
  Flutter 3.50 `material.dart` deprecation notes). Web rebuilt.

- **Bug fix (comments):** the comment list showed "You don't have permission to do that." The comment counter used a bare
  `count()` (= `select *`), which includes `moderation_reason` (hidden from users by a column grant), so the database refused
  it (42501). It now counts with `select('id')` (`comment_service.dart`). Flutter 171/171, web rebuilt.

- **Country news in every tab:** GNews' `country` filter is weak for category headlines (Sports + Pakistan gave mostly
  international stories). With a country chosen, Business / Technology / Entertainment / Sports / Science / Health now use
  GNews search `"<Country>" AND (<topic words>)` (`news_service.py`, `COUNTRY_TOPIC_QUERY`), falling back to the normal
  headlines if fewer than 3 results come back. Trending and World are unchanged. Backend tests 24/24 + 13/13 (+1 pytest),
  Docker image rebuilt.

## Final-day plan (demo, 2026-12-11)
1. Start the local backend: `cd backend; python -m uvicorn app.main:app --port 8000`.
2. Serve the web app: `cd frontend/build/web; python -m http.server 5000`, then open `http://localhost:5000`.
3. Demo order: login → feed (badges, Uncertain) → article (AI summary, levels, possible impact, analysis) → save → Ask
   → Check (a fake headline) → profile (photo, saved, preferences).
4. Backup: the screenshots in `report_assets/screenshots/`.
5. Not in the demo: K1 (Facebook on web), reset-password link (needs the email, K3).

## Known issues / backlog

| # | Issue | Status |
|---|---|---|
| K1 | Facebook login on **web** lands on `/#_=_` (Facebook adds `#_=_` to the redirect URL) and the app shows "This page doesn't exist." | Postponed – do not work on it now |
| K2 | FastAPI `/explain` fallback and the ML endpoints (`/classify`, `/clickbait`, `/category`, `/news`) are open to anyone on the network, with no auth. | **Fixed in code (Step 10a)**, active once deployed with `APP_ENV=production`: internal token or Supabase user token, rate limits, CORS allow-list. Off locally. |
| K3 | Supabase built-in email only delivers to organization team members (about 2 emails/hour). | Set up custom SMTP (Brevo or Resend) before the final demo |
| K4 | The fake news model is weak on tech news (a real Notebookcheck "Steam Deck APU" article was marked Fake at 82 %). | **"Uncertain" done (Step 11)**; more tech training data = future work |
| K5 | The `x-clario-test` header (chat) is a test hook in production code. | **Fixed (Step 11)**: works only with the function secret `CLARIO_TEST_MODE=true` (off by default) |
