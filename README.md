# Presentia Demo

A separate copy of the Presentia app, for demonstrations and the team's face tests only.

This repo also holds two related projects:

- [`face-sandbox/`](face-sandbox/README.md): "Presentia Face Sandbox", a Flutter app for testing the face
  recognition team's `embedder_presentia` model on the phone (TFLite) and through the web API.
- [`face-api/`](face-api/README.md): the web API for that model (FastAPI + Caddy, Docker), protected by an
  API key and request limits.

- No database: Firebase is removed entirely. The only network use is the CARTO map tiles
  (and Google Maps directions when the user taps them).
- Android app ID `id.presentia.demo`, label "Presentia Demo", so it installs next to the real app.
- The login screen is replaced by **Pengaturan demo**:
  - **Lokasi saat presensi:** inside the radius (Proyek Kalasan sits at the phone's position) or outside it
    (Proyek Kalasan sits about 1.1 km away). Kantor Sleman is always about 3 km away.
  - **Data awal:** empty, or sample records (attendance with late, offline, emergency and site-move
    entries; izin, sakit, lembur and absen darurat requests in every status; a past employer; team
    requests waiting for approval; four crew members with three weeks of crew sheets).
  - **Lewati perekaman wajah:** on, attendance scans check liveness only and accept any face; off, the
    automatic "Kenali wajah Anda" registration runs first and scans must match it.
  - **Aktifkan semua menu:** makes the account a supervisor (Persetujuan, Tim saya) and a mandor (Kru Saya).
- Everything entered during a session (attendance, requests, crew sheets, face data) lives only in
  memory. **Keluar** in Profil ends the session; the next session starts again from the same defaults.
  Only the four settings are remembered on the phone.

- **Ambang skor wajah:** a slider (0.40–0.85, default 0.62) on Pengaturan demo. It applies when face
  registration is not skipped, and the attendance scan then shows its score.
- **Uji wajah lintas perangkat** (version 1.1.0), opened from Pengaturan demo → Alat uji. It tests
  whether a face registered on one phone is recognised on another:
  - register faces automatically, the same way as "Kenali wajah Anda";
  - move them to another phone with a QR code, or as a `.pft` file through the share menu;
  - run genuine and impostor scans, tagged with the lighting;
  - see results per phone pair (false rejects, false accepts, lowest genuine and highest impostor
    score), recomputed live when the threshold moves;
  - export every scan as a CSV file.

  Test data is kept on the phone (SharedPreferences) until "Hapus semua data uji", and is never sent
  anywhere except where the user shares a file. Code is in `lib/facetest/`; tests are in
  `test/face_test_test.dart`. The `.pft` file / QR format is documented in
  [`docs/PFT_FORMAT.md`](docs/PFT_FORMAT.md).

Code: `lib/data/demo_settings.dart`, `demo_seed.dart` (accounts, projects and sample data),
`demo_repository.dart` (in-memory data), `session.dart`, `lib/screens/demo_settings_screen.dart`,
`lib/services/face_store.dart` (in-memory face vectors). Tests: `test/demo_test.dart`.

Build and install (keep the release build: debug builds are slow at face detection):

```
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```
