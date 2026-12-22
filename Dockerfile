# Clario FastAPI backend (models included). Build from the PROJECT ROOT (the image needs backend/, ml/
# and supabase/functions/_shared/explain_prompts.json; .dockerignore keeps everything else out):
#
#   docker build -t clario-api .                                  # full ensemble (SVM + LR + LSTM)
#   docker build -t clario-api-light --build-arg WITH_LSTM=false .  # light ensemble (SVM + LR), no TensorFlow
#   docker run --rm -p 8080:8080 --env-file <file outside the repo> clario-api
#
# Secrets (GNEWS_API_KEY, GEMINI_API_KEY, FASTAPI_INTERNAL_TOKEN) come from the host's environment at RUN time.
# They are never copied into the image (.env is excluded).

ARG PYTHON_VERSION=3.12

# ---------------------------------------------------------------- 1. dependencies + model files
FROM python:${PYTHON_VERSION}-slim AS build
ARG WITH_LSTM=true
ENV PIP_NO_CACHE_DIR=1 PIP_DISABLE_PIP_VERSION_CHECK=1
WORKDIR /src
COPY backend/requirements-prod.lock.txt backend/requirements-lstm.txt ./
RUN python -m venv /opt/venv \
 && /opt/venv/bin/pip install -r requirements-prod.lock.txt \
 && if [ "$WITH_LSTM" = "true" ]; then /opt/venv/bin/pip install -r requirements-lstm.txt; fi
# NLTK data for the fake news preprocessing (no downloads at run time)
RUN /opt/venv/bin/python -m nltk.downloader -q -d /opt/nltk_data stopwords wordnet omw-1.4
COPY ml/ /app/ml/
RUN if [ "$WITH_LSTM" != "true" ]; then rm -f /app/ml/fake_news/models/lstm.keras; fi

# ---------------------------------------------------------------- 2. runtime image
FROM python:${PYTHON_VERSION}-slim
ARG WITH_LSTM=true
ENV PATH=/opt/venv/bin:$PATH \
    PYTHONUNBUFFERED=1 PYTHONDONTWRITEBYTECODE=1 \
    NLTK_DATA=/opt/nltk_data \
    TF_CPP_MIN_LOG_LEVEL=3 \
    APP_ENV=production \
    FAKE_NEWS_LSTM=${WITH_LSTM} \
    PORT=8080

# Non-root user (uid 1000 also matches Hugging Face Spaces)
RUN useradd --create-home --uid 1000 app
COPY --from=build /opt/venv /opt/venv
COPY --from=build /opt/nltk_data /opt/nltk_data
COPY --from=build --chown=root:root /app/ml /app/ml
COPY --chown=root:root supabase/functions/_shared/explain_prompts.json /app/supabase/functions/_shared/explain_prompts.json
COPY --chown=root:root backend/app /app/backend/app

USER app
WORKDIR /app/backend
EXPOSE 8080

# Docker / Render / Railway use this; Cloud Run uses its own startup probe on $PORT.
HEALTHCHECK --interval=30s --timeout=5s --start-period=180s --retries=3 \
  CMD python -c "import os,urllib.request; urllib.request.urlopen('http://127.0.0.1:%s/health' % os.environ.get('PORT','8080'), timeout=4)"

# PORT comes from the host (Cloud Run / Render / Railway set it). One worker: the models are loaded once.
CMD ["sh", "-c", "exec uvicorn app.main:app --host 0.0.0.0 --port ${PORT:-8080} --workers 1 --proxy-headers --forwarded-allow-ips='*' --no-server-header"]
