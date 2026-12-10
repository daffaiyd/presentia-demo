import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/sandbox_store.dart';
import '../services/face_recognition.dart';
import '../widgets/common.dart';
import '../widgets/result_cards.dart';
import '../widgets/viewfinder.dart';

/// Metode 2: Viewfinder Presentia dengan tombol jepret manual, tanpa deteksi liveness.
class FaceShutterVerifyScreen extends StatefulWidget {
  final VerificationBackend backend;
  const FaceShutterVerifyScreen({super.key, this.backend = VerificationBackend.onDevice});

  @override
  State<FaceShutterVerifyScreen> createState() => _FaceShutterVerifyScreenState();
}

class _FaceShutterVerifyScreenState extends State<FaceShutterVerifyScreen> with WidgetsBindingObserver {
  FaceRecognition get _face => widget.backend == VerificationBackend.onDevice
      ? FaceRecognition.instance
      : FaceRecognition.apiInstance;

  String? _cameraError;
  String? _errorText;
  bool _capturing = false;
  MatchBreakdown? _localBreakdown;
  ApiVerifyResult? _apiResult;
  bool? _matched;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openCamera();
  }

  Future<void> _openCamera() async {
    final err = await _face.open();
    if (!mounted) return;
    setState(() => _cameraError = err);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _cameraError != null && _cameraError!.startsWith('Izin kamera')) {
      setState(() => _cameraError = null);
      _openCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _face.close();
    super.dispose();
  }

  Future<void> _captureAndVerify() async {
    if (_capturing || _cameraError != null) return;
    final store = context.read<SandboxStore>();
    final template = store.templateFor(widget.backend);
    if (template == null) return;

    setState(() {
      _capturing = true;
      _errorText = null;
    });

    if (widget.backend == VerificationBackend.webApi) {
      final apiRes = await FaceRecognition.apiInstance.captureAndVerify(template);
      if (!mounted) return;
      if (!apiRes.ok) {
        setState(() {
          _capturing = false;
          _apiResult = null;
          _matched = null;
          _errorText = apiRes.error ?? 'Verifikasi Web API gagal.';
        });
        return;
      }
      store.recordResult(
        VerificationRecord(
          backend: VerificationBackend.webApi,
          method: VerifyMethod.shutterOnly,
          score: apiRes.score,
          threshold: apiRes.threshold,
          matched: apiRes.matched,
          timestamp: DateTime.now(),
          detailNote: 'Margin ${apiRes.margin.toStringAsFixed(3)} · ${apiRes.latencyMs ?? 0} ms',
        ),
      );
      setState(() {
        _capturing = false;
        _apiResult = apiRes;
        _matched = apiRes.matched;
      });
      return;
    }

    final sample = await _face.capture();
    if (!mounted) return;

    if (!sample.ok) {
      setState(() {
        _capturing = false;
        _localBreakdown = null;
        _matched = null;
        _errorText = sample.error ?? 'Wajah tidak terdeteksi.';
      });
      return;
    }

    final engine = _face;
    final breakdown = engine is EmbedderFaceRecognition
        ? engine.scoreDetailed(sample, template)
        : MatchBreakdown(bestScore: engine.score(sample, template), meanScore: engine.score(sample, template), sampleScores: const []);
    final ok = breakdown.bestScore >= store.threshold;

    store.recordResult(
      VerificationRecord(
        backend: VerificationBackend.onDevice,
        method: VerifyMethod.shutterOnly,
        score: breakdown.bestScore,
        threshold: store.threshold,
        matched: ok,
        timestamp: DateTime.now(),
      ),
    );

    setState(() {
      _capturing = false;
      _localBreakdown = breakdown;
      _matched = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SandboxStore>();
    final isApi = widget.backend == VerificationBackend.webApi;
    final ready = _face.controller != null && _face.controller!.value.isInitialized && _cameraError == null;

    final double? latestScore = isApi ? _apiResult?.targetScore : _localBreakdown?.bestScore;
    final String pillText;
    final IconData pillIcon;
    if (_capturing) {
      pillText = isApi ? 'Mengirim ke server…' : 'Memproses wajah…';
      pillIcon = Icons.hourglass_top_rounded;
    } else if (_matched == true && latestScore != null) {
      pillText = 'Wajah cocok · ${latestScore.toStringAsFixed(3)}';
      pillIcon = Icons.check_circle_rounded;
    } else if (_matched == false && latestScore != null) {
      pillText = 'Tidak cocok · ${latestScore.toStringAsFixed(3)}';
      pillIcon = Icons.cancel_outlined;
    } else {
      pillText = 'Posisikan wajah lalu tekan tombol jepret';
      pillIcon = Icons.camera_alt_outlined;
    }

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: 'Verifikasi Kamera Manual',
            subtitle: isApi
                ? 'Web API · Tanpa deteksi liveness'
                : 'Lokal (TFLite) · Tanpa deteksi liveness',
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Ambil foto wajah langsung', style: T.h2),
                const SizedBox(height: 6),
                Text(
                  isApi
                      ? 'Tanpa tantangan gerakan. Foto langsung dikirim ke /api/verify pada server FastAPI.'
                      : 'Tanpa tantangan gerakan. Tekan tombol di bawah saat wajah berada di dalam bingkai.',
                  style: T.bodyMuted,
                ),
                const SizedBox(height: 16),
                Viewfinder(
                  controller: _face.controller,
                  instruction: pillText,
                  instructionIcon: pillIcon,
                  success: _matched == true,
                  busy: _capturing,
                  errorText: _cameraError,
                ),
                if (_errorText != null) ...[
                  const SizedBox(height: 14),
                  InfoBanner(_errorText!, tone: Tone.danger, icon: Icons.error_outline_rounded),
                ],
                if (_localBreakdown != null && _matched != null) ...[
                  const SizedBox(height: 14),
                  LocalResultCard(
                    breakdown: _localBreakdown!,
                    threshold: store.threshold,
                    matched: _matched!,
                  ),
                ] else if (_apiResult != null) ...[
                  const SizedBox(height: 14),
                  ApiResultCard(result: _apiResult!),
                ],
                if (_cameraError != null) ...[
                  const SizedBox(height: 12),
                  InfoBanner(_cameraError!, tone: Tone.danger, icon: Icons.no_photography_outlined),
                ],
              ]),
            ),
          ),
          BottomActions(children: [
            PrimaryButton(
              label: (_localBreakdown == null && _apiResult == null) ? 'Ambil & Verifikasi' : 'Ambil Foto Lagi',
              icon: Icons.camera_alt_rounded,
              loading: _capturing,
              onPressed: ready ? _captureAndVerify : null,
            ),
          ]),
        ]),
      ),
    );
  }
}
