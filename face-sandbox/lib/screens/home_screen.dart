import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/sandbox_store.dart';
import '../services/face_recognition.dart';
import '../widgets/common.dart';
import 'face_enroll_screen.dart';
import 'face_scan_screen.dart';
import 'face_shutter_verify_screen.dart';
import 'face_upload_verify_screen.dart';

/// Halaman tab sandbox untuk mode Lokal (on-device TFLite) atau mode Web API (server FastAPI).
class HomeScreen extends StatefulWidget {
  final VerificationBackend backend;
  const HomeScreen({super.key, this.backend = VerificationBackend.onDevice});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _urlCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();
  bool _urlInitialized = false;
  bool _keyInitialized = false;

  bool get _isApi => widget.backend == VerificationBackend.webApi;

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  String _formatTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  Future<void> _saveAndCheckUrl(BuildContext context) async {
    final store = context.read<SandboxStore>();
    final raw = _urlCtrl.text.trim();
    if (!ApiFaceRecognition.isValidBaseUrl(raw)) {
      showSnack(context, 'URL server harus diawali https:// atau http://');
      return;
    }
    if (_keyCtrl.text.trim().isEmpty) {
      showSnack(context, 'Isi kunci API dari pengelola server.');
      return;
    }
    await store.setApiUrl(raw);
    await store.setApiKey(_keyCtrl.text);
    final info = await store.checkApiHealth();
    if (!context.mounted) return;
    if (info.ok) {
      showSnack(context, 'Terhubung ke server (${info.latencyMs ?? 0} ms).');
    } else {
      showSnack(context, info.error ?? 'Gagal terhubung ke server.');
    }
  }

  Future<void> _openEnroll(BuildContext context, {required bool isUpdate}) async {
    final store = context.read<SandboxStore>();
    if (_isApi && !store.isApiServerReady) {
      showSnack(context, 'Server Web API belum siap. Tekan "Simpan & Cek Koneksi" terlebih dahulu.');
      return;
    }
    if (!context.mounted) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FaceEnrollScreen(isUpdate: isUpdate, backend: widget.backend),
      ),
    );
    if (saved == true && context.mounted) {
      showSnack(context, isUpdate ? 'Data wajah berhasil diperbarui.' : 'Wajah berhasil didaftarkan.');
    }
  }

  Future<void> _confirmClearFace(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Hapus wajah terdaftar?'),
        content: Text(
          _isApi
              ? 'Vektor wajah terdaftar untuk mode Web API dan riwayat uji sesi ini akan dihapus.'
              : 'Templat wajah lokal dan riwayat uji sesi ini akan dihapus. Anda perlu mendaftar ulang untuk menguji verifikasi.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text('Hapus', style: TextStyle(color: AppColors.red)),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await context.read<SandboxStore>().clearTemplate(backend: widget.backend);
      if (context.mounted) showSnack(context, 'Data wajah terdaftar telah dihapus.');
    }
  }

  void _cycleTheme(BuildContext context) {
    final tc = context.read<ThemeController>();
    final next = switch (tc.mode) {
      ThemeMode.system => ThemeMode.light,
      ThemeMode.light => ThemeMode.dark,
      ThemeMode.dark => ThemeMode.system,
    };
    tc.setMode(next);
  }

  IconData _themeIcon(ThemeMode m) => switch (m) {
        ThemeMode.light => Icons.light_mode_outlined,
        ThemeMode.dark => Icons.dark_mode_outlined,
        ThemeMode.system => Icons.brightness_auto_outlined,
      };

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    final store = context.watch<SandboxStore>();
    final themeCtrl = context.watch<ThemeController>();

    if (_isApi && !_urlInitialized && store.apiUrl.isNotEmpty) {
      _urlCtrl.text = store.apiUrl;
      _urlInitialized = true;
    }
    if (_isApi && !_keyInitialized && store.apiKey.isNotEmpty) {
      _keyCtrl.text = store.apiKey;
      _keyInitialized = true;
    }

    final hasFace = store.hasFaceFor(widget.backend);
    final serverReady = !_isApi || store.isApiServerReady;
    final threshold = store.thresholdFor(widget.backend);
    final history = store.historyFor(widget.backend);
    final enrolledAt = _isApi ? store.apiEnrolledAt : store.enrolledAt;
    final keyPrefix = _isApi ? 'api' : 'local';

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Row(children: [
            const PresentiaLogo(),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Pill(_isApi ? 'Web API' : 'Lokal', tone: Tone.info),
              ),
            ),
            IconButton(
              tooltip: 'Ubah tema',
              onPressed: () => _cycleTheme(context),
              icon: Icon(_themeIcon(themeCtrl.mode), size: 21, color: AppColors.textMuted),
            ),
          ]),
          const SizedBox(height: 14),
          Text(_isApi ? 'Verifikasi Web API' : 'Verifikasi Lokal', style: T.h1),
          const SizedBox(height: 4),
          Text(
            _isApi
                ? 'Server FastAPI · embedder_presentia.keras dengan Haar Cascade, dot-product 1:N, dan margin 0,04.'
                : 'Inferensi langsung di perangkat memakai ML Kit dan embedder_presentia.tflite (128-D).',
            style: T.bodyMuted,
          ),
          const SizedBox(height: 16),

          // Kartu konfigurasi server khusus tab Web API
          if (_isApi) ...[
            _ServerConfigCard(
              controller: _urlCtrl,
              keyController: _keyCtrl,
              store: store,
              onCheck: () => _saveAndCheckUrl(context),
            ),
            const SizedBox(height: 14),
          ],

          // Status registrasi wajah & tombol daftar / hapus
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('Data Wajah', style: T.title),
                const Spacer(),
                Pill(
                  hasFace ? 'Terdaftar' : 'Belum terdaftar',
                  tone: hasFace ? Tone.success : Tone.warning,
                  icon: hasFace ? Icons.check_circle_outline_rounded : Icons.face_outlined,
                ),
              ]),
              const SizedBox(height: 10),
              KV('Model aktif', _isApi ? 'embedder_presentia.keras' : 'embedder_presentia.tflite'),
              KV(
                'Alur deteksi',
                _isApi ? 'Haar Cascade (trim 10%) · 224×224' : 'ML Kit (crop 1,05×) · 224×224',
              ),
              if (hasFace) ...[
                KV(
                  'Vektor tersimpan',
                  _isApi
                      ? '1 centroid (${store.apiEmbeddingDim}-D, rata-rata 3 sampel)'
                      : '${store.enrolledVectorCount} (rata-rata + 3 sampel)',
                ),
                if (enrolledAt != null) KV('Waktu daftar', _formatTime(enrolledAt)),
              ],
              const SizedBox(height: 14),
              if (!hasFace)
                PrimaryButton(
                  key: ValueKey('btn-register-$keyPrefix'),
                  label: _isApi ? 'Daftarkan Wajah via Server' : 'Daftarkan Wajah',
                  icon: Icons.face_retouching_natural_rounded,
                  onPressed: serverReady ? () => _openEnroll(context, isUpdate: false) : null,
                )
              else ...[
                SecondaryButton(
                  key: ValueKey('btn-reregister-$keyPrefix'),
                  label: 'Rekam Ulang Wajah',
                  icon: Icons.refresh_rounded,
                  onPressed: serverReady ? () => _openEnroll(context, isUpdate: true) : null,
                ),
                const SizedBox(height: 10),
                SecondaryButton(
                  key: ValueKey('btn-clear-$keyPrefix'),
                  label: 'Hapus Wajah Terdaftar',
                  icon: Icons.delete_outline_rounded,
                  fg: AppColors.red,
                  border: AppColors.redLine,
                  onPressed: () => _confirmClearFace(context),
                ),
              ],
              if (_isApi && !serverReady) ...[
                const SizedBox(height: 10),
                const InfoBanner(
                  'Server Web API belum siap. Cek koneksi server terlebih dahulu untuk mendaftarkan atau memverifikasi wajah.',
                  tone: Tone.warning,
                  icon: Icons.cloud_off_rounded,
                ),
              ],
            ]),
          ),
          const SizedBox(height: 14),

          // Penggeser ambang skor kosinus (+ opsi margin 0,04 untuk Web API)
          AppCard(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Ambang Skor Kosinus', style: T.title)),
                Text(
                  threshold.toStringAsFixed(2),
                  style: T.h3.copyWith(color: AppColors.primary),
                ),
              ]),
              const SizedBox(height: 4),
              Text(
                _isApi
                    ? 'Bawaan program asli tim Data Science: 0,87 dengan margin top-2 minimal 0,04.'
                    : 'Skor kemiripan sama dengan atau di atas ambang dianggap cocok.',
                style: T.small,
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
                child: Slider(
                  key: ValueKey('threshold-slider-$keyPrefix'),
                  value: threshold,
                  min: SandboxStore.minThreshold,
                  max: SandboxStore.maxThreshold,
                  divisions: ((SandboxStore.maxThreshold - SandboxStore.minThreshold) * 100).round(),
                  label: threshold.toStringAsFixed(2),
                  activeColor: AppColors.primary,
                  onChanged: (v) => store.setThreshold(v, backend: widget.backend),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(children: [
                  Text('${SandboxStore.minThreshold.toStringAsFixed(2)} · longgar', style: T.tiny),
                  const Spacer(),
                  Text('${SandboxStore.maxThreshold.toStringAsFixed(2)} · ketat', style: T.tiny),
                ]),
              ),
              if (_isApi) ...[
                const SizedBox(height: 8),
                Divider(height: 1, color: AppColors.divider),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Galeri 1:N & Margin 0,04', style: T.label),
                      const SizedBox(height: 2),
                      Text(
                        'Bandingkan dengan 8 identitas dasar + cek selisih peringkat 1 dan 2 seperti app.py.',
                        style: T.tiny,
                      ),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  Switch(
                    key: const ValueKey('switch-gallery-margin'),
                    value: store.useGalleryMargin,
                    activeTrackColor: AppColors.primarySolid,
                    onChanged: store.setUseGalleryMargin,
                  ),
                ]),
              ],
            ]),
          ),
          const SizedBox(height: 18),

          // Bagian verifikasi: HANYA ditampilkan setelah wajah terdaftar
          if (!hasFace)
            InfoBanner(
              _isApi
                  ? 'Hubungkan server Web API lalu daftarkan wajah terlebih dahulu. Pilihan metode verifikasi akan muncul setelah wajah terdaftar.'
                  : 'Daftarkan wajah terlebih dahulu menggunakan perekaman otomatis Presentia. Pilihan metode verifikasi akan muncul setelah wajah terdaftar.',
              icon: Icons.lock_outline_rounded,
            )
          else ...[
            SectionTitle(_isApi ? 'Verifikasi Wajah (Web API)' : 'Verifikasi Wajah (Lokal)'),
            if (_isApi && !serverReady) ...[
              const InfoBanner(
                'Verifikasi dinonaktifkan sampai server Web API terhubung dan siap merespons.',
                tone: Tone.warning,
                icon: Icons.cloud_off_rounded,
              ),
              const SizedBox(height: 10),
            ],
            _VerifyMethodCard(
              key: ValueKey('btn-verify-standard-$keyPrefix'),
              icon: Icons.verified_user_outlined,
              title: 'Verifikasi Standar Presentia',
              subtitle: _isApi
                  ? 'Liveness 4 langkah acak di perangkat, lalu verifikasi skor di server FastAPI.'
                  : 'Viewfinder Presentia dengan liveness 4 langkah acak dan pencocokan otomatis.',
              enabled: serverReady,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => FaceScanScreen(backend: widget.backend)),
              ),
            ),
            const SizedBox(height: 10),
            _VerifyMethodCard(
              key: ValueKey('btn-verify-shutter-$keyPrefix'),
              icon: Icons.camera_alt_outlined,
              title: 'Kamera Manual (Tanpa Liveness)',
              subtitle: _isApi
                  ? 'Viewfinder dengan tombol jepret langsung ke endpoint /api/verify.'
                  : 'Viewfinder Presentia dengan tombol jepret langsung tanpa tantangan gerakan.',
              enabled: serverReady,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => FaceShutterVerifyScreen(backend: widget.backend)),
              ),
            ),
            const SizedBox(height: 10),
            _VerifyMethodCard(
              key: ValueKey('btn-verify-upload-$keyPrefix'),
              icon: Icons.photo_library_outlined,
              title: 'Unggah Gambar Manual',
              subtitle: _isApi
                  ? 'Pilih berkas foto dari galeri untuk dikirim dan diuji pada server FastAPI.'
                  : 'Pilih berkas foto dari galeri perangkat untuk menguji skor pencocokan.',
              enabled: serverReady,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => FaceUploadVerifyScreen(backend: widget.backend)),
              ),
            ),
            if (history.isNotEmpty) ...[
              const SizedBox(height: 20),
              SectionTitle(
                'Riwayat Uji Sesi Ini',
                trailing: TextButton(
                  onPressed: () => store.clearHistory(backend: widget.backend),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Bersihkan', style: TextStyle(fontSize: 12.5)),
                ),
              ),
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                child: Column(children: [
                  for (var i = 0; i < history.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: AppColors.divider),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(history[i].method.label, style: T.label),
                            const SizedBox(height: 2),
                            Text(
                              'Skor ${history[i].score.toStringAsFixed(4)} · Ambang ${history[i].threshold.toStringAsFixed(2)}'
                              '${history[i].detailNote != null ? ' · ${history[i].detailNote}' : ''}'
                              ' · ${_formatTime(history[i].timestamp)}',
                              style: T.tiny,
                            ),
                          ]),
                        ),
                        Pill(
                          history[i].matched ? 'Cocok' : 'Tidak cocok',
                          tone: history[i].matched ? Tone.success : Tone.danger,
                        ),
                      ]),
                    ),
                  ],
                ]),
              ),
            ],
          ],
          FooterNote(
            _isApi
                ? 'Presentia Face Sandbox · Server FastAPI (embedder_presentia.keras)'
                : 'Presentia Face Sandbox · Offline TFLite (MobileNetV2 128-D)',
          ),
        ],
      ),
    );
  }
}

class _ServerConfigCard extends StatelessWidget {
  final TextEditingController controller;
  final TextEditingController keyController;
  final SandboxStore store;
  final VoidCallback onCheck;

  const _ServerConfigCard({
    required this.controller,
    required this.keyController,
    required this.store,
    required this.onCheck,
  });

  @override
  Widget build(BuildContext context) {
    final health = store.apiHealth;
    final Pill statusPill;
    if (store.checkingApiHealth) {
      statusPill = const Pill('Memeriksa…', tone: Tone.neutral);
    } else if (health == null) {
      statusPill = const Pill('Belum diuji', tone: Tone.neutral);
    } else if (health.ok) {
      statusPill = Pill(
        'Terhubung · ${health.latencyMs ?? 0} ms',
        tone: Tone.success,
        icon: Icons.check_circle_outline_rounded,
      );
    } else {
      statusPill = const Pill('Gagal terhubung', tone: Tone.danger, icon: Icons.error_outline_rounded);
    }

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Server Web API', style: T.title, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Flexible(flex: 0, child: statusPill),
        ]),
        const SizedBox(height: 10),
        Text('URL Server', style: T.label),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('input-api-url'),
          controller: controller,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          style: T.body,
          decoration: fieldDecoration(),
          onChanged: (v) => store.setApiUrl(v),
        ),
        const SizedBox(height: 6),
        Text('Format: https://alamat-server', style: T.tiny),
        const SizedBox(height: 12),
        Text('Kunci API', style: T.label),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('input-api-key'),
          controller: keyController,
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          style: T.body,
          decoration: fieldDecoration(),
          onChanged: (v) => store.setApiKey(v),
        ),
        const SizedBox(height: 6),
        Text('Didapat dari pengelola server (FACE_API_KEY).', style: T.tiny),
        if (health != null && health.ok) ...[
          const SizedBox(height: 8),
          KV('Model server', health.model ?? 'embedder_presentia.keras'),
          KV('Galeri dasar server', '${health.baselineIdentities} identitas'),
        ] else if (health != null && !health.ok && health.error != null) ...[
          const SizedBox(height: 8),
          InfoBanner(health.error!, tone: Tone.danger, icon: Icons.cloud_off_rounded),
        ],
        const SizedBox(height: 12),
        SecondaryButton(
          key: const ValueKey('btn-check-server'),
          label: store.checkingApiHealth ? 'Menghubungi Server…' : 'Simpan & Cek Koneksi',
          icon: Icons.wifi_tethering_rounded,
          onPressed: store.checkingApiHealth ? null : onCheck,
        ),
      ]),
    );
  }
}

class _VerifyMethodCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool enabled;
  final VoidCallback onTap;

  const _VerifyMethodCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.enabled = true,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    Theme.of(context);
    return Opacity(
      opacity: enabled ? 1.0 : 0.48,
      child: AppCard(
        onTap: enabled ? onTap : null,
        child: Row(children: [
          IconBox(icon, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.title),
              const SizedBox(height: 3),
              Text(subtitle, style: T.small),
            ]),
          ),
          const SizedBox(width: 8),
          Icon(
            enabled ? Icons.chevron_right_rounded : Icons.lock_outline_rounded,
            size: 19,
            color: AppColors.textFaint,
          ),
        ]),
      ),
    );
  }
}
