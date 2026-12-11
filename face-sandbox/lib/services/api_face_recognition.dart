import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'face_recognition.dart';

/// Status koneksi server FastAPI (dari `GET /health`).
class ApiHealthInfo {
  final bool ok;
  final String? model;
  final int baselineIdentities;
  final double defaultThreshold;
  final double defaultMargin;
  final int? latencyMs;
  final String? error;

  const ApiHealthInfo({
    required this.ok,
    this.model,
    this.baselineIdentities = 0,
    this.defaultThreshold = 0.87,
    this.defaultMargin = 0.04,
    this.latencyMs,
    this.error,
  });
}

/// Hasil verifikasi lengkap dari server FastAPI (`POST /api/verify`).
class ApiVerifyResult {
  final bool ok;
  final bool matched;
  final String status;
  final double score;
  final double targetScore;
  final String? bestMatch;
  final double bestScore;
  final String? secondMatch;
  final double secondScore;
  final double margin;
  final double requiredMargin;
  final double threshold;
  final String? reason;
  final int? latencyMs;
  final String? error;

  const ApiVerifyResult({
    required this.ok,
    required this.matched,
    required this.status,
    required this.score,
    required this.targetScore,
    this.bestMatch,
    required this.bestScore,
    this.secondMatch,
    required this.secondScore,
    required this.margin,
    required this.requiredMargin,
    required this.threshold,
    this.reason,
    this.latencyMs,
    this.error,
  });

  factory ApiVerifyResult.fail(String message) => ApiVerifyResult(
        ok: false,
        matched: false,
        status: 'GAGAL',
        score: -1,
        targetScore: -1,
        bestScore: -1,
        secondScore: 0,
        margin: 0,
        requiredMargin: 0.04,
        threshold: 0.87,
        error: message,
      );
}

/// Implementasi [FaceRecognition] berbasis Web API FastAPI (`embedder_presentia.keras`)
/// yang mempertahankan ekstraksi Haar Cascade + pemotongan 10% ke dalam + aturan margin top-2 di server.
class ApiFaceRecognition extends LivenessFaceRecognition {
  static const double enrollmentConsistencyThreshold = 0.45;
  static const Duration _timeout = Duration(seconds: 45);

  String _baseUrl = '';
  double _threshold = 0.87;
  double _margin = 0.04;
  bool useGalleryMargin = true;

  /// Kunci API server (header `X-API-Key`). Server menolak `/api/*` tanpa kunci yang benar.
  String apiKey = '';

  http.Client _client = http.Client();

  @visibleForTesting
  set client(http.Client value) => _client = value;

  Map<String, String> get _authHeaders => apiKey.trim().isEmpty ? const {} : {'X-API-Key': apiKey.trim()};

  /// Pesan dari server bila ada (`pesan` pada badan JSON), selain itu kode status HTTP.
  static String serverMessage(http.Response resp) {
    try {
      final body = jsonDecode(resp.body);
      if (body is Map && body['pesan'] is String) return body['pesan'] as String;
    } catch (_) {}
    return switch (resp.statusCode) {
      401 => 'Kunci API salah atau belum diisi.',
      413 => 'Foto terlalu besar untuk server.',
      429 => 'Terlalu banyak permintaan. Tunggu sebentar lalu coba lagi.',
      503 => 'Server sedang sibuk. Coba lagi sebentar.',
      _ => 'Server merespons status HTTP ${resp.statusCode}.',
    };
  }

  String get baseUrl => _baseUrl;
  set baseUrl(String value) => _baseUrl = normalizeBaseUrl(value);

  @override
  double get threshold => _threshold;
  set threshold(double value) => _threshold = value.clamp(0.40, 0.95);

  double get margin => _margin;
  set margin(double value) => _margin = value.clamp(0.0, 0.30);

  static String normalizeBaseUrl(String raw) {
    var trimmed = raw.trim();
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  static bool isValidBaseUrl(String raw) {
    final uri = Uri.tryParse(normalizeBaseUrl(raw));
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty;
  }

  /// Memeriksa koneksi dan ketersediaan model pada `GET /health`.
  Future<ApiHealthInfo> checkHealth([String? overrideUrl]) async {
    final target = normalizeBaseUrl(overrideUrl ?? _baseUrl);
    if (!isValidBaseUrl(target)) {
      return const ApiHealthInfo(ok: false, error: 'URL server belum valid. Gunakan awalan https:// atau http://.');
    }
    final sw = Stopwatch()..start();
    try {
      final resp = await _client.get(Uri.parse('$target/health'), headers: _authHeaders).timeout(_timeout);
      sw.stop();
      if (resp.statusCode != 200) {
        return ApiHealthInfo(ok: false, latencyMs: sw.elapsedMilliseconds, error: serverMessage(resp));
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      // Server yang sudah diperkuat memberi tahu apakah kunci API yang dikirim benar.
      if (body['key_required'] == true && body['key_ok'] != true) {
        return ApiHealthInfo(
          ok: false,
          latencyMs: sw.elapsedMilliseconds,
          error: apiKey.trim().isEmpty ? 'Kunci API belum diisi.' : 'Kunci API salah.',
        );
      }
      return ApiHealthInfo(
        ok: body['status'] == 'ok',
        model: body['model'] as String?,
        baselineIdentities: (body['baseline_identities'] as num?)?.toInt() ?? 0,
        defaultThreshold: (body['default_threshold'] as num?)?.toDouble() ?? 0.87,
        defaultMargin: (body['default_margin'] as num?)?.toDouble() ?? 0.04,
        latencyMs: sw.elapsedMilliseconds,
        error: body['status'] == 'ok' ? null : 'Respons server tidak valid.',
      );
    } on TimeoutException {
      return const ApiHealthInfo(ok: false, error: 'Waktu tunggu habis. Coba lagi sebentar.');
    } catch (e) {
      debugPrint('api checkHealth: $e');
      return const ApiHealthInfo(ok: false, error: 'Tidak dapat terhubung ke server. Periksa URL dan koneksi internet.');
    }
  }

  /// Mengambil satu foto kamera dan mengirimkannya ke `POST /api/embed` untuk memperoleh vektor 128-D.
  @override
  Future<FaceSample> capture() async {
    await stopStream();
    final c = controller;
    if (c == null || !c.value.isInitialized) {
      return const FaceSample.fail('Kamera belum siap. Coba lagi.');
    }
    try {
      final photo = await c.takePicture();
      return await embedPhotoViaApi(photo.path, deleteSource: true);
    } catch (e) {
      debugPrint('api capture: $e');
      return const FaceSample.fail('Gagal mengambil gambar wajah. Coba lagi.');
    }
  }

  /// Mengambil satu foto kamera lalu langsung mengirimkannya ke `POST /api/verify` di server.
  Future<ApiVerifyResult> captureAndVerify(String enrolledEmbeddingJson) async {
    await stopStream();
    final c = controller;
    if (c == null || !c.value.isInitialized) {
      return ApiVerifyResult.fail('Kamera belum siap. Coba lagi.');
    }
    try {
      final photo = await c.takePicture();
      return await verifyPhotoViaApi(photo.path, enrolledEmbeddingJson, deleteSource: true);
    } catch (e) {
      debugPrint('api captureAndVerify: $e');
      return ApiVerifyResult.fail('Gagal mengambil gambar wajah. Coba lagi.');
    }
  }

  /// Mengirim berkas foto ke `POST /api/embed` (Haar Cascade + embedder_presentia.keras di server).
  Future<FaceSample> embedPhotoViaApi(String photoPath, {bool deleteSource = false}) async {
    if (!isValidBaseUrl(_baseUrl)) {
      if (deleteSource) _safeDelete(photoPath);
      return const FaceSample.fail('URL server Web API belum diisi.');
    }
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$_baseUrl/api/embed'))
        ..headers.addAll(_authHeaders)
        ..files.add(await http.MultipartFile.fromPath('foto', photoPath));
      final streamed = await _client.send(req).timeout(_timeout);
      final resp = await http.Response.fromStream(streamed);
      if (resp.statusCode != 200) {
        return FaceSample.fail(serverMessage(resp));
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (body['ok'] != true) {
        return FaceSample.fail((body['pesan'] as String?) ?? 'Wajah tidak terdeteksi di server.');
      }
      final vec = (body['embedding'] as List<dynamic>).map((v) => (v as num).toDouble()).toList(growable: false);
      return FaceSample.ok(EmbedderFaceRecognition.normalize(vec));
    } on TimeoutException {
      return const FaceSample.fail('Waktu tunggu server habis. Coba lagi.');
    } catch (e) {
      debugPrint('api embedPhotoViaApi: $e');
      return const FaceSample.fail('Gagal menghubungi server Web API.');
    } finally {
      if (deleteSource) _safeDelete(photoPath);
    }
  }

  /// Mengirim berkas foto + vektor terdaftar ke `POST /api/verify` untuk verifikasi di server.
  Future<ApiVerifyResult> verifyPhotoViaApi(
    String photoPath,
    String enrolledEmbeddingJson, {
    bool deleteSource = false,
  }) async {
    if (!isValidBaseUrl(_baseUrl)) {
      if (deleteSource) _safeDelete(photoPath);
      return ApiVerifyResult.fail('URL server Web API belum diisi.');
    }
    try {
      final req = http.MultipartRequest('POST', Uri.parse('$_baseUrl/api/verify'))
        ..headers.addAll(_authHeaders)
        ..fields['enrolled_embedding'] = enrolledEmbeddingJson
        ..fields['threshold'] = _threshold.toStringAsFixed(2)
        ..fields['margin'] = _margin.toStringAsFixed(2)
        ..fields['use_gallery_margin'] = useGalleryMargin ? 'true' : 'false'
        ..files.add(await http.MultipartFile.fromPath('foto', photoPath));

      final streamed = await _client.send(req).timeout(_timeout);
      final resp = await http.Response.fromStream(streamed);
      if (resp.statusCode != 200) {
        return ApiVerifyResult.fail(serverMessage(resp));
      }
      final body = jsonDecode(resp.body) as Map<String, dynamic>;
      if (body['ok'] != true) {
        return ApiVerifyResult.fail((body['pesan'] as String?) ?? 'Verifikasi server gagal.');
      }
      return ApiVerifyResult(
        ok: true,
        matched: body['matched'] == true,
        status: (body['status'] as String?) ?? 'DITOLAK',
        score: (body['score'] as num?)?.toDouble() ?? -1,
        targetScore: (body['target_score'] as num?)?.toDouble() ?? -1,
        bestMatch: body['best_match'] as String?,
        bestScore: (body['best_score'] as num?)?.toDouble() ?? -1,
        secondMatch: body['second_match'] as String?,
        secondScore: (body['second_score'] as num?)?.toDouble() ?? 0,
        margin: (body['margin'] as num?)?.toDouble() ?? 0,
        requiredMargin: (body['required_margin'] as num?)?.toDouble() ?? _margin,
        threshold: (body['threshold'] as num?)?.toDouble() ?? _threshold,
        reason: body['reason'] as String?,
        latencyMs: (body['latency_ms'] as num?)?.toInt(),
      );
    } on TimeoutException {
      return ApiVerifyResult.fail('Waktu tunggu server habis. Coba lagi.');
    } catch (e) {
      debugPrint('api verifyPhotoViaApi: $e');
      return ApiVerifyResult.fail('Tidak dapat terhubung ke server Web API.');
    } finally {
      if (deleteSource) _safeDelete(photoPath);
    }
  }

  @override
  bool sameFace(FaceSample a, FaceSample b) {
    final va = a.data as List<double>?;
    final vb = b.data as List<double>?;
    if (va == null || vb == null) return false;
    return EmbedderFaceRecognition.cosine(va, vb) >= enrollmentConsistencyThreshold;
  }

  /// Merata-ratakan 3 vektor sampel dari server lalu menormalisasi L2 (identik dengan `train.py` PresentiaProjek2).
  @override
  String buildTemplate(List<FaceSample> samples) {
    final vectors = samples.map((s) => EmbedderFaceRecognition.normalize(s.data! as List<double>)).toList();
    final centroid = EmbedderFaceRecognition.mean(vectors);
    return jsonEncode(centroid);
  }

  @override
  double score(FaceSample sample, String template) {
    final probe = sample.data as List<double>?;
    if (probe == null) return -1.0;
    final ref = (jsonDecode(template) as List<dynamic>).map((v) => (v as num).toDouble()).toList(growable: false);
    return EmbedderFaceRecognition.cosine(EmbedderFaceRecognition.normalize(probe), EmbedderFaceRecognition.normalize(ref));
  }

  static void _safeDelete(String path) {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
