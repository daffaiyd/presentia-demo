import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/face_engine.dart';

/// Uji wajah lintas perangkat: wajah didaftarkan di satu ponsel, dipindah lewat kode QR atau
/// file, lalu dipindai di ponsel lain. Semua data uji hanya ada di ponsel ini (tidak ada server)
/// dan bertahan sampai "Hapus semua data uji".

/// Satu wajah terdaftar: vektor rata-rata + sampel, sama seperti perekaman wajah di aplikasi.
class TestPerson {
  final String id;
  final String name;

  /// Model ponsel tempat wajah ini direkam.
  final String device;
  final DateTime createdAt;

  /// true = diambil dari ponsel lain (QR / file).
  final bool imported;
  final List<List<double>> vectors;

  const TestPerson({
    required this.id,
    required this.name,
    required this.device,
    required this.createdAt,
    required this.imported,
    required this.vectors,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'device': device,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'imported': imported,
        'vectors': vectors,
      };

  factory TestPerson.fromJson(Map m) => TestPerson(
        id: m['id'].toString(),
        name: m['name'].toString(),
        device: m['device'].toString(),
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['createdAt'] as num).toInt()),
        imported: m['imported'] == true,
        vectors: [
          for (final v in m['vectors'] as List) [for (final x in v as List) (x as num).toDouble()]
        ],
      );

  static String makeId(String name, String device, DateTime createdAt) =>
      '${createdAt.millisecondsSinceEpoch}-${(name + device).hashCode.toUnsigned(32).toRadixString(36)}';
}

/// Lingkungan cahaya saat scan uji.
enum Lighting { terang, redup, belakang }

extension LightingX on Lighting {
  String get label => switch (this) {
        Lighting.terang => 'Terang',
        Lighting.redup => 'Redup',
        Lighting.belakang => 'Cahaya dari belakang',
      };
}

/// Satu percobaan scan. Skor mentah disimpan agar hasil bisa dihitung ulang untuk ambang mana pun.
class TestScan {
  final DateTime time;

  /// Ponsel yang memindai (ponsel ini).
  final String scanDevice;
  final String personId;
  final String personName;

  /// Ponsel tempat wajah yang dicocokkan direkam.
  final String registerDevice;

  /// Siapa yang sebenarnya di depan kamera.
  final String actualName;

  /// true = orang yang sama dengan data terdaftar (percobaan asli), false = orang lain (penyamar).
  final bool genuine;
  final Lighting lighting;
  final double score;

  const TestScan({
    required this.time,
    required this.scanDevice,
    required this.personId,
    required this.personName,
    required this.registerDevice,
    required this.actualName,
    required this.genuine,
    required this.lighting,
    required this.score,
  });

  bool get sameDevice => scanDevice == registerDevice;
  bool accepted(double threshold) => score >= threshold;

  /// Benar = orang asli diterima, atau penyamar ditolak.
  bool correct(double threshold) => accepted(threshold) == genuine;

  Map<String, dynamic> toJson() => {
        'time': time.millisecondsSinceEpoch,
        'scanDevice': scanDevice,
        'personId': personId,
        'personName': personName,
        'registerDevice': registerDevice,
        'actualName': actualName,
        'genuine': genuine,
        'lighting': lighting.name,
        'score': score,
      };

  factory TestScan.fromJson(Map m) => TestScan(
        time: DateTime.fromMillisecondsSinceEpoch((m['time'] as num).toInt()),
        scanDevice: m['scanDevice'].toString(),
        personId: m['personId'].toString(),
        personName: m['personName'].toString(),
        registerDevice: m['registerDevice'].toString(),
        actualName: m['actualName'].toString(),
        genuine: m['genuine'] == true,
        lighting: Lighting.values.firstWhere((l) => l.name == m['lighting'], orElse: () => Lighting.terang),
        score: (m['score'] as num).toDouble(),
      );
}

// ------------------------------------------------------------------ kode pemindahan (QR / file)

/// Kode teks berisi nama, ponsel asal dan vektor wajah. Tiap vektor dikuantisasi ke 8 bit
/// dengan skala sendiri agar muat di satu kode QR (±1,1 KB).
class FaceCode {
  static const prefix = 'PFT1:';

  static String encode(TestPerson p) {
    final b = BytesBuilder();
    void str(String s) {
      final u = utf8.encode(s);
      final n = math.min(u.length, 255);
      b.addByte(n);
      b.add(u.sublist(0, n));
    }

    str(p.name);
    str(p.device);
    final t = ByteData(8)..setInt64(0, p.createdAt.millisecondsSinceEpoch);
    b.add(t.buffer.asUint8List());
    final dim = p.vectors.isEmpty ? 0 : p.vectors.first.length;
    b.addByte(p.vectors.length);
    b.add((ByteData(2)..setUint16(0, dim)).buffer.asUint8List());
    for (final v in p.vectors) {
      var scale = 0.0;
      for (final x in v) {
        scale = math.max(scale, x.abs());
      }
      if (scale == 0) scale = 1;
      b.add((ByteData(4)..setFloat32(0, scale)).buffer.asUint8List());
      final q = Int8List(dim);
      for (var i = 0; i < dim; i++) {
        q[i] = (v[i] / scale * 127).round().clamp(-127, 127);
      }
      b.add(q.buffer.asUint8List());
    }
    return prefix + base64Url.encode(b.toBytes());
  }

  /// Null bila kode tidak dikenali.
  static TestPerson? decode(String raw) {
    final text = raw.trim();
    if (!text.startsWith(prefix)) return null;
    try {
      final bytes = base64Url.decode(text.substring(prefix.length));
      final d = ByteData.sublistView(bytes);
      var o = 0;
      String str() {
        final n = bytes[o++];
        final s = utf8.decode(bytes.sublist(o, o + n));
        o += n;
        return s;
      }

      final name = str();
      final device = str();
      final created = DateTime.fromMillisecondsSinceEpoch(d.getInt64(o));
      o += 8;
      final count = bytes[o++];
      final dim = d.getUint16(o);
      o += 2;
      final vectors = <List<double>>[];
      for (var k = 0; k < count; k++) {
        final scale = d.getFloat32(o);
        o += 4;
        final v = List<double>.generate(dim, (i) => d.getInt8(o + i) / 127 * scale);
        o += dim;
        vectors.add(FaceEngine.normalize(v));
      }
      if (name.isEmpty || vectors.isEmpty) return null;
      return TestPerson(
        id: TestPerson.makeId(name, device, created),
        name: name,
        device: device,
        createdAt: created,
        imported: true,
        vectors: vectors,
      );
    } catch (_) {
      return null;
    }
  }
}

// ------------------------------------------------------------------ ringkasan

/// Ringkasan scan untuk satu pasangan ponsel daftar → ponsel scan.
class PairStats {
  final String registerDevice;
  final String scanDevice;
  final List<TestScan> scans;
  PairStats(this.registerDevice, this.scanDevice, this.scans);

  bool get sameDevice => registerDevice == scanDevice;
  Iterable<TestScan> get genuine => scans.where((s) => s.genuine);
  Iterable<TestScan> get impostor => scans.where((s) => !s.genuine);

  int falseRejects(double t) => genuine.where((s) => !s.accepted(t)).length;
  int falseAccepts(double t) => impostor.where((s) => s.accepted(t)).length;

  double? get minGenuine => genuine.isEmpty ? null : genuine.map((s) => s.score).reduce(math.min);
  double? get maxImpostor => impostor.isEmpty ? null : impostor.map((s) => s.score).reduce(math.max);
  double? get avgGenuine => genuine.isEmpty ? null : genuine.map((s) => s.score).reduce((a, b) => a + b) / genuine.length;

  /// true bila skor asli terendah masih di atas skor penyamar tertinggi (satu ambang bisa memisahkan).
  bool? get separable {
    final g = minGenuine, i = maxImpostor;
    if (g == null || i == null) return null;
    return g > i;
  }
}

List<PairStats> pairStats(List<TestScan> scans) {
  final map = <String, PairStats>{};
  for (final s in scans) {
    map.putIfAbsent('${s.registerDevice}\u0000${s.scanDevice}', () => PairStats(s.registerDevice, s.scanDevice, [])).scans.add(s);
  }
  final list = map.values.toList()
    ..sort((a, b) {
      if (a.sameDevice != b.sameDevice) return a.sameDevice ? -1 : 1;
      return a.registerDevice.compareTo(b.registerDevice);
    });
  return list;
}

String toCsv(List<TestScan> scans, double threshold) {
  String q(String s) => '"${s.replaceAll('"', '""')}"';
  final rows = <String>[
    'waktu,ponsel_scan,nama_terdaftar,ponsel_daftar,ponsel_sama,orang_di_kamera,jenis,cahaya,skor,ambang,hasil,benar',
    for (final s in scans)
      [
        s.time.toIso8601String(),
        q(s.scanDevice),
        q(s.personName),
        q(s.registerDevice),
        s.sameDevice ? 'ya' : 'tidak',
        q(s.actualName),
        s.genuine ? 'asli' : 'penyamar',
        q(s.lighting.label),
        s.score.toStringAsFixed(4),
        threshold.toStringAsFixed(2),
        s.accepted(threshold) ? 'cocok' : 'tidak cocok',
        s.correct(threshold) ? 'ya' : 'tidak',
      ].join(','),
  ];
  return '${rows.join('\n')}\n';
}

// ------------------------------------------------------------------ penyimpanan

class FaceTestStore extends ChangeNotifier {
  FaceTestStore._();
  static final FaceTestStore instance = FaceTestStore._();

  static const _key = 'face_test_v1';

  bool loaded = false;
  String device = 'Ponsel ini';
  List<TestPerson> people = [];
  List<TestScan> scans = [];

  Future<void> load() async {
    if (loaded) return;
    device = await _deviceName();
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw != null) {
        final m = jsonDecode(raw) as Map;
        people = [for (final p in m['people'] as List? ?? const []) TestPerson.fromJson(p as Map)];
        scans = [for (final s in m['scans'] as List? ?? const []) TestScan.fromJson(s as Map)];
      }
    } catch (e) {
      debugPrint('face test load: $e');
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    notifyListeners();
    try {
      await (await SharedPreferences.getInstance()).setString(
        _key,
        jsonEncode({
          'people': [for (final p in people) p.toJson()],
          'scans': [for (final s in scans) s.toJson()]
        }),
      );
    } catch (e) {
      debugPrint('face test save: $e');
    }
  }

  static Future<String> _deviceName() async {
    try {
      if (Platform.isAndroid) {
        final a = await DeviceInfoPlugin().androidInfo;
        final brand = a.manufacturer.isEmpty ? '' : '${a.manufacturer[0].toUpperCase()}${a.manufacturer.substring(1)}';
        return a.model.toLowerCase().startsWith(a.manufacturer.toLowerCase()) ? a.model : '$brand ${a.model}'.trim();
      }
    } catch (_) {}
    return 'Ponsel ini';
  }

  Future<TestPerson> register(String name, List<List<double>> vectors) async {
    final now = DateTime.now();
    final p = TestPerson(id: TestPerson.makeId(name, device, now), name: name, device: device, createdAt: now, imported: false, vectors: vectors);
    people = [...people, p];
    await _save();
    return p;
  }

  /// false bila wajah yang sama sudah ada.
  Future<bool> import(TestPerson p) async {
    if (people.any((x) => x.id == p.id)) return false;
    people = [...people, p];
    await _save();
    return true;
  }

  Future<void> removePerson(TestPerson p) async {
    people = people.where((x) => x.id != p.id).toList();
    await _save();
  }

  Future<void> addScan(TestScan s) async {
    scans = [...scans, s];
    await _save();
  }

  Future<void> clearScans() async {
    scans = [];
    await _save();
  }

  Future<void> clearAll() async {
    people = [];
    scans = [];
    await _save();
  }

  /// Nama-nama berbeda yang terdaftar, untuk memilih siapa yang ada di depan kamera.
  List<String> get names {
    final seen = <String>{};
    return [
      for (final p in people)
        if (seen.add(p.name.toLowerCase())) p.name
    ];
  }
}
