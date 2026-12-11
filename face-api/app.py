import asyncio
import hmac
import io
import json
import logging
import math
import os
import time
from collections import deque
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Optional

import numpy as np
from fastapi import FastAPI, File, Form, Request, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import JSONResponse
from PIL import Image, ImageOps

BASE_DIR = Path(__file__).resolve().parent
MODEL_PATH = BASE_DIR / "embedder_presentia.keras"
GALLERY_PATH = BASE_DIR / "baseline_gallery.json"

DEFAULT_THRESHOLD = 0.87
DEFAULT_MARGIN = 0.04
EMBEDDING_DIM = 128
TARGET_KEY = "pengguna_sandbox"


def _env_int(name: str, default: int) -> int:
    try:
        return max(1, int(os.environ.get(name, default)))
    except ValueError:
        return default


# Pengamanan dasar. Server ini publik, jadi setiap batas di bawah berlaku sebelum model dijalankan.
API_KEY = os.environ.get("FACE_API_KEY", "").strip()  # wajib; tanpa kunci, /api/* menolak semua permintaan
MAX_UPLOAD_BYTES = _env_int("FACE_API_MAX_UPLOAD_MB", 5) * 1024 * 1024
RATE_PER_MINUTE = _env_int("FACE_API_RATE_PER_MIN", 30)  # per alamat IP
MAX_CONCURRENT = _env_int("FACE_API_MAX_CONCURRENT", 2)  # inferensi bersamaan
QUEUE_WAIT_SECONDS = 20
MAX_IMAGE_SIDE = 1600  # foto diperkecil dulu agar Haar Cascade dan memori tetap ringan

# Tolak "bom dekompresi" (berkas kecil yang mengembang jadi puluhan juta piksel).
MAX_IMAGE_PIXELS = 24_000_000
Image.MAX_IMAGE_PIXELS = MAX_IMAGE_PIXELS

log = logging.getLogger("face-api")


class FaceVerificationEngine:
    """Encapsulates embedder_presentia.keras inference and PresentiaProjek2 scoring logic."""

    def __init__(self, model_path: Path, gallery_path: Path) -> None:
        import cv2
        import tensorflow as tf

        self.cv2 = cv2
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
        cv2 = self.cv2
        img_rgb = load_image_rgb(image_bytes)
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


def load_image_rgb(image_bytes: bytes) -> np.ndarray:
    """Membuka gambar dengan batas piksel, memutar sesuai EXIF, lalu memperkecil sisi terpanjang."""
    img = Image.open(io.BytesIO(image_bytes))  # hanya membaca header, belum mendekode piksel
    if img.width * img.height > MAX_IMAGE_PIXELS:
        raise ValueError("gambar terlalu besar")
    img.draft("RGB", (MAX_IMAGE_SIDE, MAX_IMAGE_SIDE))  # JPEG didekode langsung pada ukuran kecil
    img = ImageOps.exif_transpose(img).convert("RGB")
    img.thumbnail((MAX_IMAGE_SIDE, MAX_IMAGE_SIDE))
    return np.asarray(img)


engine: Optional[FaceVerificationEngine] = None
_inference_slots = asyncio.Semaphore(MAX_CONCURRENT)
_hits: dict[str, deque] = {}


@asynccontextmanager
async def lifespan(_app: FastAPI):
    global engine
    if engine is None:
        engine = FaceVerificationEngine(MODEL_PATH, GALLERY_PATH)
    if not API_KEY:
        log.warning("FACE_API_KEY belum diatur: semua permintaan /api/* akan ditolak.")
    yield


app = FastAPI(
    title="Presentia Face Verification API",
    description="Stateless server-side face embedding and verification API using embedder_presentia.keras.",
    version="1.1.0",
    lifespan=lifespan,
    # Tanpa halaman /docs, /redoc dan /openapi.json di server publik.
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)
# Sengaja tanpa CORS: klien adalah aplikasi Android, jadi situs lain tidak bisa memanggil API dari peramban.


def _refuse(status: int, pesan: str, **extra) -> JSONResponse:
    return JSONResponse(status_code=status, content={"ok": False, "status": "GAGAL", "pesan": pesan, **extra})


def _key_ok(request: Request) -> bool:
    supplied = request.headers.get("x-api-key", "")
    return bool(API_KEY) and hmac.compare_digest(supplied.encode(), API_KEY.encode())


def _rate_limited(ip: str) -> bool:
    now = time.monotonic()
    window = _hits.setdefault(ip, deque())
    while window and now - window[0] > 60:
        window.popleft()
    if len(window) >= RATE_PER_MINUTE:
        return True
    window.append(now)
    if len(_hits) > 10_000:  # buang IP yang sudah lama diam agar memori tidak tumbuh terus
        for stale in [k for k, v in _hits.items() if not v or now - v[-1] > 60]:
            _hits.pop(stale, None)
    return False


@app.middleware("http")
async def guard(request: Request, call_next):
    # Diperiksa sebelum badan permintaan (foto) dibaca.
    if request.url.path.startswith("/api/"):
        if not API_KEY:
            return _refuse(503, "Server belum dikonfigurasi (FACE_API_KEY kosong).")
        if not _key_ok(request):
            return _refuse(401, "Kunci API salah atau belum diisi.")
        ip = request.client.host if request.client else "unknown"
        if _rate_limited(ip):
            return _refuse(429, "Terlalu banyak permintaan. Tunggu sebentar lalu coba lagi.")
        try:
            length = int(request.headers.get("content-length", "0"))
        except ValueError:
            length = 0
        if length > MAX_UPLOAD_BYTES + 64 * 1024:
            return _refuse(413, f"Foto terlalu besar (maksimal {MAX_UPLOAD_BYTES // (1024 * 1024)} MB).")
    return await call_next(request)


async def _read_photo(foto: UploadFile) -> Optional[bytes]:
    data = await foto.read(MAX_UPLOAD_BYTES + 1)
    return None if len(data) > MAX_UPLOAD_BYTES else data


async def _run_model(fn, *args):
    """Menjalankan inferensi di thread terpisah, maksimal MAX_CONCURRENT sekaligus."""
    try:
        await asyncio.wait_for(_inference_slots.acquire(), timeout=QUEUE_WAIT_SECONDS)
    except asyncio.TimeoutError:
        return None, "busy"
    try:
        return await run_in_threadpool(fn, *args), None
    finally:
        _inference_slots.release()


def _parse_embedding(raw: str) -> Optional[np.ndarray]:
    try:
        parsed = json.loads(raw)
        if not isinstance(parsed, list) or len(parsed) != EMBEDDING_DIM:
            return None
        arr = np.asarray([float(v) for v in parsed], dtype=np.float32)
        if not np.all(np.isfinite(arr)):
            return None
        norm = float(np.linalg.norm(arr))
        if norm == 0.0:
            return None
        return arr / norm
    except Exception:
        return None


def _clamp(value: float, low: float, high: float, fallback: float) -> float:
    return fallback if not math.isfinite(value) else max(low, min(high, value))


@app.get("/")
@app.get("/health")
def health(request: Request) -> dict:
    return {
        "status": "ok",
        "model": MODEL_PATH.name,
        "embedding_dim": EMBEDDING_DIM,
        "baseline_identities": len(engine.baseline_gallery) if engine else 0,
        "default_threshold": DEFAULT_THRESHOLD,
        "default_margin": DEFAULT_MARGIN,
        "key_required": True,
        "key_ok": _key_ok(request),
    }


@app.post("/api/embed")
async def embed_face(foto: UploadFile = File(...)):
    t0 = time.perf_counter()
    image_bytes = await _read_photo(foto)
    if image_bytes is None:
        return _refuse(413, f"Foto terlalu besar (maksimal {MAX_UPLOAD_BYTES // (1024 * 1024)} MB).")
    try:
        result, err = await _run_model(engine.extract_embedding, image_bytes)
    except Exception:
        return {"ok": False, "pesan": "Berkas gambar tidak dapat dibaca oleh server."}
    if err == "busy":
        return _refuse(503, "Server sedang sibuk. Coba lagi sebentar.")
    vec, face_count = result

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
    enrolled_embedding: str = Form(..., max_length=8192),
    threshold: float = Form(DEFAULT_THRESHOLD),
    margin: float = Form(DEFAULT_MARGIN),
    use_gallery_margin: bool = Form(True),
):
    t0 = time.perf_counter()
    enrolled = _parse_embedding(enrolled_embedding)
    if enrolled is None:
        return {
            "ok": False,
            "status": "GAGAL",
            "pesan": "Vektor wajah terdaftar tidak valid (harus 128 angka).",
        }

    image_bytes = await _read_photo(foto)
    if image_bytes is None:
        return _refuse(413, f"Foto terlalu besar (maksimal {MAX_UPLOAD_BYTES // (1024 * 1024)} MB).")
    try:
        result, err = await _run_model(engine.extract_embedding, image_bytes)
    except Exception:
        return {"ok": False, "status": "GAGAL", "pesan": "Berkas gambar tidak dapat dibaca oleh server."}
    if err == "busy":
        return _refuse(503, "Server sedang sibuk. Coba lagi sebentar.")
    probe, face_count = result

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

    result = engine.verify(
        probe=probe,
        enrolled=enrolled,
        threshold=_clamp(float(threshold), 0.40, 0.95, DEFAULT_THRESHOLD),
        required_margin=_clamp(float(margin), 0.0, 0.30, DEFAULT_MARGIN),
        use_gallery_margin=use_gallery_margin,
    )
    return {
        "ok": True,
        "face_count": face_count,
        "latency_ms": latency_ms,
        **result,
    }
