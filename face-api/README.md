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

- `GET /health` — server status, model name, baseline gallery count (`8`), default threshold (`0.87`), default margin (`0.04`).
- `POST /api/embed` (`multipart/form-data`: `foto`) — detects largest face (OpenCV Haar Cascade + 10% inward trim), resizes to `224x224`, returns 128-D L2-normalized embedding.
- `POST /api/verify` (`multipart/form-data`: `foto`, `enrolled_embedding`, `threshold`, `margin`, `use_gallery_margin`) — runs dot-product cosine similarity against the user's enrolled embedding + 8 baseline identities with PresentiaProjek2's top-2 margin check (`best_score >= threshold` and `best_score - second_score >= 0.04`).
