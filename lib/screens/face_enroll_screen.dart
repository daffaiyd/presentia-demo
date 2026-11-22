import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/session.dart';
import '../services/face_camera.dart';
import '../services/face_engine.dart';
import '../widgets/common.dart';
import '../widgets/viewfinder.dart';

/// "Kenali wajah Anda" — perekaman wajah otomatis pada login pertama.
/// Tidak ada tombol rekam: wajah direkam sendiri setelah tiap gerakan liveness terdeteksi.
class FaceEnrollScreen extends StatefulWidget {
  /// Untuk uji wajah: menerima vektor hasil rekaman alih-alih menyimpannya ke sesi.
  final Future<void> Function(List<List<double>> vectors)? onComplete;

  /// Untuk uji wajah: dipanggil saat perekaman dibatalkan (bawaan: keluar dari sesi).
  final VoidCallback? onCancel;
  final String? subtitle;
  const FaceEnrollScreen({super.key, this.onComplete, this.onCancel, this.subtitle});

  @override
  State<FaceEnrollScreen> createState() => _FaceEnrollScreenState();
}

class _FaceEnrollScreenState extends State<FaceEnrollScreen> with WidgetsBindingObserver {
  static const _steps = [LivenessStep.straight, LivenessStep.blink, LivenessStep.turn];
  static const _total = 3;

  final _cam = FaceCamera();
  final _tracker = LivenessTracker(LivenessStep.straight);
  final List<List<double>> _samples = [];
  String? _hint;
  String? _cameraError;
  bool _capturing = false;
  bool _finishing = false;
  bool _faceSeen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _start();
  }

  Future<void> _start() async {
    final err = await _cam.init();
    if (!mounted) return;
    if (err != null) {
      setState(() => _cameraError = err);
      return;
    }
    _cam.onFaces = _onFaces;
    setState(() {});
    await _cam.startStream();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_cam.ready && !_capturing && !_finishing) _cam.stopStream();
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraError != null) {
        _cameraError = null;
        _start();
      } else if (_cam.ready && !_capturing && !_finishing) {
        _cam.startStream();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam.dispose();
    super.dispose();
  }

  void _onFaces(List<Face> faces, Size upright) {
    if (!mounted || _capturing || _finishing) return;
    String? hint;
    if (faces.isEmpty) {
      hint = 'Wajah belum terdeteksi';
      _faceSeen = false;
    } else if (faces.length > 1) {
      hint = 'Pastikan hanya satu wajah di bingkai';
    } else {
      _faceSeen = true;
      hint = framingHint(faces.first, upright);
      if (hint == null && _tracker.feed(faces.first)) {
        _capture();
        return;
      }
    }
    if (hint != _hint) setState(() => _hint = hint);
  }

  Future<void> _capture() async {
    setState(() {
      _capturing = true;
      _hint = null;
    });
    final r = await _cam.captureEmbedding();
    if (!mounted) return;
    if (r.ok) {
      final v = r.vector!;
      if (_samples.isNotEmpty && FaceEngine.cosine(v, _samples.first) < 0.45) {
        _samples.clear();
        _hint = 'Wajah berubah. Perekaman diulang dari awal.';
      } else {
        _samples.add(v);
      }
    } else {
      _hint = embedErrorText(r.error);
    }

    if (_samples.length >= _total) {
      setState(() {
        _finishing = true;
        _capturing = false;
      });
      final vectors = [FaceEngine.mean(_samples), ..._samples];
      if (widget.onComplete != null) {
        await widget.onComplete!(vectors);
      } else {
        await context.read<Session>().completeFaceEnrollment(vectors);
      }
      return;
    }

    _tracker.reset(_steps[_samples.length]);
    setState(() => _capturing = false);
    await _cam.startStream();
  }

  Future<void> _cancel() async {
    if (widget.onCancel != null) {
      widget.onCancel!();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Batalkan perekaman?'),
        content: const Text('Perekaman wajah wajib dilakukan sebelum presensi. Anda akan keluar dari akun.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Lanjutkan')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Keluar', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok == true && mounted) await context.read<Session>().logout();
  }

  @override
  Widget build(BuildContext context) {
    final done = _samples.length;
    final step = _steps[done < _total ? done : _total - 1];
    final String instruction;
    if (_finishing) {
      instruction = 'Wajah tersimpan';
    } else if (_capturing) {
      instruction = 'Tahan sebentar…';
    } else {
      instruction = _hint ?? step.instruction;
    }
    final status = _finishing
        ? 'Menyimpan data wajah…'
        : (_faceSeen || done > 0 ? 'Merekam wajah…' : 'Mendeteksi wajah…');

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            ScreenHeader(title: 'Kenali wajah Anda', subtitle: widget.subtitle ?? 'Login pertama · Perekaman otomatis', onLeading: _cancel),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Sekali rekam, siap absen.', style: T.h2),
                  const SizedBox(height: 6),
                  const Text('Wajah disimpan otomatis untuk presensi berikutnya.', style: T.bodyMuted),
                  const SizedBox(height: 16),
                  Viewfinder(
                    controller: _cam.controller,
                    instruction: instruction,
                    instructionIcon: _hint != null ? Icons.info_outline_rounded : step.icon,
                    success: _finishing,
                    busy: _capturing || _faceSeen,
                    errorText: _cameraError,
                  ),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(child: Text(status, style: T.label)),
                    Text('$done dari $_total', style: T.label.copyWith(color: AppColors.primary)),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    for (var i = 0; i < _total; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          height: 5,
                          decoration: BoxDecoration(
                            color: i < done ? AppColors.primary : AppColors.border,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  ]),
                  const SizedBox(height: 10),
                  Text(widget.onComplete == null ? 'Jangan tutup layar. Setelah selesai, Anda akan masuk ke Beranda.' : 'Jangan tutup layar. Wajah tersimpan otomatis setelah tiga rekaman.', style: T.small),
                  if (_cameraError != null) ...[
                    const SizedBox(height: 12),
                    InfoBanner(_cameraError!, tone: Tone.danger, icon: Icons.no_photography_outlined),
                  ],
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: const [
                Icon(Icons.lock_outline_rounded, size: 13, color: AppColors.textFaint),
                SizedBox(width: 5),
                Text('Disimpan hanya di perangkat ini untuk verifikasi presensi', style: T.tiny),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
