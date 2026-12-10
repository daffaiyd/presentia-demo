import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

import 'face_recognition.dart';

/// Rincian hasil pencocokan 1:1 terhadap templat terdaftar (`[rata-rata, sampel 1..3]`).
class MatchBreakdown {
  final double bestScore;
  final double meanScore;
  final List<double> sampleScores;

  const MatchBreakdown({
    required this.bestScore,
    required this.meanScore,
    required this.sampleScores,
  });
}

/// Integrasi model `embedder_presentia.tflite` (MobileNetV2 224x224 -> 128-D dari PresentiaProjek2)
/// ke dalam kontrak [FaceRecognition] dan liveness [LivenessFaceRecognition] milik Presentia.
class EmbedderFaceRecognition extends LivenessFaceRecognition {
  static const String modelAssetPath = 'assets/models/embedder_presentia.tflite';
  static const int inputSize = 224;
  static const int embeddingDim = 128;

  /// Ambang konsistensi minimal antarsampel saat pendaftaran 3 langkah agar sudut wajah berbeda
  /// tetap diterima untuk satu orang yang sama, namun pergantian orang langsung ditolak.
  static const double enrollmentConsistencyThreshold = 0.45;

  /// Ambang kemiripan kosinus yang dapat diubah langsung melalui penggeser di layar utama sandbox.
  double _threshold = 0.75;

  @override
  double get threshold => _threshold;

  set threshold(double value) => _threshold = value.clamp(0.40, 0.95);

  final FaceDetector _stillDetector = FaceDetector(
    options: FaceDetectorOptions(
      enableClassification: false,
      enableLandmarks: false,
      enableContours: false,
      minFaceSize: 0.12,
      performanceMode: FaceDetectorMode.accurate,
    ),
  );

  Interpreter? _interpreter;
  List<int> _inShape = const [1, inputSize, inputSize, 3];
  List<int> _outShape = const [1, embeddingDim];

  /// Memuat interpreter TFLite satu kali dan menyimpannya di memori.
  Future<void> ensureModel() async {
    if (_interpreter != null) return;
    final options = InterpreterOptions()..threads = 2;
    final interpreter = await Interpreter.fromAsset(modelAssetPath, options: options);
    _inShape = interpreter.getInputTensor(0).shape;
    _outShape = interpreter.getOutputTensor(0).shape;
    _interpreter = interpreter;
  }

  @override
  Future<String?> open() async {
    final err = await super.open();
    if (err != null) return err;
    try {
      await ensureModel();
      return null;
    } catch (e) {
      debugPrint('embedder ensureModel: $e');
      return 'Model pengenalan wajah gagal dimuat.';
    }
  }

  /// Mengambil satu foto dari kamera aktif, lalu mengekstrak vektor embedding 128-D.
  @override
  Future<FaceSample> capture() async {
    await stopStream();
    final c = controller;
    if (c == null || !c.value.isInitialized) {
      return const FaceSample.fail('Kamera belum siap. Coba lagi.');
    }
    try {
      final photo = await c.takePicture();
      return await embedFromPhoto(photo.path, deleteSource: true);
    } catch (e) {
      debugPrint('embedder capture: $e');
      return const FaceSample.fail('Gagal mengambil gambar wajah. Coba lagi.');
    }
  }

  /// Mendeteksi tepat satu wajah pada berkas foto (kamera atau galeri), memotong kotak wajah
  /// 1.05x persegi, mengubah ukuran ke 224x224 RGB [0..255], lalu menjalankan `embedder_presentia.tflite`.
  Future<FaceSample> embedFromPhoto(String photoPath, {bool deleteSource = false}) async {
    try {
      await ensureModel();
    } catch (e) {
      debugPrint('embedder model load: $e');
      if (deleteSource) _safeDelete(photoPath);
      return const FaceSample.fail('Model embedder gagal dimuat.');
    }

    String? bakedPath;
    try {
      final dir = await getTemporaryDirectory();
      bakedPath = '${dir.path}/sandbox_face_${DateTime.now().microsecondsSinceEpoch}.jpg';
      final okBake = await compute(_bakeToFile, _BakeArgs(photoPath, bakedPath));
      if (!okBake) {
        return const FaceSample.fail('Berkas gambar tidak dapat dibaca.');
      }

      final faces = await _stillDetector.processImage(InputImage.fromFilePath(bakedPath));
      if (faces.isEmpty) {
        return const FaceSample.fail('Wajah tidak terdeteksi pada gambar. Pastikan wajah terlihat jelas.');
      }
      if (faces.length > 1) {
        faces.sort((a, b) => (b.boundingBox.width * b.boundingBox.height).compareTo(a.boundingBox.width * a.boundingBox.height));
        final primaryWidth = faces[0].boundingBox.width;
        final secondaryWidth = faces[1].boundingBox.width;
        if (secondaryWidth > primaryWidth * 0.6) {
          return const FaceSample.fail('Terdeteksi lebih dari satu wajah. Pastikan hanya ada satu orang di foto.');
        }
      }

      final box = faces.first.boundingBox;
      final inputTensor = await compute(
        _cropToRgb255Tensor,
        _CropArgs(bakedPath, box.left, box.top, box.width, box.height, inputSize),
      );
      if (inputTensor == null) {
        return const FaceSample.fail('Area wajah terlalu kecil atau terpotong. Coba gambar lebih dekat.');
      }

      final vector = _runInterpreter(inputTensor);
      return FaceSample.ok(vector);
    } catch (e) {
      debugPrint('embedFromPhoto: $e');
      return const FaceSample.fail('Gagal memproses wajah dari gambar.');
    } finally {
      if (bakedPath != null) _safeDelete(bakedPath);
      if (deleteSource) _safeDelete(photoPath);
    }
  }

  List<double> _runInterpreter(Float32List data) {
    final batch = _inShape.isNotEmpty ? _inShape[0] : 1;
    final h = _inShape.length > 1 ? _inShape[1] : inputSize;
    final w = _inShape.length > 2 ? _inShape[2] : inputSize;
    final single = List.generate(
      h,
      (y) => List.generate(w, (x) {
        final i = (y * w + x) * 3;
        return [data[i], data[i + 1], data[i + 2]];
      }),
    );
    final input = List.generate(batch, (_) => single);
    final dim = _outShape.last;
    final output = List.generate(batch, (_) => List<double>.filled(dim, 0.0));
    _interpreter!.run(input, output);
    return normalize(output.first);
  }

  @override
  bool sameFace(FaceSample a, FaceSample b) {
    final va = a.data as List<double>?;
    final vb = b.data as List<double>?;
    if (va == null || vb == null) return false;
    return cosine(va, vb) >= enrollmentConsistencyThreshold;
  }

  @override
  String buildTemplate(List<FaceSample> samples) {
    final vectors = samples.map((s) => normalize(s.data! as List<double>)).toList();
    return encodeTemplate(vectors);
  }

  @override
  double score(FaceSample sample, String template) => scoreDetailed(sample, template).bestScore;

  /// Menghitung skor kemiripan kosinus tertinggi beserta rincian skor terhadap vektor rata-rata
  /// dan masing-masing sampel terdaftar.
  MatchBreakdown scoreDetailed(FaceSample sample, String template) {
    final probe = sample.data as List<double>?;
    if (probe == null) {
      return const MatchBreakdown(bestScore: -1.0, meanScore: -1.0, sampleScores: []);
    }
    return matchDetailed(probe, decodeTemplate(template));
  }

  @override
  Future<void> close() async {
    await super.close();
  }

  // ---------- Fungsi matematika vektor & templat (dapat diuji unit secara langsung) ----------

  static List<double> normalize(List<double> v) {
    var sumSq = 0.0;
    for (final x in v) {
      sumSq += x * x;
    }
    final norm = math.sqrt(sumSq);
    if (norm == 0) return List<double>.from(v);
    return v.map((x) => x / norm).toList(growable: false);
  }

  static double cosine(List<double> a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return -1.0;
    var dot = 0.0;
    for (var i = 0; i < a.length; i++) {
      dot += a[i] * b[i];
    }
    return dot;
  }

  static List<double> mean(List<List<double>> vectors) {
    if (vectors.isEmpty) return const [];
    final dim = vectors.first.length;
    final acc = List<double>.filled(dim, 0.0);
    for (final v in vectors) {
      for (var i = 0; i < dim; i++) {
        acc[i] += v[i];
      }
    }
    return normalize(acc);
  }

  /// Menyimpan templat wajah Presentia sebagai `[vektor_rata_rata, sampel_1, sampel_2, sampel_3]`.
  static String encodeTemplate(List<List<double>> sampleVectors) {
    final normalized = sampleVectors.map(normalize).toList();
    final centroid = mean(normalized);
    final payload = <List<double>>[centroid, ...normalized];
    return jsonEncode(payload);
  }

  static List<List<double>> decodeTemplate(String raw) {
    final decoded = jsonDecode(raw) as List<dynamic>;
    return decoded
        .map((row) => (row as List<dynamic>).map((v) => (v as num).toDouble()).toList(growable: false))
        .toList(growable: false);
  }

  static MatchBreakdown matchDetailed(List<double> probe, List<List<double>> enrolled) {
    if (enrolled.isEmpty) {
      return const MatchBreakdown(bestScore: -1.0, meanScore: -1.0, sampleScores: []);
    }
    final p = normalize(probe);
    final meanScore = cosine(p, normalize(enrolled.first));
    final sampleScores = <double>[];
    var best = meanScore;
    for (var i = 1; i < enrolled.length; i++) {
      final s = cosine(p, normalize(enrolled[i]));
      sampleScores.add(s);
      if (s > best) best = s;
    }
    return MatchBreakdown(bestScore: best, meanScore: meanScore, sampleScores: sampleScores);
  }

  static void _safeDelete(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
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
    oriented = img.copyResize(
      oriented,
      width: (oriented.width * scale).round(),
      height: (oriented.height * scale).round(),
    );
  }
  File(a.dst).writeAsBytesSync(img.encodeJpg(oriented, quality: 92));
  return true;
}

class _CropArgs {
  final String path;
  final double left;
  final double top;
  final double width;
  final double height;
  final int size;
  _CropArgs(this.path, this.left, this.top, this.width, this.height, this.size);
}

/// Memotong wajah menjadi persegi (1.05x sisi terpanjang kotak wajah ML Kit), lalu mengubah
/// ukuran ke 224x224 dalam rentang RGB float32 [0..255] karena `embedder_presentia.tflite`
/// telah memuat lapisan pra-pemrosesan `Rescaling(1/127.5, -1.0)` di dalam graf model.
Float32List? _cropToRgb255Tensor(_CropArgs a) {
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
  final resized = img.copyResize(crop, width: a.size, height: a.size, interpolation: img.Interpolation.linear);
  final out = Float32List(a.size * a.size * 3);
  var idx = 0;
  for (var yy = 0; yy < a.size; yy++) {
    for (var xx = 0; xx < a.size; xx++) {
      final p = resized.getPixel(xx, yy);
      out[idx++] = p.r.toDouble();
      out[idx++] = p.g.toDouble();
      out[idx++] = p.b.toDouble();
    }
  }
  return out;
}
