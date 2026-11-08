import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';

import 'face_engine.dart';

typedef FacesCallback = void Function(List<Face> faces, Size upright);

/// Mengelola kamera depan: pratinjau, analisis frame (liveness) dan pengambilan foto untuk embedding.
class FaceCamera {
  CameraController? controller;
  CameraDescription? _camera;
  bool _streaming = false;
  bool _processing = false;
  bool _disposed = false;
  FacesCallback? onFaces;

  Future<String?> init() async {
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) return 'Kamera tidak ditemukan pada perangkat ini.';
      _streaming = false;
      final old = controller;
      controller = null;
      await old?.dispose();
      _camera = cams.firstWhere((c) => c.lensDirection == CameraLensDirection.front, orElse: () => cams.first);
      final c = CameraController(
        _camera!,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      controller = c;
      await c.initialize();
      try {
        await c.setFlashMode(FlashMode.off);
      } catch (_) {}
      await FaceEngine.instance.ensureModel();
      return null;
    } on CameraException catch (e) {
      if (e.code.startsWith('CameraAccess')) {
        return 'Izin kamera ditolak. Aktifkan izin kamera untuk Presentia di pengaturan perangkat.';
      }
      return 'Kamera tidak dapat dibuka. Tutup aplikasi lain yang memakai kamera lalu coba lagi.';
    } catch (e) {
      debugPrint('camera init: $e');
      return 'Kamera tidak dapat dibuka. Coba lagi.';
    }
  }

  bool get ready => controller?.value.isInitialized ?? false;

  Future<void> startStream() async {
    final c = controller;
    if (c == null || !c.value.isInitialized || _streaming || _disposed) return;
    _streaming = true;
    await c.startImageStream(_onFrame);
  }

  Future<void> stopStream() async {
    final c = controller;
    if (c == null || !_streaming) return;
    _streaming = false;
    try {
      await c.stopImageStream();
    } catch (_) {}
    // tunggu frame yang sedang diproses selesai
    var guard = 0;
    while (_processing && guard++ < 40) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  Future<void> _onFrame(CameraImage image) async {
    if (_processing || !_streaming || onFaces == null || _camera == null) return;
    _processing = true;
    try {
      final input = FaceEngine.toInputImage(image, _camera!);
      if (input != null) {
        final faces = await FaceEngine.instance.detectStream(input);
        if (_streaming && !_disposed) onFaces?.call(faces, FaceEngine.uprightSize(image, _camera!));
      }
    } catch (e) {
      debugPrint('frame: $e');
    } finally {
      _processing = false;
    }
  }

  /// Menghentikan analisis, mengambil foto, lalu menghitung vektor wajah.
  Future<EmbedResult> captureEmbedding() async {
    await stopStream();
    final c = controller;
    if (c == null || !c.value.isInitialized) return const EmbedResult.fail(EmbedError.failed);
    try {
      final file = await c.takePicture();
      return await FaceEngine.instance.embedFromPhoto(file.path);
    } catch (e) {
      debugPrint('capture: $e');
      return const EmbedResult.fail(EmbedError.failed);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    onFaces = null;
    await stopStream();
    final c = controller;
    controller = null;
    await c?.dispose();
  }
}

String embedErrorText(EmbedError? e) => switch (e) {
      EmbedError.noFace => 'Wajah tidak terlihat jelas. Pastikan cahaya cukup.',
      EmbedError.multipleFaces => 'Terdeteksi lebih dari satu wajah. Pastikan hanya Anda di bingkai.',
      _ => 'Gagal merekam wajah. Tahan posisi dan coba lagi.',
    };
