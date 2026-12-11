---
title: Presentia Face Verification API
emoji: 🪪
colorFrom: green
colorTo: teal
sdk: docker
app_port: 7860
pinned: false
---

# Presentia Face Verification API

Stateless FastAPI server wrapping `embedder_presentia.keras` (`MobileNetV2` 224x224 -> 128-D) for server-side face verification in Presentia Face Sandbox.

## Endpoints

- `GET /health` — server status, model name, baseline gallery count (`8`), default threshold (`0.87`), default margin (`0.04`), and `key_ok` (whether the `X-API-Key` header sent was right). Open to everyone.
- `POST /api/embed` (`multipart/form-data`: `foto`) — detects largest face (OpenCV Haar Cascade + 10% inward trim), resizes to `224x224`, returns 128-D L2-normalized embedding.
- `POST /api/verify` (`multipart/form-data`: `foto`, `enrolled_embedding`, `threshold`, `margin`, `use_gallery_margin`) — runs dot-product cosine similarity against the user's enrolled embedding + 8 baseline identities with PresentiaProjek2's top-2 margin check (`best_score >= threshold` and `best_score - second_score >= 0.04`).

## Protection

The server is public, so every `/api/*` request is checked before the photo is read:

- **API key:** the `X-API-Key` header must equal `FACE_API_KEY` (401 otherwise). With no key configured, the
  server refuses every `/api/*` request (503), and `docker compose` refuses to start.
- **Rate limit:** 30 requests per minute per IP (`FACE_API_RATE_PER_MIN`, 429 when exceeded). The client IP
  comes from Caddy (`--proxy-headers`); port 7860 is only reachable inside the Docker network.
- **Size limits:** 5 MB per photo (`FACE_API_MAX_UPLOAD_MB`; Caddy also stops bodies over 6 MB), at most
  24 million pixels, and photos are shrunk to 1600 px on the longest side before detection.
- **Load:** at most 2 inferences at once (`FACE_API_MAX_CONCURRENT`), run off the event loop; a request that
  waits more than 20 s gets 503. The container is capped at 1.2 GB RAM and 1.5 CPUs.
- No `/docs`, `/redoc` or `/openapi.json`, and no CORS, so web pages on other sites can't call the API.

The result is still only as trustworthy as the phone that sends it: the phone supplies the enrolled vector
and the threshold. That's fine for the sandbox, but not a design for real attendance.

## Deploy

```bash
cp .env.example .env              # then put a random key in FACE_API_KEY, e.g. openssl rand -base64 32
docker compose up -d --build
```

Give the same key to the sandbox app (Web API tab → **Kunci API**). Never commit `.env`.

## Tests

The tests replace the model with a stand-in, so they don't need TensorFlow:

```bash
uv run --no-project --with fastapi --with python-multipart --with numpy --with pillow --with httpx --with pytest pytest -q tests
```
