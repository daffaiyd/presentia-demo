import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/attendance.dart';
import '../models/models.dart';
import '../services/face_camera.dart';
import '../services/face_engine.dart';
import '../services/face_store.dart';
import '../widgets/common.dart';
import '../widgets/viewfinder.dart';
import 'attendance_success_screen.dart';

enum _Phase { detecting, matching, verified, failed }

/// "Scan Wajah" — liveness + pencocokan wajah sebelum presensi (masuk, pindah lokasi, pulang).
/// [verifyOnly] dipakai untuk Absen Darurat: layar mengembalikan `true` bila wajah terverifikasi.
class FaceScanScreen extends StatefulWidget {
  final AttendanceAction action;
  final bool verifyOnly;
  const FaceScanScreen({super.key, required this.action, this.verifyOnly = false});

  AttendanceKind get kind => action.kind;

  @override
  State<FaceScanScreen> createState() => _FaceScanScreenState();
}

class _FaceScanScreenState extends State<FaceScanScreen> with WidgetsBindingObserver {
  static const _maxAttempts = 3;
  final _cam = FaceCamera();
  late List<LivenessStep> _steps;
  int _stepIndex = 0;
  late final LivenessTracker _tracker;
  List<List<double>> _enrolled = [];
  _Phase _phase = _Phase.detecting;
  int _attempts = 0;
  String? _hint;
  String? _cameraError;
  bool _faceSeen = false;
  bool _submitting = false;

  /// Skor kecocokan terakhir (hanya bila perekaman wajah tidak dilewati).
  double? _score;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _steps = _newChallenge();
    _tracker = LivenessTracker(_steps.first);
    _start();
  }

  /// Kedip + satu gerakan acak agar rekaman video/foto tidak dapat dipakai.
  List<LivenessStep> _newChallenge() {
    final extra = math.Random().nextBool() ? LivenessStep.turn : LivenessStep.smile;
    return [LivenessStep.blink, extra];
  }

  Future<void> _start() async {
    final s = context.read<Session>();
    if (!s.settings.skipFace) _enrolled = await FaceStore.load(s.person!.uid);
    final err = await _cam.init();
    if (!mounted) return;
    if (err != null) {
      setState(() => _cameraError = err);
      return;
    }
    if (!s.settings.skipFace && _enrolled.isEmpty) {
      setState(() => _cameraError = 'Data wajah tidak ditemukan di perangkat ini. Hubungi admin proyek.');
      return;
    }
    _cam.onFaces = _onFaces;
    setState(() {});
    await _cam.startStream();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_cam.ready && _phase == _Phase.detecting) _cam.stopStream();
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraError != null && _cameraError!.startsWith('Izin kamera')) {
        _cameraError = null;
        _start();
      } else if (_cam.ready && _phase == _Phase.detecting) {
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
    if (!mounted || _phase != _Phase.detecting) return;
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
        if (_stepIndex < _steps.length - 1) {
          _stepIndex++;
          _tracker.reset(_steps[_stepIndex]);
          setState(() => _hint = null);
          return;
        }
        _match();
        return;
      }
    }
    if (hint != _hint) setState(() => _hint = hint);
  }

  Future<void> _match() async {
    setState(() {
      _phase = _Phase.matching;
      _hint = null;
    });
    final s = context.read<Session>();
    final r = await _cam.captureEmbedding();
    if (!mounted) return;
    var ok = false;
    String? hint;
    if (!r.ok) {
      hint = embedErrorText(r.error);
    } else if (s.settings.skipFace) {
      ok = true; // perekaman wajah dilewati: liveness saja, wajah siapa pun diterima
    } else {
      final score = FaceEngine.matchScore(r.vector!, _enrolled);
      _score = score;
      ok = score >= s.settings.threshold;
      if (!ok) hint = 'Wajah belum cocok. Coba lagi dengan cahaya cukup.';
    }

    if (ok) {
      setState(() => _phase = _Phase.verified);
      return;
    }
    _attempts++;
    if (_attempts >= _maxAttempts) {
      setState(() {
        _phase = _Phase.failed;
        _hint = 'Wajah tidak cocok dengan data terdaftar';
      });
      return;
    }
    _restartChallenge(hint);
  }

  Future<void> _restartChallenge(String? hint) async {
    _steps = _newChallenge();
    _stepIndex = 0;
    _tracker.reset(_steps.first);
    setState(() {
      _phase = _Phase.detecting;
      _hint = hint;
    });
    await _cam.startStream();
  }

  void _retryAll() {
    _attempts = 0;
    _restartChallenge(null);
  }

  Future<void> _confirm() async {
    if (widget.verifyOnly) {
      Navigator.of(context).pop(true);
      return;
    }
    final s = context.read<Session>();
    setState(() => _submitting = true);
    try {
      final pos = await s.freshPosition();
      if (!mounted) return;
      if (pos == null) {
        showSnack(context, 'Lokasi belum ditemukan. Pastikan GPS aktif lalu coba lagi.');
        return;
      }
      if (pos.isMocked) {
        showSnack(context, 'Lokasi palsu terdeteksi. Matikan aplikasi pengubah lokasi.');
        return;
      }
      // Periksa ulang lokasi dengan posisi terbaru.
      final onsite = s.employee?.policy == AttendancePolicy.onsite;
      final here = s.projectHere(pos.latitude, pos.longitude);
      if (onsite && here == null) {
        final near = s.nearestProject(pos.latitude, pos.longitude);
        final d = near == null ? null : s.distanceTo(near, pos.latitude, pos.longitude);
        showSnack(context, 'Anda di luar radius lokasi kerja${d == null ? '' : ' (${Fmt.meters(d)})'}. Gunakan Absen Darurat.');
        return;
      }
      final current = s.currentShift?.currentVisit?.projectId;
      if (widget.kind == AttendanceKind.pindah && (here == null || here.id == current)) {
        showSnack(context, 'Anda masih di lokasi yang sama. Pindah lokasi dicatat saat tiba di lokasi lain.');
        return;
      }
      final project = widget.kind == AttendanceKind.pulang ? (here ?? s.projectById(current)) : here;
      if (widget.kind == AttendanceKind.pulang) {
        final shift = s.currentShift;
        final (early, _) = shift == null ? (0, 0) : earlyAndOvertime(DateTime.now(), shift.date, s.employee!);
        if (early > 0) {
          final go = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Belum jam pulang'),
              content: Text('Jadwal pulang ${Fmt.hhmm(s.employee!.scheduleEnd)} WIB. Tetap catat Absen Pulang sekarang?'),
              actions: [
                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
                TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Tetap pulang')),
              ],
            ),
          );
          if (go != true || !mounted) return;
        }
      }
      final result = await s.recordAttendance(widget.kind, project, pos);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => AttendanceSuccessScreen(result: result)));
    } catch (_) {
      if (mounted) showSnack(context, 'Gagal mencatat kehadiran. Coba lagi.');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final flexible = s.employee?.policy == AttendancePolicy.flexible;
    final here = s.projectHere();
    final p = widget.verifyOnly ? s.nearestProject() : (here ?? widget.action.project ?? s.nearestProject());
    final d = p == null ? null : s.distanceTo(p);
    final pos = s.position;
    final inRadius = here != null;

    final step = _steps[_stepIndex];
    final String instruction = switch (_phase) {
      _Phase.matching => 'Mencocokkan wajah…',
      _Phase.verified => 'Wajah terverifikasi',
      _Phase.failed => 'Wajah tidak cocok',
      _Phase.detecting => _hint ?? step.instruction,
    };

    final locOk = widget.verifyOnly || flexible || inRadius;
    final canConfirm = _phase == _Phase.verified && locOk && !_submitting;
    final title = widget.verifyOnly ? widget.kind.label : widget.action.label;

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Scan Wajah', subtitle: '$title · ${Fmt.date(DateTime.now())}'),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Posisikan wajah di bingkai', style: T.h2),
                const SizedBox(height: 6),
                const Text('Pastikan wajah terlihat jelas dan cukup terang.', style: T.bodyMuted),
                const SizedBox(height: 16),
                Viewfinder(
                  controller: _cam.controller,
                  instruction: instruction,
                  instructionIcon: _hint != null && _phase == _Phase.detecting ? Icons.info_outline_rounded : step.icon,
                  success: _phase == _Phase.verified,
                  busy: _faceSeen && _phase == _Phase.detecting,
                  errorText: _cameraError,
                ),
                const SizedBox(height: 14),
                Row(children: [
                  if (pos == null)
                    const Pill('Mencari lokasi…', tone: Tone.neutral, icon: Icons.gps_not_fixed_rounded)
                  else if (flexible && !inRadius)
                    const Pill('Presensi fleksibel', tone: Tone.info, icon: Icons.public_rounded)
                  else if (inRadius)
                    Pill('Dalam radius${d == null ? '' : ' · ${Fmt.meters(d)}'}', tone: Tone.success, icon: Icons.check_circle_outline_rounded)
                  else
                    Pill('Di luar radius${d == null ? '' : ' · ${Fmt.meters(d)}'}', tone: Tone.warning, icon: Icons.warning_amber_rounded),
                  const Spacer(),
                  if (pos != null) Text('GPS ±${pos.accuracy.round()} m', style: T.small),
                ]),
                const SizedBox(height: 8),
                if (p != null) Text('${p.name} · Radius ${p.radius} m', style: T.small),
                if (_score != null) ...[
                  const SizedBox(height: 8),
                  Pill('Skor wajah ${_score!.toStringAsFixed(2).replaceAll('.', ',')} · ambang ${s.settings.threshold.toStringAsFixed(2).replaceAll('.', ',')}',
                      tone: _score! >= s.settings.threshold ? Tone.success : Tone.danger, icon: Icons.analytics_outlined),
                ],
                if (_phase == _Phase.verified && !locOk) ...[
                  const SizedBox(height: 12),
                  const InfoBanner('Wajah terverifikasi, tetapi Anda di luar radius lokasi kerja. Mendekatlah ke lokasi atau gunakan Absen Darurat.',
                      tone: Tone.warning, icon: Icons.location_searching_rounded),
                ],
                if (_phase == _Phase.failed) ...[
                  const SizedBox(height: 12),
                  const InfoBanner('Wajah tidak cocok dengan data yang terdaftar di perangkat ini setelah 3 percobaan.',
                      tone: Tone.danger, icon: Icons.face_retouching_off_outlined),
                ],
                if (_cameraError != null) ...[
                  const SizedBox(height: 12),
                  InfoBanner(_cameraError!, tone: Tone.danger, icon: Icons.no_photography_outlined),
                ],
              ]),
            ),
          ),
          BottomActions(children: [
            if (_phase == _Phase.failed)
              PrimaryButton(label: 'Scan Ulang', icon: Icons.refresh_rounded, onPressed: _retryAll)
            else
              PrimaryButton(
                label: widget.verifyOnly ? 'Konfirmasi Wajah' : 'Konfirmasi Kehadiran',
                icon: Icons.check_circle_outline_rounded,
                loading: _submitting,
                onPressed: canConfirm ? _confirm : null,
              ),
          ]),
        ]),
      ),
    );
  }
}
