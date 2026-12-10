import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/sandbox_store.dart';
import '../services/face_recognition.dart';
import '../widgets/common.dart';
import '../widgets/result_cards.dart';

/// Metode 3: Verifikasi dengan mengunggah gambar secara manual dari galeri/berkas perangkat.
class FaceUploadVerifyScreen extends StatefulWidget {
  final VerificationBackend backend;
  const FaceUploadVerifyScreen({super.key, this.backend = VerificationBackend.onDevice});

  @override
  State<FaceUploadVerifyScreen> createState() => _FaceUploadVerifyScreenState();
}

class _FaceUploadVerifyScreenState extends State<FaceUploadVerifyScreen> {
  final _picker = ImagePicker();
  String? _imagePath;
  bool _processing = false;
  String? _errorText;
  MatchBreakdown? _localBreakdown;
  ApiVerifyResult? _apiResult;
  bool? _matched;

  Future<void> _pickAndVerify() async {
    final store = context.read<SandboxStore>();
    final template = store.templateFor(widget.backend);
    if (template == null) return;

    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;

    setState(() {
      _imagePath = picked.path;
      _processing = true;
      _errorText = null;
      _localBreakdown = null;
      _apiResult = null;
      _matched = null;
    });

    if (widget.backend == VerificationBackend.webApi) {
      final apiRes = await FaceRecognition.apiInstance.verifyPhotoViaApi(
        picked.path,
        template,
        deleteSource: false,
      );
      if (!mounted) return;
      if (!apiRes.ok) {
        setState(() {
          _processing = false;
          _errorText = apiRes.error ?? 'Verifikasi Web API gagal.';
        });
        return;
      }
      store.recordResult(
        VerificationRecord(
          backend: VerificationBackend.webApi,
          method: VerifyMethod.manualUpload,
          score: apiRes.score,
          threshold: apiRes.threshold,
          matched: apiRes.matched,
          timestamp: DateTime.now(),
          detailNote: 'Margin ${apiRes.margin.toStringAsFixed(3)} · ${apiRes.latencyMs ?? 0} ms',
        ),
      );
      setState(() {
        _processing = false;
        _apiResult = apiRes;
        _matched = apiRes.matched;
      });
      return;
    }

    final engine = FaceRecognition.instance;
    if (engine is! EmbedderFaceRecognition) {
      setState(() {
        _processing = false;
        _errorText = 'Mesin embedder lokal tidak tersedia.';
      });
      return;
    }

    final sample = await engine.embedFromPhoto(picked.path, deleteSource: false);
    if (!mounted) return;

    if (!sample.ok) {
      setState(() {
        _processing = false;
        _errorText = sample.error ?? 'Wajah tidak dapat diproses dari gambar ini.';
      });
      return;
    }

    final breakdown = engine.scoreDetailed(sample, template);
    final ok = breakdown.bestScore >= store.threshold;

    store.recordResult(
      VerificationRecord(
        backend: VerificationBackend.onDevice,
        method: VerifyMethod.manualUpload,
        score: breakdown.bestScore,
        threshold: store.threshold,
        matched: ok,
        timestamp: DateTime.now(),
      ),
    );

    setState(() {
      _processing = false;
      _localBreakdown = breakdown;
      _matched = ok;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.watch<SandboxStore>();
    final isApi = widget.backend == VerificationBackend.webApi;
    final double? latestScore = isApi ? _apiResult?.targetScore : _localBreakdown?.bestScore;

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: 'Unggah Foto',
            subtitle: isApi
                ? 'Verifikasi manual · Web API (FastAPI)'
                : 'Verifikasi manual · Lokal (TFLite)',
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Uji gambar dari galeri', style: T.h2),
                const SizedBox(height: 6),
                Text(
                  isApi
                      ? 'Pilih foto wajah dari perangkat untuk dikirim ke endpoint /api/verify pada server FastAPI.'
                      : 'Pilih foto wajah dari perangkat untuk diuji memakai detektor wajah ML Kit dan embedder MobileNetV2 128-D.',
                  style: T.bodyMuted,
                ),
                const SizedBox(height: 16),
                AspectRatio(
                  aspectRatio: 3 / 3.2,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFF1C2624),
                        border: Border.all(color: AppColors.border),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: _imagePath == null
                          ? Center(
                              child: Column(mainAxisSize: MainAxisSize.min, children: [
                                IconBox(
                                  Icons.add_photo_alternate_outlined,
                                  size: 48,
                                  bg: const Color(0x26FFFFFF),
                                  fg: Colors.white70,
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'Belum ada gambar dipilih',
                                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: Colors.white70),
                                ),
                              ]),
                            )
                          : Stack(fit: StackFit.expand, children: [
                              Image.file(File(_imagePath!), fit: BoxFit.cover),
                              if (_processing)
                                Container(
                                  color: const Color(0x88000000),
                                  child: const Center(
                                    child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white),
                                  ),
                                ),
                              if (!_processing && _matched != null && latestScore != null)
                                Positioned(
                                  left: 0,
                                  right: 0,
                                  bottom: 14,
                                  child: Center(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFE2F0EE),
                                        border: Border.all(color: const Color(0xFFBFDCD8)),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                                        Icon(
                                          _matched! ? Icons.check_circle_rounded : Icons.cancel_outlined,
                                          size: 15,
                                          color: _matched! ? const Color(0xFF0E6B63) : const Color(0xFFC2412D),
                                        ),
                                        const SizedBox(width: 7),
                                        Text(
                                          _matched!
                                              ? 'Wajah cocok · ${latestScore.toStringAsFixed(3)}'
                                              : 'Tidak cocok · ${latestScore.toStringAsFixed(3)}',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: _matched! ? const Color(0xFF0A524C) : const Color(0xFFC2412D),
                                          ),
                                        ),
                                      ]),
                                    ),
                                  ),
                                ),
                            ]),
                    ),
                  ),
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
              ]),
            ),
          ),
          BottomActions(children: [
            PrimaryButton(
              label: _imagePath == null ? 'Pilih Gambar dari Galeri' : 'Pilih Gambar Lain',
              icon: Icons.photo_library_outlined,
              loading: _processing,
              onPressed: _pickAndVerify,
            ),
          ]),
        ]),
      ),
    );
  }
}
