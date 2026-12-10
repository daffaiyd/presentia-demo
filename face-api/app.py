import io
import json
import os
import time
from pathlib import Path
from typing import Optional

import cv2
import numpy as np
from fastapi import FastAPI, File, Form, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from PIL import Image, ImageOps
import tensorflow as tf

BASE_DIR = Path(__file__).resolve().parent
MODEL_PATH = BASE_DIR / "embedder_presentia.keras"
GALLERY_PATH = BASE_DIR / "baseline_gallery.json"

DEFAULT_THRESHOLD = 0.87
DEFAULT_MARGIN = 0.04
EMBEDDING_DIM = 128
TARGET_KEY = "pengguna_sandbox"

app = FastAPI(
    title="Presentia Face Verification API",
    description="Stateless server-side face embedding and verification API using embedder_presentia.keras.",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["*"],
)


class FaceVerificationEngine:
    """Encapsulates embedder_presentia.keras inference and PresentiaProjek2 scoring logic."""

    def __init__(self, model_path: Path, gallery_path: Path) -> None:
        self.embedder = tf.keras.models.load_model(str(model_path))
        cascade_path = cv2.data.haarcascades + "haarcascade_frontalface_default.xml"
        self.detector = cv2.CascadeClassifier(cascade_path)
        self.baseline_gallery = self._load_gallery(gallery_path)

    @staticmethod
    def _load_gallery(path: Path) -> dict[str, np.ndarray]:
        if not path.exists():
            return {}
        raw = json.loads(path.read_text(encoding="utf-8"))
        gallery: dict[str, np.ndarray] = {}
        for name, vec in raw.items():
            arr = np.asarray(vec, dtype=np.float32)
            norm = float(np.linalg.norm(arr))
            if arr.shape == (EMBEDDING_DIM,) and norm > 0.0:
                gallery[name] = arr / norm
        return gallery

    def extract_embedding(self, image_bytes: bytes) -> tuple[Optional[np.ndarray], int]:
        """Detect largest face via Haar Cascade, trim 10% inward, resize to 224x224, embed."""
        img_pil = ImageOps.exif_transpose(Image.open(io.BytesIO(image_bytes))).convert("RGB")
        img_rgb = np.asarray(img_pil)
        img_gray = cv2.cvtColor(img_rgb, cv2.COLOR_RGB2GRAY)

        faces = self.detector.detectMultiScale(
            img_gray,
            scaleFactor=1.2,
            minNeighbors=5,
            minSize=(80, 80),
        )
        if len(faces) == 0:
            return None, 0

        (x, y, w, h) = max(faces, key=lambda rect: int(rect[2]) * int(rect[3]))
        pad_w, pad_h = int(w * 0.1), int(h * 0.1)
        face_crop = img_rgb[y + pad_h : y + h - pad_h, x + pad_w : x + w - pad_w]
        if face_crop.size == 0:
            return None, int(len(faces))

        resized = cv2.resize(face_crop, (224, 224))
        batch = np.expand_dims(np.asarray(resized, dtype=np.float32), axis=0)
        vec = np.asarray(self.embedder.predict(batch, verbose=0)[0], dtype=np.float32)
        norm = float(np.linalg.norm(vec))
        if norm > 0.0:
            vec = vec / norm
        return vec, int(len(faces))

    def verify(
        self,
        probe: np.ndarray,
        enrolled: np.ndarray,
        threshold: float = DEFAULT_THRESHOLD,
        required_margin: float = DEFAULT_MARGIN,
        use_gallery_margin: bool = True,
    ) -> dict:
        """Apply PresentiaProjek2 cosine dot-product & top-2 margin verification rule."""
        target_score = float(np.dot(probe, enrolled))

        if not use_gallery_margin or not self.baseline_gallery:
            matched = target_score >= threshold
            return {
                "matched": matched,
                "status": "VALID" if matched else "DITOLAK",
                "score": round(target_score, 4),
                "target_score": round(target_score, 4),
                "best_match": TARGET_KEY if matched else "unknown",
                "best_score": round(target_score, 4),
                "second_match": None,
                "second_score": 0.0,
                "margin": round(target_score, 4),
                "required_margin": 0.0,
                "threshold": round(threshold, 4),
                "reason": None if matched else "SKOR_DI_BAWAH_AMBANG",
            }

        pool = {**self.baseline_gallery, TARGET_KEY: enrolled}
        scored = sorted(
            ((name, float(np.dot(probe, ref_vec))) for name, ref_vec in pool.items()),
            key=lambda item: item[1],
            reverse=True,
        )
        best_match, best_score = scored[0]
        second_match, second_score = scored[1] if len(scored) > 1 else (None, 0.0)
        margin = best_score - second_score

        is_target_top = best_match == TARGET_KEY
        meets_threshold = best_score >= threshold
        meets_margin = margin >= required_margin
        matched = is_target_top and meets_threshold and meets_margin

        reason = None
        if not is_target_top:
            reason = f"LEBIH_MIRIP_{best_match.upper()}"
        elif not meets_threshold:
            reason = "SKOR_DI_BAWAH_AMBANG"
        elif not meets_margin:
            reason = "MARGIN_TERLALU_TIPIS"

        return {
            "matched": matched,
            "status": "VALID" if matched else "DITOLAK",
            "score": round(target_score, 4),
            "target_score": round(target_score, 4),
            "best_match": best_match,
            "best_score": round(best_score, 4),
            "second_match": second_match,
            "second_score": round(second_score, 4),
            "margin": round(margin, 4),
            "required_margin": round(required_margin, 4),
            "threshold": round(threshold, 4),
            "reason": reason,
        }


engine = FaceVerificationEngine(MODEL_PATH, GALLERY_PATH)


def _parse_embedding(raw: str) -> Optional[np.ndarray]:
    try:
        parsed = json.loads(raw)
        if not isinstance(parsed, list) or len(parsed) != EMBEDDING_DIM:
            return None
        arr = np.asarray([float(v) for v in parsed], dtype=np.float32)
        norm = float(np.linalg.norm(arr))
        if norm == 0.0:
            return None
        return arr / norm
    except Exception:
        return None


@app.get("/")
@app.get("/health")
def health() -> dict:
    return {
        "status": "ok",
        "model": MODEL_PATH.name,
        "embedding_dim": EMBEDDING_DIM,
        "baseline_identities": len(engine.baseline_gallery),
        "default_threshold": DEFAULT_THRESHOLD,
        "default_margin": DEFAULT_MARGIN,
    }


@app.post("/api/embed")
async def embed_face(foto: UploadFile = File(...)) -> dict:
    t0 = time.perf_counter()
    image_bytes = await foto.read()
    try:
        vec, face_count = engine.extract_embedding(image_bytes)
    except Exception:
        return {"ok": False, "pesan": "Berkas gambar tidak dapat dibaca oleh server."}

    latency_ms = int((time.perf_counter() - t0) * 1000)
    if vec is None:
        return {
            "ok": False,
            "face_count": face_count,
            "latency_ms": latency_ms,
            "pesan": "Wajah tidak terdeteksi pada gambar. Pastikan wajah menghadap kamera dengan cahaya cukup.",
        }

    return {
        "ok": True,
        "embedding": [round(float(x), 6) for x in vec.tolist()],
        "face_count": face_count,
        "latency_ms": latency_ms,
    }


@app.post("/api/verify")
async def verify_face(
    foto: UploadFile = File(...),
    enrolled_embedding: str = Form(...),
    threshold: float = Form(DEFAULT_THRESHOLD),
    margin: float = Form(DEFAULT_MARGIN),
    use_gallery_margin: bool = Form(True),
) -> dict:
    t0 = time.perf_counter()
    enrolled = _parse_embedding(enrolled_embedding)
    if enrolled is None:
        return {
            "ok": False,
            "status": "GAGAL",
            "pesan": "Vektor wajah terdaftar tidak valid (harus 128 angka).",
        }

    image_bytes = await foto.read()
    try:
        probe, face_count = engine.extract_embedding(image_bytes)
    except Exception:
        return {"ok": False, "status": "GAGAL", "pesan": "Berkas gambar tidak dapat dibaca oleh server."}

    latency_ms = int((time.perf_counter() - t0) * 1000)
    if probe is None:
        return {
            "ok": False,
            "status": "DITOLAK",
            "reason": "WAJAH_TIDAK_TERDETEKSI",
            "face_count": face_count,
            "latency_ms": latency_ms,
            "pesan": "Wajah tidak terdeteksi di kamera. Posisikan wajah tepat menghadap layar.",
        }

    clamped_threshold = max(0.40, min(0.95, float(threshold)))
    clamped_margin = max(0.0, min(0.30, float(margin)))
    result = engine.verify(
        probe=probe,
        enrolled=enrolled,
        threshold=clamped_threshold,
        required_margin=clamped_margin,
        use_gallery_margin=use_gallery_margin,
    )
    return {
        "ok": True,
        "face_count": face_count,
        "latency_ms": latency_ms,
        **result,
    }
