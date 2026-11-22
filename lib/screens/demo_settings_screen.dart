import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../data/demo_settings.dart';
import '../data/session.dart';
import '../facetest/face_test_screens.dart';
import '../widgets/common.dart';

/// Pengganti layar masuk di aplikasi demo: memilih kondisi sesi, lalu mulai.
/// Pilihan diingat di perangkat; data sesi tidak.
class DemoSettingsScreen extends StatefulWidget {
  const DemoSettingsScreen({super.key});

  @override
  State<DemoSettingsScreen> createState() => _DemoSettingsScreenState();
}

class _DemoSettingsScreenState extends State<DemoSettingsScreen> {
  late DemoSettings _s;
  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _s = context.read<Session>().settings;
  }

  Future<void> _openFaceTest() async {
    final s = context.read<Session>();
    await s.setThreshold(_s.threshold);
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FaceTestHomeScreen()));
    if (mounted) setState(() => _s = _s.copyWith(threshold: s.settings.threshold));
  }

  Future<void> _start() async {
    setState(() => _starting = true);
    await context.read<Session>().begin(_s);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const PresentiaLogo(),
                const SizedBox(height: 18),
                const _HeroBanner(),
                const SizedBox(height: 22),
                const Text('Pengaturan demo', style: T.h1),
                const SizedBox(height: 6),
                const Text('Atur kondisi sesi, lalu mulai. Semua yang Anda catat hanya bertahan sampai Anda keluar.', style: T.bodyMuted),
                const SizedBox(height: 20),
                const _GroupLabel('Lokasi saat presensi'),
                _Choice(
                  value: _s.outsideRadius,
                  onChanged: (v) => setState(() => _s = _s.copyWith(outsideRadius: v)),
                  off: const _Option(Icons.my_location_rounded, 'Di dalam radius', 'Lokasi kerja tepat di posisi Anda'),
                  on: const _Option(Icons.wrong_location_outlined, 'Di luar radius', 'Lokasi kerja ±1 km dari Anda'),
                ),
                const SizedBox(height: 18),
                const _GroupLabel('Data awal'),
                _Choice(
                  value: _s.sampleData,
                  onChanged: (v) => setState(() => _s = _s.copyWith(sampleData: v)),
                  off: const _Option(Icons.inbox_outlined, 'Kosong', 'Mulai tanpa riwayat apa pun'),
                  on: const _Option(Icons.history_rounded, 'Contoh data', 'Presensi, izin, sakit, lembur, absen darurat dan kru'),
                ),
                const SizedBox(height: 18),
                const _GroupLabel('Fitur'),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Column(children: [
                    _SwitchRow(
                      icon: Icons.face_retouching_natural_outlined,
                      title: 'Lewati perekaman wajah',
                      subtitle: _s.skipFace
                          ? 'Scan presensi menerima wajah siapa pun, tetap dengan cek liveness.'
                          : 'Wajah direkam dulu, lalu scan presensi harus cocok dengan wajah itu.',
                      value: _s.skipFace,
                      onChanged: (v) => setState(() => _s = _s.copyWith(skipFace: v)),
                    ),
                    const Divider(height: 1, color: AppColors.divider),
                    _SwitchRow(
                      icon: Icons.apps_rounded,
                      title: 'Aktifkan semua menu',
                      subtitle: 'Persetujuan dan Tim saya (atasan), serta Kru Saya (mandor).',
                      value: _s.allMenus,
                      onChanged: (v) => setState(() => _s = _s.copyWith(allMenus: v)),
                    ),
                  ]),
                ),
                const SizedBox(height: 10),
                ThresholdSlider(
                  value: _s.threshold,
                  onChanged: (v) => setState(() => _s = _s.copyWith(threshold: v)),
                  note: _s.skipFace
                      ? 'Dipakai saat perekaman wajah tidak dilewati, dan oleh uji wajah. Bawaan 0,62.'
                      : 'Skor di atas ambang dianggap cocok saat scan presensi. Bawaan 0,62.',
                ),
                const SizedBox(height: 18),
                const _GroupLabel('Alat uji'),
                AppCard(
                  onTap: _openFaceTest,
                  padding: const EdgeInsets.all(12),
                  child: const Row(children: [
                    IconBox(Icons.compare_arrows_rounded, size: 34),
                    SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Uji wajah lintas perangkat', style: T.label),
                        SizedBox(height: 2),
                        Text('Daftarkan wajah di satu ponsel, pindai di ponsel lain, dan bandingkan skornya.', style: T.small),
                      ]),
                    ),
                    Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  ]),
                ),
                const SizedBox(height: 14),
                const InfoBanner(
                  'Aplikasi demo tidak terhubung ke database. Data sesi disimpan sementara di ponsel ini dan dihapus saat Anda menekan Keluar di Profil.',
                  icon: Icons.lock_outline_rounded,
                ),
              ]),
            ),
          ),
          BottomActions(children: [
            PrimaryButton(label: 'Mulai demo', icon: Icons.arrow_forward_rounded, loading: _starting, onPressed: _start),
          ]),
        ]),
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  final String text;
  const _GroupLabel(this.text);
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text, style: T.label));
}

class _Option {
  final IconData icon;
  final String title;
  final String subtitle;
  const _Option(this.icon, this.title, this.subtitle);
}

/// Dua pilihan yang saling meniadakan, ditampilkan berdampingan.
class _Choice extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  final _Option off;
  final _Option on;
  const _Choice({required this.value, required this.onChanged, required this.off, required this.on});

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: _tile(off, !value, () => onChanged(false))),
          const SizedBox(width: 10),
          Expanded(child: _tile(on, value, () => onChanged(true))),
        ]),
      );

  Widget _tile(_Option o, bool selected, VoidCallback onTap) => Semantics(
        selected: selected,
        button: true,
        child: AppCard(
          onTap: onTap,
          color: selected ? AppColors.primaryTint : AppColors.surface,
          borderColor: selected ? AppColors.primary : AppColors.border,
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              IconBox(o.icon, size: 30, bg: selected ? Colors.white : AppColors.primarySoft),
              const Spacer(),
              Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  size: 18, color: selected ? AppColors.primary : AppColors.textFaint),
            ]),
            const SizedBox(height: 10),
            Text(o.title, style: T.label),
            const SizedBox(height: 2),
            Text(o.subtitle, style: T.small),
          ]),
        ),
      );
}

class _SwitchRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _SwitchRow({required this.icon, required this.title, required this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () => onChanged(!value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            IconBox(icon, size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: T.label),
                const SizedBox(height: 2),
                Text(subtitle, style: T.small),
              ]),
            ),
            const SizedBox(width: 8),
            Switch(
              value: value,
              onChanged: onChanged,
              activeTrackColor: AppColors.primary,
              activeThumbColor: Colors.white,
            ),
          ]),
        ),
      );
}

/// Banner pembuka (sama dengan aplikasi utama): siluet gedung proyek, cincin geofence dan lencana verifikasi.
class _HeroBanner extends StatelessWidget {
  const _HeroBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 150,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE6F3F1), Color(0xFFCFE6E2)],
        ),
        border: Border.all(color: AppColors.primaryLine),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _HeroPainter())),
          Center(
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: const [BoxShadow(color: Color(0x220E6B63), blurRadius: 16, offset: Offset(0, 6))],
              ),
              child: const Center(child: PresentiaMark(size: 36)),
            ),
          ),
          Positioned(left: 14, top: 14, child: _floatChip(Icons.science_outlined, 'Demo')),
          Positioned(right: 14, bottom: 14, child: _floatChip(Icons.place_outlined, 'Lokasi')),
        ]),
      ),
    );
  }

  Widget _floatChip(IconData icon, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(235),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.primaryLine),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: AppColors.primary),
          const SizedBox(width: 4),
          Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.text)),
          const SizedBox(width: 4),
          const Icon(Icons.check_circle_rounded, size: 12, color: AppColors.primary),
        ]),
      );
}

class _HeroPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size s) {
    final line = Paint()
      ..color = const Color(0x330E6B63)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final fill = Paint()..color = const Color(0x140E6B63);

    void building(double x, double w, double h, int cols) {
      final r = Rect.fromLTWH(x, s.height - h, w, h);
      canvas.drawRect(r, fill);
      canvas.drawRect(r, line);
      final rows = (h / 14).floor();
      for (var i = 1; i < rows; i++) {
        canvas.drawLine(Offset(r.left, r.top + i * 14), Offset(r.right, r.top + i * 14), line);
      }
      for (var j = 1; j < cols; j++) {
        final xx = r.left + j * w / cols;
        canvas.drawLine(Offset(xx, r.top), Offset(xx, r.bottom), line);
      }
    }

    building(s.width * 0.04, 46, s.height * 0.52, 3);
    building(s.width * 0.04 + 52, 34, s.height * 0.36, 2);
    building(s.width - 100, 40, s.height * 0.62, 3);
    building(s.width - 54, 42, s.height * 0.44, 3);

    final crane = Paint()
      ..color = const Color(0x4D0E6B63)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    final cx = s.width - 112.0;
    canvas.drawLine(Offset(cx, s.height), Offset(cx, s.height * 0.16), crane);
    canvas.drawLine(Offset(cx - 34, s.height * 0.16), Offset(cx + 48, s.height * 0.16), crane);
    canvas.drawLine(Offset(cx + 40, s.height * 0.16), Offset(cx + 40, s.height * 0.32), crane);

    final c = Offset(s.width / 2, s.height / 2);
    for (var i = 0; i < 3; i++) {
      final ring = Paint()
        ..color = Color.fromARGB(90 - i * 25, 14, 107, 99)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3;
      _dashedCircle(canvas, c, 44.0 + i * 24, ring);
    }
  }

  void _dashedCircle(Canvas canvas, Offset c, double r, Paint p) {
    const dash = 0.12;
    for (double a = 0; a < 2 * math.pi; a += dash * 2) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), a, dash, false, p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
