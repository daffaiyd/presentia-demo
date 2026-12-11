# Presentia Face Sandbox

A standalone Flutter sandbox app created inside `presentia-demo/face-sandbox` solely to test integrating the other team's face embedding model (`C:\Projects\PresentiaProjek2\embedder_presentia.keras`, converted to `assets/models/embedder_presentia.tflite`) into Presentia's `collab-face-recognition` workflow.

## Features

- **Presentia Look & Theme:** Matches the `collab-face-recognition` branch (`Inter` typography, light/dark color scheme, and light-teal `#E2F0EE` viewfinder instruction pill).
- **Regular Presentia Face Registration (`Kenali wajah Anda`):** Automatic 3-step liveness capture (`Lihat lurus ke kamera` -> `Kedipkan mata perlahan` -> `Tolehkan kepala perlahan`) storing a 4-vector template (`[mean, sample_1, sample_2, sample_3]`).
- **Gated Verification Controls:** The 3 face verification buttons remain hidden until a face is registered and disappear immediately when the registered face is cleared.
- **3 Verification Modes:**
  1. **Verifikasi Standar Presentia:** Regular Presentia viewfinder with strengthened 4-step random liveness detection and automatic capture.
  2. **Kamera Manual (Tanpa Liveness):** Presentia viewfinder with a manual shutter button and no liveness detection.
  3. **Unggah Gambar Manual:** Pick an image from device storage/gallery and verify it using the same ML Kit + TFLite pipeline.
- **Threshold Slider & Clear Data:** Live cosine threshold slider (`0.40` to `0.95`, default `0.75`) and **Hapus Wajah Terdaftar** button.
- **Web API tab:** enter the server URL and the **Kunci API** (the server's `FACE_API_KEY`, sent as `X-API-Key`), then
  **Simpan & Cek Koneksi**. The tab stays locked until `/health` confirms the key. Both values are kept on the phone.
  See [`../face-api/README.md`](../face-api/README.md) for the server's limits.

The Web API PDF below was written before the API key and limits were added (2026-12-11).

## Integration Documentation

- Bahasa Indonesia (Lokal TFLite): [`docs/Dokumentasi_Integrasi_Presentia_Face_Sandbox.pdf`](docs/Dokumentasi_Integrasi_Presentia_Face_Sandbox.pdf)
- Bahasa Indonesia (Web API FastAPI): [`docs/Dokumentasi_Integrasi_Web_API_Presentia_Face_Sandbox.pdf`](docs/Dokumentasi_Integrasi_Web_API_Presentia_Face_Sandbox.pdf)
- English (original): [`docs/Integration_Documentation_Presentia_Face_Sandbox.pdf`](docs/Integration_Documentation_Presentia_Face_Sandbox.pdf)

## Build & Test

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi --target-platform android-arm64
```
