import 'package:shared_preferences/shared_preferences.dart';

import '../services/face_engine.dart';

/// Pilihan di layar Pengaturan demo. Hanya pilihan ini yang diingat di perangkat;
/// data sesi (presensi, pengajuan, wajah, kru) selalu hilang saat sesi diakhiri.
class DemoSettings {
  /// true = titik lokasi kerja diletakkan ±1 km dari ponsel, jadi presensi selalu di luar radius.
  final bool outsideRadius;

  /// true = sesi dimulai dengan contoh riwayat (presensi, izin, sakit, lembur, absen darurat, kru).
  final bool sampleData;

  /// true = tanpa perekaman wajah; scan presensi hanya memeriksa liveness dan menerima wajah siapa pun.
  /// false = wajah direkam dulu ("Kenali wajah Anda") dan scan presensi harus cocok dengan rekaman itu.
  final bool skipFace;

  /// true = akun sekaligus atasan (Persetujuan, Tim saya) dan mandor (Kru Saya).
  final bool allMenus;

  /// Ambang skor kecocokan wajah (kemiripan kosinus). Dipakai scan presensi saat perekaman wajah
  /// tidak dilewati, dan oleh uji wajah lintas perangkat.
  final double threshold;

  const DemoSettings({this.outsideRadius = false, this.sampleData = true, this.skipFace = true, this.allMenus = true, this.threshold = kFaceMatchThreshold});

  DemoSettings copyWith({bool? outsideRadius, bool? sampleData, bool? skipFace, bool? allMenus, double? threshold}) => DemoSettings(
        outsideRadius: outsideRadius ?? this.outsideRadius,
        sampleData: sampleData ?? this.sampleData,
        skipFace: skipFace ?? this.skipFace,
        allMenus: allMenus ?? this.allMenus,
        threshold: threshold ?? this.threshold,
      );

  static const _prefix = 'demo_setting_';

  static Future<DemoSettings> load() async {
    try {
      final p = await SharedPreferences.getInstance();
      const d = DemoSettings();
      return DemoSettings(
        outsideRadius: p.getBool('${_prefix}outside') ?? d.outsideRadius,
        sampleData: p.getBool('${_prefix}sample') ?? d.sampleData,
        skipFace: p.getBool('${_prefix}skipFace') ?? d.skipFace,
        allMenus: p.getBool('${_prefix}allMenus') ?? d.allMenus,
        threshold: p.getDouble('${_prefix}threshold') ?? d.threshold,
      );
    } catch (_) {
      return const DemoSettings();
    }
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool('${_prefix}outside', outsideRadius);
      await p.setBool('${_prefix}sample', sampleData);
      await p.setBool('${_prefix}skipFace', skipFace);
      await p.setBool('${_prefix}allMenus', allMenus);
      await p.setDouble('${_prefix}threshold', threshold);
    } catch (_) {}
  }
}
