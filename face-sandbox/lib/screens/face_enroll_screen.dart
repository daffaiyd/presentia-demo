import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/sandbox_store.dart';
import '../services/face_recognition.dart';
import '../widgets/common.dart';
import '../widgets/viewfinder.dart';

/// "Kenali wajah Anda" — registrasi wajah otomatis standar Presentia (3 langkah liveness,
/// tanpa tombol rekam manual). Mendukung backend lokal (TFLite) maupun Web API (FastAPI).
class FaceEnrollScreen extends StatefulWidget {
  final bool isUpdate;
  final VerificationBackend backend;
  const FaceEnrollScreen({
    super.key,
    this.isUpdate = false,
    this.backend = VerificationBackend.onDevice,
  });

  @override
  State<FaceEnrollScreen> createState() => _FaceEnrollScreenState();
}

class _FaceEnrollScreenState extends State<FaceEnrollScreen> with WidgetsBindingObserver {
  static const _steps = [FaceStep.straight, FaceStep.blink, FaceStep.turn];
  static const _total = 3;

  FaceRecognition get _face => widget.backend == VerificationBackend.onDevice
      ? FaceRecognition.instance
      : FaceRecognition.apiInstance;

  final List<FaceSample> _samples = [];
  String? _hint;
  String? _cameraError;
  bool _capturing = false;
  bool _finishing = false;
  bool _faceSeen = false;

  int _run = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    final err = await _face.open();
    if (!mounted) return;
    if (err != null) {
      setState(() => _cameraError = err);
      return;
    }
    setState(() {});
    _record();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (!_capturing && !_finishing) {
        _run++;
        _face.cancel();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraError != null) {
        _cameraError = null;
        _start();
      } else if (_face.controller != null && !_capturing && !_finishing) {
        _record();
      }
    }
  }

  @override
  void dispose() {
    _run++;
    WidgetsBinding.instance.removeObserver(this);
    _face.close();
    super.dispose();
  }

  Future<void> _record() async {
    final run = ++_run;
    bool live() => mounted && run == _run;
    while (_samples.length < _total) {
      final result = await _face.waitForStep(
        _steps[_samples.length],
        onHint: (h) {
          if (live() && h != _hint) setState(() => _hint = h);
        },
        onFace: (seen) {
          if (live() && seen != _faceSeen) setState(() => _faceSeen = seen);
        },
      );
      if (result == StepResult.cancelled || !live()) return;
      setState(() {
        _capturing = true;
        _hint = null;
      });
      final sample = await _face.capture();
      if (!live()) return;
      String? hint;
      if (!sample.ok) {
        hint = sample.error;
      } else if (_samples.isNotEmpty && !_face.sameFace(_samples.first, sample)) {
        _samples.clear();
        hint = 'Wajah berubah. Perekaman diulang dari awal.';
      } else {
        _samples.add(sample);
      }
      setState(() {
        _capturing = false;
        _hint = hint;
      });
    }
    setState(() => _finishing = true);
    final template = _face.buildTemplate(_samples);
    if (!mounted) return;
    await context.read<SandboxStore>().saveTemplate(template, backend: widget.backend);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final isApi = widget.backend == VerificationBackend.webApi;
    final done = _samples.length;
    final step = _steps[done < _total ? done : _total - 1];
    final String instruction;
    if (_finishing) {
      instruction = 'Wajah tersimpan';
    } else if (_capturing) {
      instruction = isApi ? 'Mengirim ke server…' : 'Tahan sebentar…';
    } else {
      instruction = _hint ?? step.instruction;
    }
    final status = _finishing
        ? 'Menyimpan vektor wajah…'
        : (_capturing && isApi
            ? 'Mengekstrak embedding di server…'
            : (_faceSeen || done > 0 ? 'Merekam wajah…' : 'Mendeteksi wajah…'));

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: widget.isUpdate ? 'Perbarui Wajah' : 'Kenali wajah Anda',
            subtitle: isApi
                ? 'Perekaman otomatis 3 langkah · Web API (Keras 128-D)'
                : 'Perekaman otomatis 3 langkah · Lokal (TFLite 128-D)',
            onLeading: () => Navigator.of(context).pop(false),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(widget.isUpdate ? 'Rekam ulang wajah' : 'Kenali wajah Anda', style: T.h1),
                const SizedBox(height: 6),
                Text(
                  isApi
                      ? 'Ikuti 3 petunjuk di layar. Tiap sampel dikirim ke endpoint /api/embed lalu dirata-ratakan menjadi 1 vektor 128-D.'
                      : 'Ikuti 3 petunjuk di layar. Wajah direkam otomatis menjadi 3 sampel dan 1 vektor rata-rata untuk uji verifikasi.',
                  style: T.bodyMuted,
                ),
                const SizedBox(height: 16),
                Viewfinder(
                  controller: _face.controller,
                  instruction: instruction,
                  instructionIcon: _hint != null && !_capturing ? Icons.info_outline_rounded : step.icon,
                  success: _finishing,
                  busy: _capturing || (_faceSeen && !_finishing),
                  errorText: _cameraError,
                ),
                const SizedBox(height: 14),
                Row(children: [
                  Text(_finishing ? 'Selesai' : 'Langkah ${done + 1} dari $_total', style: T.label),
                  const Spacer(),
                  Text('$done/$_total', style: T.small),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  for (var i = 0; i < _total; i++) ...[
                    Expanded(
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: i < done
                              ? AppColors.primary
                              : (i == done ? AppColors.primaryLine : AppColors.divider),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    if (i < _total - 1) const SizedBox(width: 6),
                  ],
                ]),
                const SizedBox(height: 14),
                Row(children: [
                  if (!_finishing && _cameraError == null)
                    SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary))
                  else if (_finishing)
                    Icon(Icons.check_circle_rounded, size: 16, color: AppColors.primary),
                  if (_cameraError == null) const SizedBox(width: 10),
                  Expanded(child: Text(_cameraError ?? status, style: T.small)),
                ]),
                const SizedBox(height: 16),
                InfoBanner(
                  isApi
                      ? 'Server bersifat stateless: foto tidak diarsipkan di server, dan vektor hasil registrasi disimpan lokal di perangkat.'
                      : 'Data vektor wajah hanya disimpan secara lokal di perangkat ini untuk pengujian sandbox.',
                  icon: Icons.verified_user_outlined,
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
