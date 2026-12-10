import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/sandbox_store.dart';
import '../services/face_recognition.dart';
import '../widgets/common.dart';
import '../widgets/result_cards.dart';
import '../widgets/viewfinder.dart';

enum _Phase { detecting, matching, verified, failed }

/// Metode 1: Verifikasi standar Presentia dengan tantangan liveness 4 langkah acak
/// (mendukung backend Lokal TFLite maupun Web API FastAPI).
class FaceScanScreen extends StatefulWidget {
  final VerificationBackend backend;
  const FaceScanScreen({super.key, this.backend = VerificationBackend.onDevice});

  @override
  State<FaceScanScreen> createState() => _FaceScanScreenState();
}

class _FaceScanScreenState extends State<FaceScanScreen> with WidgetsBindingObserver {
  FaceRecognition get _face => widget.backend == VerificationBackend.onDevice
      ? FaceRecognition.instance
      : FaceRecognition.apiInstance;

  late List<FaceStep> _steps;
  int _stepIndex = 0;
  _Phase _phase = _Phase.detecting;
  String? _hint;
  String? _resetNotice;
  String? _cameraError;
  bool _faceSeen = false;
  int _wrongActionCount = 0;
  MatchBreakdown? _localBreakdown;
  ApiVerifyResult? _apiResult;

  int _run = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _steps = generateDailyLivenessChallenge();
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
    _liveness();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_phase == _Phase.detecting) {
        _run++;
        _face.cancel();
      }
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraError != null && _cameraError!.startsWith('Izin kamera')) {
        _cameraError = null;
        _start();
      } else if (_face.controller != null && _phase == _Phase.detecting) {
        _liveness();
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

  Future<void> _liveness() async {
    final run = ++_run;
    bool live() => mounted && run == _run;
    _face.resetFaceSession();
    while (true) {
      final expected = _steps[_stepIndex];
      final result = await _face.waitForStep(
        expected,
        detectWrongAction: true,
        trackFace: true,
        timeout: kLivenessStepTimeout,
        onHint: (h) {
          if (live() && h != _hint) setState(() => _hint = h);
        },
        onFace: (seen) {
          if (live() && seen != _faceSeen) setState(() => _faceSeen = seen);
        },
      );
      if (result == StepResult.cancelled || !live()) return;
      if (result == StepResult.wrongAction) {
        setState(() {
          _wrongActionCount++;
          _resetNotice = 'Gerakan tidak sesuai instruksi ($_wrongActionCount×). Tantangan diulang dari awal.';
          _hint = null;
        });
        await Future<void>.delayed(const Duration(milliseconds: 650));
        if (!live()) return;
        _restartChallenge(keepNotice: true);
        return;
      }
      if (result == StepResult.faceChanged) {
        setState(() {
          _resetNotice = 'Wajah terputus atau berganti. Tantangan diulang dari awal.';
          _hint = null;
        });
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!live()) return;
        _restartChallenge(keepNotice: true);
        return;
      }
      if (result == StepResult.timeout) {
        setState(() {
          _resetNotice = 'Waktu langkah habis. Tantangan diulang dari awal.';
          _hint = null;
        });
        await Future<void>.delayed(const Duration(milliseconds: 500));
        if (!live()) return;
        _restartChallenge(keepNotice: true);
        return;
      }
      if (_stepIndex < _steps.length - 1) {
        setState(() {
          _stepIndex++;
          _hint = null;
          _resetNotice = null;
        });
        continue;
      }
      break;
    }
    _match();
  }

  Future<void> _match() async {
    setState(() {
      _phase = _Phase.matching;
      _hint = null;
    });
    final store = context.read<SandboxStore>();
    final template = store.templateFor(widget.backend);
    if (template == null) return;

    if (widget.backend == VerificationBackend.webApi) {
      final apiRes = await FaceRecognition.apiInstance.captureAndVerify(template);
      if (!mounted) return;
      if (!apiRes.ok) {
        setState(() {
          _phase = _Phase.failed;
          _hint = apiRes.error ?? 'Verifikasi Web API gagal.';
          _apiResult = null;
        });
        return;
      }
      store.recordResult(
        VerificationRecord(
          backend: VerificationBackend.webApi,
          method: VerifyMethod.presentiaStandard,
          score: apiRes.score,
          threshold: apiRes.threshold,
          matched: apiRes.matched,
          timestamp: DateTime.now(),
          detailNote: 'Margin ${apiRes.margin.toStringAsFixed(3)} · ${apiRes.latencyMs ?? 0} ms',
        ),
      );
      setState(() {
        _apiResult = apiRes;
        _phase = apiRes.matched ? _Phase.verified : _Phase.failed;
        _hint = apiRes.matched ? null : apiReasonText(apiRes);
      });
      return;
    }

    final sample = await _face.capture();
    if (!mounted) return;
    if (!sample.ok) {
      setState(() {
        _phase = _Phase.failed;
        _hint = sample.error ?? 'Gagal mengambil gambar wajah.';
        _localBreakdown = null;
      });
      return;
    }

    final engine = _face;
    final breakdown = engine is EmbedderFaceRecognition
        ? engine.scoreDetailed(sample, template)
        : MatchBreakdown(bestScore: engine.score(sample, template), meanScore: engine.score(sample, template), sampleScores: const []);

    final matched = breakdown.bestScore >= store.threshold;
    store.recordResult(
      VerificationRecord(
        backend: VerificationBackend.onDevice,
        method: VerifyMethod.presentiaStandard,
        score: breakdown.bestScore,
        threshold: store.threshold,
        matched: matched,
        timestamp: DateTime.now(),
      ),
    );
    setState(() {
      _localBreakdown = breakdown;
      _phase = matched ? _Phase.verified : _Phase.failed;
      _hint = matched ? null : 'Skor di bawah ambang (${breakdown.bestScore.toStringAsFixed(3)} < ${store.threshold.toStringAsFixed(2)})';
    });
  }

  void _restartChallenge({bool keepNotice = false}) {
    _steps = generateDailyLivenessChallenge();
    _stepIndex = 0;
    _face.resetFaceSession();
    setState(() {
      _phase = _Phase.detecting;
      _hint = null;
      _localBreakdown = null;
      _apiResult = null;
      if (!keepNotice) _resetNotice = null;
    });
    _liveness();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SandboxStore>();
    final isApi = widget.backend == VerificationBackend.webApi;
    final step = _steps[_stepIndex];
    final String instruction = switch (_phase) {
      _Phase.matching => isApi ? 'Memverifikasi di server…' : 'Mencocokkan wajah…',
      _Phase.verified => 'Wajah terverifikasi',
      _Phase.failed => 'Wajah tidak cocok',
      _Phase.detecting => _hint ?? step.instruction,
    };

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: 'Scan Wajah',
            subtitle: isApi
                ? 'Standar Presentia · Web API (Liveness 4 langkah)'
                : 'Standar Presentia · Lokal (Liveness 4 langkah)',
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Posisikan wajah di bingkai', style: T.h2),
                const SizedBox(height: 6),
                Text(
                  isApi
                      ? 'Selesaikan 4 tantangan acak agar foto diverifikasi otomatis oleh server FastAPI.'
                      : 'Selesaikan 4 tantangan acak agar wajah dicocokkan otomatis di perangkat.',
                  style: T.bodyMuted,
                ),
                const SizedBox(height: 16),
                Viewfinder(
                  controller: _face.controller,
                  instruction: instruction,
                  instructionIcon: _hint != null && _phase == _Phase.detecting ? Icons.info_outline_rounded : step.icon,
                  success: _phase == _Phase.verified,
                  busy: (_faceSeen && _phase == _Phase.detecting) || _phase == _Phase.matching,
                  errorText: _cameraError,
                ),
                const SizedBox(height: 12),
                Row(children: [
                  Text(
                    _phase == _Phase.verified
                        ? 'Verifikasi selesai'
                        : (_phase == _Phase.matching ? (isApi ? 'Menghubungi server…' : 'Mencocokkan wajah…') : 'Langkah ${_stepIndex + 1} dari ${_steps.length}'),
                    style: T.label,
                  ),
                  const Spacer(),
                  Text(
                    '${_phase == _Phase.verified || _phase == _Phase.matching ? _steps.length : _stepIndex}/${_steps.length}',
                    style: T.small,
                  ),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  for (var i = 0; i < _steps.length; i++) ...[
                    Expanded(
                      child: Container(
                        height: 4,
                        decoration: BoxDecoration(
                          color: (i < _stepIndex || _phase == _Phase.verified || _phase == _Phase.matching)
                              ? AppColors.primary
                              : (i == _stepIndex && _phase == _Phase.detecting ? AppColors.primaryLine : AppColors.divider),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    if (i < _steps.length - 1) const SizedBox(width: 6),
                  ],
                ]),
                if (_resetNotice != null && _phase == _Phase.detecting) ...[
                  const SizedBox(height: 10),
                  InfoBanner(_resetNotice!, tone: Tone.warning, icon: Icons.replay_rounded),
                ],
                if (_localBreakdown != null) ...[
                  const SizedBox(height: 14),
                  LocalResultCard(
                    breakdown: _localBreakdown!,
                    threshold: store.threshold,
                    matched: _phase == _Phase.verified,
                  ),
                ] else if (_apiResult != null) ...[
                  const SizedBox(height: 14),
                  ApiResultCard(result: _apiResult!),
                ] else if (_phase == _Phase.failed && _hint != null) ...[
                  const SizedBox(height: 14),
                  InfoBanner(_hint!, tone: Tone.danger, icon: Icons.error_outline_rounded),
                ],
                if (_cameraError != null) ...[
                  const SizedBox(height: 12),
                  InfoBanner(_cameraError!, tone: Tone.danger, icon: Icons.no_photography_outlined),
                ],
              ]),
            ),
          ),
          if (_phase == _Phase.verified || _phase == _Phase.failed)
            BottomActions(children: [
              PrimaryButton(
                label: 'Scan Ulang',
                icon: Icons.refresh_rounded,
                onPressed: () => _restartChallenge(),
              ),
              SecondaryButton(
                label: 'Kembali ke Beranda',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
        ]),
      ),
    );
  }
}
