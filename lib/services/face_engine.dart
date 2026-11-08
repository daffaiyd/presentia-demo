import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

/// Ambang kemiripan kosinus agar wajah dianggap cocok dengan data terdaftar.
const double kFaceMatchThreshold = 0.62;
const int _inputSize = 112;

enum EmbedError { noFace, multipleFaces, failed }

class EmbedResult {
  final List<double>? vector;
  final EmbedError? error;
  const EmbedResult.ok(this.vector) : error = null;
  const EmbedResult.fail(this.error) : vector = null;
  bool get ok => vector != null;
}

/// Deteksi wajah (ML Kit) + embedding wajah (MobileFaceNet, TFLite) yang berjalan sepenuhnya di perangkat.
class FaceEngine {
  FaceEngine._();
  static final FaceEngine instance = FaceEngine._();

  final FaceDetector _streamDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: true,
      enableLandmarks: false,
      enableContours: false,
      enableTracking: false,
      minFaceSize: 0.2,
      performanceMode: FaceDetectorMode.fast,
    ),
  );

  final FaceDetector _stillDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: false,
      minFaceSize: 0.15,
      performanceMode: FaceDetectorMode.accurate,
    ),
  );

  Interpreter? _interpreter;
  List<int> _inShape = const [1, _inputSize, _inputSize, 3];
  List<int> _outShape = const [1, 192];

  Future<void> ensureModel() async {
    if (_interpreter != null) return;
    final options = InterpreterOptions()..threads = 2;
    final it = await Interpreter.fromAsset('assets/models/mobilefacenet.tflite', options: options);
    _inShape = it.getInputTensor(0).shape;
    _outShape = it.getOutputTensor(0).shape;
    _interpreter = it;
  }

  Future<List<Face>> detectStream(InputImage image) => _streamDetector.processImage(image);

  // ---------- Konversi frame kamera ----------

  static InputImage? toInputImage(CameraImage image, CameraDescription camera) {
    final rotation = InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    if (rotation == null) return null;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    if (Platform.isAndroid) {
      Uint8List bytes;
      int bytesPerRow;
      if (image.planes.length == 1) {
        bytes = image.planes.first.bytes;
        bytesPerRow = image.planes.first.bytesPerRow;
      } else if (image.planes.length >= 3) {
        bytes = _yuv420ToNv21(image);
        bytesPerRow = image.width;
      } else {
        return null;
      }
      return InputImage.fromBytes(
        bytes: bytes,
        metadata: InputImageMetadata(size: size, rotation: rotation, format: InputImageFormat.nv21, bytesPerRow: bytesPerRow),
      );
    }
    final plane = image.planes.first;
    return InputImage.fromBytes(
      bytes: plane.bytes,
      metadata: InputImageMetadata(size: size, rotation: rotation, format: InputImageFormat.bgra8888, bytesPerRow: plane.bytesPerRow),
    );
  }

  /// Ukuran frame setelah diputar tegak (koordinat bounding box ML Kit).
  static Size uprightSize(CameraImage image, CameraDescription camera) {
    final r = camera.sensorOrientation;
    if (r == 90 || r == 270) return Size(image.height.toDouble(), image.width.toDouble());
    return Size(image.width.toDouble(), image.height.toDouble());
  }

  static Uint8List _yuv420ToNv21(CameraImage image) {
    final w = image.width, h = image.height;
    final ySize = w * h;
    final out = Uint8List(ySize + 2 * (w ~/ 2) * (h ~/ 2));
    final yPlane = image.planes[0];
    var idx = 0;
    for (var row = 0; row < h; row++) {
      final start = row * yPlane.bytesPerRow;
      final end = math.min(start + w, yPlane.bytes.length);
      out.setRange(idx, idx + (end - start), yPlane.bytes, start);
      idx += w;
    }
    final u = image.planes[1], v = image.planes[2];
    final rowStride = u.bytesPerRow;
    final pixStride = u.bytesPerPixel ?? 1;
    idx = ySize;
    for (var row = 0; row < h ~/ 2; row++) {
      for (var col = 0; col < w ~/ 2; col++) {
        final i = row * rowStride + col * pixStride;
        out[idx++] = i < v.bytes.length ? v.bytes[i] : 128;
        out[idx++] = i < u.bytes.length ? u.bytes[i] : 128;
      }
    }
    return out;
  }

  // ---------- Embedding dari foto diam ----------

  /// Mengambil foto, memastikan tepat satu wajah, lalu menghasilkan vektor wajah ternormalisasi.
  Future<EmbedResult> embedFromPhoto(String photoPath) async {
    await ensureModel();
    try {
      final dir = await getTemporaryDirectory();
      final outPath = '${dir.path}/face_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final okBake = await compute(_bakeToFile, _BakeArgs(photoPath, outPath));
      if (!okBake) return const EmbedResult.fail(EmbedError.failed);

      final faces = await _stillDetector.processImage(InputImage.fromFilePath(outPath));
      if (faces.isEmpty) {
        _safeDelete(outPath);
        return const EmbedResult.fail(EmbedError.noFace);
      }
      if (faces.length > 1) {
        // Abaikan wajah kecil di latar belakang, tolak bila ada dua wajah besar.
        faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
        final a0 = faces[0].boundingBox.width, a1 = faces[1].boundingBox.width;
        if (a1 > a0 * 0.6) {
          _safeDelete(outPath);
          return const EmbedResult.fail(EmbedError.multipleFaces);
        }
      }
      final box = faces.first.boundingBox;
      final input = await compute(_cropToTensor, _CropArgs(outPath, box.left, box.top, box.width, box.height));
      _safeDelete(outPath);
      _safeDelete(photoPath);
      if (input == null) return const EmbedResult.fail(EmbedError.failed);
      return EmbedResult.ok(_run(input));
    } catch (e) {
      debugPrint('embed error: $e');
      return const EmbedResult.fail(EmbedError.failed);
    }
  }

  List<double> _run(Float32List data) {
    final batch = _inShape.isNotEmpty ? _inShape[0] : 1;
    final h = _inShape.length > 1 ? _inShape[1] : _inputSize;
    final w = _inShape.length > 2 ? _inShape[2] : _inputSize;
    final single = List.generate(
      h,
      (y) => List.generate(w, (x) {
        final i = (y * w + x) * 3;
        return [data[i], data[i + 1], data[i + 2]];
      }),
    );
    final input = List.generate(batch, (_) => single);
    final dim = _outShape.last;
    final output = List.generate(batch, (_) => List<double>.filled(dim, 0));
    _interpreter!.run(input, output);
    return normalize(output.first);
  }

  static void _safeDelete(String p) {
    try {
      final f = File(p);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }

  // ---------- Matematika vektor ----------

  static List<double> normalize(List<double> v) {
    var s = 0.0;
    for (final x in v) {
      s += x * x;
    }
    final n = math.sqrt(s);
    if (n == 0) return v;
    return v.map((x) => x / n).toList();
  }

  static double cosine(List<double> a, List<double> b) {
    if (a.length != b.length) return -1;
    var s = 0.0;
    for (var i = 0; i < a.length; i++) {
      s += a[i] * b[i];
    }
    return s;
  }

  static List<double> mean(List<List<double>> vs) {
    final out = List<double>.filled(vs.first.length, 0);
    for (final v in vs) {
      for (var i = 0; i < v.length; i++) {
        out[i] += v[i];
      }
    }
    return normalize(out);
  }

  /// Skor kemiripan terhadap data terdaftar (vektor rata-rata ada di indeks 0).
  static double matchScore(List<double> probe, List<List<double>> enrolled) {
    var best = -1.0;
    for (final e in enrolled) {
      best = math.max(best, cosine(probe, e));
    }
    return best;
  }
}

class _BakeArgs {
  final String src;
  final String dst;
  _BakeArgs(this.src, this.dst);
}

bool _bakeToFile(_BakeArgs a) {
  final bytes = File(a.src).readAsBytesSync();
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return false;
  var oriented = img.bakeOrientation(decoded);
  final longest = math.max(oriented.width, oriented.height);
  if (longest > 1280) {
    final scale = 1280 / longest;
    oriented = img.copyResize(oriented, width: (oriented.width * scale).round(), height: (oriented.height * scale).round());
  }
  File(a.dst).writeAsBytesSync(img.encodeJpg(oriented, quality: 92));
  return true;
}

class _CropArgs {
  final String path;
  final double left, top, width, height;
  _CropArgs(this.path, this.left, this.top, this.width, this.height);
}

Float32List? _cropToTensor(_CropArgs a) {
  final image = img.decodeImage(File(a.path).readAsBytesSync());
  if (image == null) return null;
  final side = math.max(a.width, a.height) * 1.05;
  final cx = a.left + a.width / 2;
  final cy = a.top + a.height / 2;
  var x = (cx - side / 2).round();
  var y = (cy - side / 2).round();
  var s = side.round();
  x = math.max(0, math.min(x, image.width - 1));
  y = math.max(0, math.min(y, image.height - 1));
  s = math.min(s, math.min(image.width - x, image.height - y));
  if (s < 40) return null;
  final crop = img.copyCrop(image, x: x, y: y, width: s, height: s);
  final resized = img.copyResize(crop, width: _inputSize, height: _inputSize, interpolation: img.Interpolation.linear);
  final out = Float32List(_inputSize * _inputSize * 3);
  var i = 0;
  for (var yy = 0; yy < _inputSize; yy++) {
    for (var xx = 0; xx < _inputSize; xx++) {
      final p = resized.getPixel(xx, yy);
      out[i++] = (p.r - 127.5) / 128.0;
      out[i++] = (p.g - 127.5) / 128.0;
      out[i++] = (p.b - 127.5) / 128.0;
    }
  }
  return out;
}

// ---------- Liveness ----------

enum LivenessStep { straight, blink, turn, smile }

extension LivenessStepX on LivenessStep {
  String get instruction => switch (this) {
        LivenessStep.straight => 'Lihat lurus ke kamera',
        LivenessStep.blink => 'Kedipkan mata perlahan',
        LivenessStep.turn => 'Tolehkan kepala perlahan',
        LivenessStep.smile => 'Tersenyum sebentar',
      };
  IconData get icon => switch (this) {
        LivenessStep.straight => Icons.center_focus_weak_rounded,
        LivenessStep.blink => Icons.visibility_outlined,
        LivenessStep.turn => Icons.swap_horiz_rounded,
        LivenessStep.smile => Icons.sentiment_satisfied_alt_rounded,
      };
}

/// Mendeteksi tantangan liveness dari urutan frame. Selesai bila gerakan alami terdeteksi.
class LivenessTracker {
  LivenessStep step;
  int _stable = 0;
  int _blinkPhase = 0; // 0: tunggu mata terbuka, 1: tunggu tertutup, 2: tunggu terbuka lagi
  bool _turned = false;
  bool _smiled = false;

  LivenessTracker(this.step);

  void reset(LivenessStep s) {
    step = s;
    _stable = 0;
    _blinkPhase = 0;
    _turned = false;
    _smiled = false;
  }

  static bool isStraight(Face f) => (f.headEulerAngleY ?? 0).abs() < 12 && (f.headEulerAngleZ ?? 0).abs() < 12;

  static bool eyesOpen(Face f) => (f.leftEyeOpenProbability ?? 0) > 0.55 && (f.rightEyeOpenProbability ?? 0) > 0.55;

  /// Mengembalikan true ketika langkah saat ini selesai dan wajah siap direkam (posisi lurus, mata terbuka).
  bool feed(Face f) {
    final straight = isStraight(f);
    switch (step) {
      case LivenessStep.straight:
        if (straight && eyesOpen(f)) {
          _stable++;
        } else {
          _stable = 0;
        }
        return _stable >= 6;
      case LivenessStep.blink:
        final l = f.leftEyeOpenProbability, r = f.rightEyeOpenProbability;
        if (l == null || r == null) return false;
        if (_blinkPhase == 0 && l > 0.6 && r > 0.6) _blinkPhase = 1;
        if (_blinkPhase == 1 && l < 0.25 && r < 0.25) _blinkPhase = 2;
        if (_blinkPhase == 2 && l > 0.6 && r > 0.6 && straight) return true;
        return false;
      case LivenessStep.turn:
        final y = (f.headEulerAngleY ?? 0).abs();
        if (y > 20) _turned = true;
        return _turned && straight && eyesOpen(f);
      case LivenessStep.smile:
        final s = f.smilingProbability ?? 0;
        if (s > 0.75) _smiled = true;
        return _smiled && straight && eyesOpen(f);
    }
  }
}

/// Memeriksa posisi wajah di dalam bingkai. Null bila sudah baik.
String? framingHint(Face f, Size upright) {
  final b = f.boundingBox;
  if (b.width < upright.width * 0.28) return 'Dekatkan wajah ke kamera';
  if (b.width > upright.width * 0.9) return 'Jauhkan sedikit wajah';
  final cx = b.center.dx / upright.width;
  final cy = b.center.dy / upright.height;
  if (cx < 0.22 || cx > 0.78 || cy < 0.18 || cy > 0.78) return 'Posisikan wajah di tengah bingkai';
  return null;
}
