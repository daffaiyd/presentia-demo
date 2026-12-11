"""Tes pengamanan face-api tanpa TensorFlow: model diganti mesin palsu, alur HTTP tetap asli.

Jalankan dari folder face-api:
  uv run --with fastapi --with python-multipart --with numpy --with pillow --with httpx --with pytest pytest -q tests
"""
import io
import json
import os
import sys
from pathlib import Path

import numpy as np
import pytest
from PIL import Image

os.environ["FACE_API_KEY"] = "kunci-uji"
os.environ["FACE_API_MAX_UPLOAD_MB"] = "1"
os.environ["FACE_API_RATE_PER_MIN"] = "1000"
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import app as face_app  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

KEY = {"X-API-Key": "kunci-uji"}


class FakeEngine:
    """Membuka gambar lewat jalur yang sama dengan server asli, lalu mengembalikan vektor tetap."""

    baseline_gallery = {"karyawan_1": np.eye(128, dtype=np.float32)[1]}

    def extract_embedding(self, image_bytes):
        face_app.load_image_rgb(image_bytes)
        return np.eye(128, dtype=np.float32)[0], 1

    verify = face_app.FaceVerificationEngine.verify


@pytest.fixture(autouse=True)
def setup():
    face_app.engine = FakeEngine()
    face_app.API_KEY = "kunci-uji"
    face_app.RATE_PER_MINUTE = 1000
    face_app._hits.clear()
    yield


client = TestClient(face_app.app)


def jpeg(w=320, h=240) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (w, h), (120, 90, 60)).save(buf, "JPEG")
    return buf.getvalue()


def embed(headers=KEY, data=None):
    return client.post("/api/embed", headers=headers, files={"foto": ("f.jpg", data or jpeg(), "image/jpeg")})


def verify(emb, headers=KEY, **form):
    fields = {"enrolled_embedding": json.dumps(emb), **form}
    return client.post("/api/verify", headers=headers, data=fields, files={"foto": ("f.jpg", jpeg(), "image/jpeg")})


def test_health_is_open_and_reports_whether_the_key_is_right():
    r = client.get("/health")
    assert r.status_code == 200 and r.json()["status"] == "ok"
    assert r.json()["key_ok"] is False
    assert client.get("/health", headers={"X-API-Key": "salah"}).json()["key_ok"] is False
    assert client.get("/health", headers=KEY).json()["key_ok"] is True


def test_api_requires_the_key():
    assert embed(headers={}).status_code == 401
    assert embed(headers={"X-API-Key": "salah"}).status_code == 401
    r = embed()
    assert r.status_code == 200 and r.json()["ok"] is True and len(r.json()["embedding"]) == 128


def test_api_refuses_everything_when_no_key_is_configured():
    face_app.API_KEY = ""
    assert embed().status_code == 503
    assert embed(headers={"X-API-Key": ""}).status_code == 503


def test_rate_limit_per_ip():
    face_app.RATE_PER_MINUTE = 3
    codes = [embed().status_code for _ in range(5)]
    assert codes == [200, 200, 200, 429, 429]


def test_oversized_upload_is_refused():
    big = os.urandom(1024 * 1024 + 200 * 1024)
    r = embed(data=big)
    assert r.status_code == 413


def test_decompression_bomb_is_refused():
    buf = io.BytesIO()
    Image.new("L", (6000, 6000), 0).save(buf, "PNG")  # 36 juta piksel, hanya puluhan KB
    data = buf.getvalue()
    assert len(data) < 1024 * 1024
    r = embed(data=data)
    assert r.status_code == 200 and r.json()["ok"] is False


def test_large_photo_is_downscaled():
    arr = face_app.load_image_rgb(jpeg(4000, 3000))
    assert max(arr.shape[:2]) <= face_app.MAX_IMAGE_SIDE


def test_verify_validates_inputs():
    good = [1.0] + [0.0] * 127
    r = verify(good)
    assert r.status_code == 200 and r.json()["matched"] is True
    assert verify([float("nan")] * 128).json()["ok"] is False
    assert verify([1.0] * 5).json()["ok"] is False
    # Ambang bukan angka berhingga -> memakai nilai bawaan, bukan error.
    r = verify(good, threshold="nan", margin="inf")
    assert r.status_code == 200 and r.json()["threshold"] == face_app.DEFAULT_THRESHOLD
    assert verify(good, headers={}).status_code == 401


def test_no_public_docs_and_no_cors():
    for path in ("/docs", "/redoc", "/openapi.json"):
        assert client.get(path).status_code == 404
    r = client.options("/api/embed", headers={"Origin": "https://contoh.id", "Access-Control-Request-Method": "POST", **KEY})
    assert "access-control-allow-origin" not in r.headers
