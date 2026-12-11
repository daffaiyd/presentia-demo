import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/face_recognition.dart';

enum VerificationBackend { onDevice, webApi }

extension VerificationBackendX on VerificationBackend {
  String get label => switch (this) {
        VerificationBackend.onDevice => 'Lokal (TFLite)',
        VerificationBackend.webApi => 'Web API',
      };
}

enum VerifyMethod {
  presentiaStandard,
  shutterOnly,
  manualUpload,
}

extension VerifyMethodX on VerifyMethod {
  String get label => switch (this) {
        VerifyMethod.presentiaStandard => 'Standar Presentia',
        VerifyMethod.shutterOnly => 'Jepret Manual',
        VerifyMethod.manualUpload => 'Unggah Gambar',
      };
}

class VerificationRecord {
  final VerificationBackend backend;
  final VerifyMethod method;
  final double score;
  final double threshold;
  final bool matched;
  final DateTime timestamp;
  final String? detailNote;

  const VerificationRecord({
    this.backend = VerificationBackend.onDevice,
    required this.method,
    required this.score,
    required this.threshold,
    required this.matched,
    required this.timestamp,
    this.detailNote,
  });
}

/// Menyimpan status registrasi wajah, ambang skor, konfigurasi Web API, dan riwayat uji sandbox.
class SandboxStore extends ChangeNotifier {
  static const _templateKey = 'sandbox.face_template';
  static const _enrolledAtKey = 'sandbox.enrolled_at';
  static const _thresholdKey = 'sandbox.threshold';

  static const _apiUrlKey = 'sandbox.api_url';
  static const _apiKeyKey = 'sandbox.api_key';
  static const _apiTemplateKey = 'sandbox.api_face_template';
  static const _apiEnrolledAtKey = 'sandbox.api_enrolled_at';
  static const _apiThresholdKey = 'sandbox.api_threshold';
  static const _apiGalleryMarginKey = 'sandbox.api_use_gallery_margin';

  static const double minThreshold = 0.40;
  static const double maxThreshold = 0.95;
  static const double defaultThreshold = 0.75;
  static const double defaultApiThreshold = 0.87;
  static const double defaultApiMargin = 0.04;

  // --- On-Device (TFLite) state ---
  String? _template;
  DateTime? _enrolledAt;
  double _threshold = defaultThreshold;
  final List<VerificationRecord> _history = [];

  // --- Web API (FastAPI di VPS) state ---
  String _apiUrl = '';
  String _apiKey = '';
  String? _apiTemplate;
  DateTime? _apiEnrolledAt;
  double _apiThreshold = defaultApiThreshold;
  bool _useGalleryMargin = true;
  ApiHealthInfo? _apiHealth;
  bool _checkingApiHealth = false;
  final List<VerificationRecord> _apiHistory = [];

  // On-device getters
  String? get template => _template;
  DateTime? get enrolledAt => _enrolledAt;
  bool get hasFace => _template != null && _template!.isNotEmpty;
  double get threshold => _threshold;
  List<VerificationRecord> get history => List.unmodifiable(_history);

  int get enrolledVectorCount {
    if (!hasFace) return 0;
    try {
      return EmbedderFaceRecognition.decodeTemplate(_template!).length;
    } catch (_) {
      return 0;
    }
  }

  // Web API getters
  String get apiUrl => _apiUrl;
  String get apiKey => _apiKey;
  bool get hasValidApiUrl => ApiFaceRecognition.isValidBaseUrl(_apiUrl);
  String? get apiTemplate => _apiTemplate;
  DateTime? get apiEnrolledAt => _apiEnrolledAt;
  bool get hasApiFace => _apiTemplate != null && _apiTemplate!.isNotEmpty;
  double get apiThreshold => _apiThreshold;
  bool get useGalleryMargin => _useGalleryMargin;
  ApiHealthInfo? get apiHealth => _apiHealth;
  bool get checkingApiHealth => _checkingApiHealth;
  bool get isApiServerReady => hasValidApiUrl && _apiHealth != null && _apiHealth!.ok && !_checkingApiHealth;
  List<VerificationRecord> get apiHistory => List.unmodifiable(_apiHistory);

  int get apiEmbeddingDim {
    if (!hasApiFace) return 0;
    try {
      return (jsonDecode(_apiTemplate!) as List<dynamic>).length;
    } catch (_) {
      return 0;
    }
  }

  // Backend-agnostic helpers
  bool hasFaceFor(VerificationBackend backend) =>
      backend == VerificationBackend.onDevice ? hasFace : hasApiFace;

  String? templateFor(VerificationBackend backend) =>
      backend == VerificationBackend.onDevice ? _template : _apiTemplate;

  double thresholdFor(VerificationBackend backend) =>
      backend == VerificationBackend.onDevice ? _threshold : _apiThreshold;

  List<VerificationRecord> historyFor(VerificationBackend backend) =>
      backend == VerificationBackend.onDevice ? history : apiHistory;

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _template = prefs.getString(_templateKey);
      final ts = prefs.getString(_enrolledAtKey);
      _enrolledAt = ts == null ? null : DateTime.tryParse(ts);
      final savedThreshold = prefs.getDouble(_thresholdKey);
      if (savedThreshold != null) {
        _threshold = savedThreshold.clamp(minThreshold, maxThreshold);
      }

      _apiUrl = ApiFaceRecognition.normalizeBaseUrl(prefs.getString(_apiUrlKey) ?? '');
      _apiKey = prefs.getString(_apiKeyKey) ?? '';
      _apiTemplate = prefs.getString(_apiTemplateKey);
      final apiTs = prefs.getString(_apiEnrolledAtKey);
      _apiEnrolledAt = apiTs == null ? null : DateTime.tryParse(apiTs);
      final savedApiThreshold = prefs.getDouble(_apiThresholdKey);
      if (savedApiThreshold != null) {
        _apiThreshold = savedApiThreshold.clamp(minThreshold, maxThreshold);
      }
      _useGalleryMargin = prefs.getBool(_apiGalleryMarginKey) ?? true;

      _syncEngines();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> saveTemplate(String template, {VerificationBackend backend = VerificationBackend.onDevice}) async {
    final now = DateTime.now();
    if (backend == VerificationBackend.onDevice) {
      _template = template;
      _enrolledAt = now;
      _history.clear();
    } else {
      _apiTemplate = template;
      _apiEnrolledAt = now;
      _apiHistory.clear();
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (backend == VerificationBackend.onDevice) {
        await prefs.setString(_templateKey, template);
        await prefs.setString(_enrolledAtKey, now.toIso8601String());
      } else {
        await prefs.setString(_apiTemplateKey, template);
        await prefs.setString(_apiEnrolledAtKey, now.toIso8601String());
      }
    } catch (_) {}
  }

  Future<void> clearTemplate({VerificationBackend backend = VerificationBackend.onDevice}) async {
    if (backend == VerificationBackend.onDevice) {
      _template = null;
      _enrolledAt = null;
      _history.clear();
    } else {
      _apiTemplate = null;
      _apiEnrolledAt = null;
      _apiHistory.clear();
    }
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      if (backend == VerificationBackend.onDevice) {
        await prefs.remove(_templateKey);
        await prefs.remove(_enrolledAtKey);
      } else {
        await prefs.remove(_apiTemplateKey);
        await prefs.remove(_apiEnrolledAtKey);
      }
    } catch (_) {}
  }

  Future<void> setThreshold(double value, {VerificationBackend backend = VerificationBackend.onDevice}) async {
    final rounded = ((value.clamp(minThreshold, maxThreshold) * 100).round()) / 100.0;
    if (backend == VerificationBackend.onDevice) {
      if (rounded == _threshold) return;
      _threshold = rounded;
    } else {
      if (rounded == _apiThreshold) return;
      _apiThreshold = rounded;
    }
    _syncEngines();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble(
        backend == VerificationBackend.onDevice ? _thresholdKey : _apiThresholdKey,
        rounded,
      );
    } catch (_) {}
  }

  Future<void> setApiUrl(String raw) async {
    final normalized = ApiFaceRecognition.normalizeBaseUrl(raw);
    if (normalized == _apiUrl) return;
    _apiUrl = normalized;
    _apiHealth = null;
    _syncEngines();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_apiUrlKey, _apiUrl);
    } catch (_) {}
  }

  Future<void> setApiKey(String raw) async {
    final key = raw.trim();
    if (key == _apiKey) return;
    _apiKey = key;
    _apiHealth = null;
    _syncEngines();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_apiKeyKey, _apiKey);
    } catch (_) {}
  }

  Future<void> setUseGalleryMargin(bool value) async {
    if (_useGalleryMargin == value) return;
    _useGalleryMargin = value;
    _syncEngines();
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_apiGalleryMarginKey, _useGalleryMargin);
    } catch (_) {}
  }

  Future<ApiHealthInfo> checkApiHealth() async {
    _checkingApiHealth = true;
    notifyListeners();
    final info = await FaceRecognition.apiInstance.checkHealth(_apiUrl);
    _apiHealth = info;
    _checkingApiHealth = false;
    notifyListeners();
    return info;
  }

  /// Khusus pengujian unit/widget untuk menyimulasikan status server siap/tidak siap.
  @visibleForTesting
  void setApiHealthForTest(ApiHealthInfo? info) {
    _apiHealth = info;
    _checkingApiHealth = false;
    notifyListeners();
  }

  void recordResult(VerificationRecord record) {
    final list = record.backend == VerificationBackend.onDevice ? _history : _apiHistory;
    list.insert(0, record);
    if (list.length > 20) list.removeLast();
    notifyListeners();
  }

  void clearHistory({VerificationBackend backend = VerificationBackend.onDevice}) {
    if (backend == VerificationBackend.onDevice) {
      _history.clear();
    } else {
      _apiHistory.clear();
    }
    notifyListeners();
  }

  void _syncEngines() {
    final local = FaceRecognition.instance;
    if (local is EmbedderFaceRecognition) {
      local.threshold = _threshold;
    }
    final api = FaceRecognition.apiInstance;
    api.baseUrl = _apiUrl;
    api.apiKey = _apiKey;
    api.threshold = _apiThreshold;
    api.margin = defaultApiMargin;
    api.useGalleryMargin = _useGalleryMargin;
  }
}
