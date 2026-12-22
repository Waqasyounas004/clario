# Clario

AI-powered news analysis app (FYP, COMSATS University Islamabad, Lahore Campus).

- `frontend/` – Flutter app (Android and web, MVVM with Provider)
- `backend/` – FastAPI service: live news (GNews) and the ML models (`/news`, `/classify`, `/clickbait`, `/category`)
- `ml/` – training code for the fake news, clickbait and category models
- `supabase/` – database migrations, Row Level Security and Edge Functions (Gemini explanations, chatbot, moderation)

## Not included in this repository

- **Keys and secrets:** copy `backend/.env.example` to `backend/.env` and `frontend/.env.example` to `frontend/.env`, then add your own keys.
- **Datasets and trained models** (too large for GitHub): download the datasets listed in `ml/README.md` into `datasets/`, then train with `python ml/<model>/train.py`.

## Run

```bash
# Backend (Docker)
docker build -t clario-api . && docker run -p 8000:8080 --env-file backend/.env clario-api

# Frontend
cd frontend
flutter run -d chrome --web-port 5000
```
