import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_face_detection/google_mlkit_face_detection.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../core/theme.dart';
import '../data/session.dart';
import '../screens/face_enroll_screen.dart';
import '../services/face_camera.dart';
import '../services/face_engine.dart';
import '../widgets/common.dart';
import '../widgets/viewfinder.dart';
import 'face_test_data.dart';

/// Angka desimal gaya Indonesia (0,62).
String _fmt(double v) => v.toStringAsFixed(2).replaceAll('.', ',');

String _pct(int n, int of) => of == 0 ? '-' : '${(n * 100 / of).round()}%';

// ------------------------------------------------------------------ ambang

/// Penggeser ambang skor wajah. Nilainya sama dengan ambang di Pengaturan demo.
class ThresholdSlider extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;
  final String? note;
  const ThresholdSlider({super.key, required this.value, required this.onChanged, this.note});

  @override
  Widget build(BuildContext context) => AppCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('Ambang skor wajah', style: T.label)),
            Text(_fmt(value), style: T.h3.copyWith(color: AppColors.primary)),
          ]),
          const SizedBox(height: 2),
          Text(note ?? 'Skor di atas ambang dianggap cocok. Bawaan aplikasi 0,62.', style: T.small),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
            child: Slider(
              value: value.clamp(0.40, 0.85),
              min: 0.40,
              max: 0.85,
              divisions: 45,
              label: _fmt(value),
              activeColor: AppColors.primary,
              onChanged: (v) => onChanged((v * 100).round() / 100),
            ),
          ),
          Row(children: [
            const Text('0,40 · longgar', style: T.tiny),
            const Spacer(),
            if ((value - kFaceMatchThreshold).abs() > 0.001)
              GestureDetector(
                onTap: () => onChanged(kFaceMatchThreshold),
                child: Text('Kembalikan ke 0,62', style: T.tiny.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
              ),
            const Spacer(),
            const Text('ketat · 0,85', style: T.tiny),
          ]),
          const SizedBox(height: 8),
        ]),
      );
}

// ------------------------------------------------------------------ beranda uji

class FaceTestHomeScreen extends StatefulWidget {
  const FaceTestHomeScreen({super.key});

  @override
  State<FaceTestHomeScreen> createState() => _FaceTestHomeScreenState();
}

class _FaceTestHomeScreenState extends State<FaceTestHomeScreen> {
  final store = FaceTestStore.instance;

  @override
  void initState() {
    super.initState();
    store.load();
  }

  void _open(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  Future<void> _importSheet() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Ambil wajah dari ponsel lain', style: T.h3),
            const SizedBox(height: 6),
            const Text('Di ponsel asal, buka wajah yang ingin dipindah lalu tampilkan kodenya.', style: T.bodyMuted),
            const SizedBox(height: 16),
            PrimaryButton(label: 'Pindai kode QR', icon: Icons.qr_code_scanner_rounded, onPressed: () => Navigator.pop(c, 'qr')),
            const SizedBox(height: 10),
            SecondaryButton(label: 'Pilih file wajah', icon: Icons.file_open_outlined, onPressed: () => Navigator.pop(c, 'file')),
          ]),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    TestPerson? p;
    if (choice == 'qr') {
      p = await Navigator.of(context).push<TestPerson>(MaterialPageRoute(builder: (_) => const _QrImportScreen()));
    } else {
      try {
        final f = await FilePicker.pickFile();
        if (f == null) return;
        p = FaceCode.decode(utf8.decode(await f.readAsBytes(), allowMalformed: true));
        if (p == null && mounted) showSnack(context, 'File ini bukan file wajah Presentia.');
      } catch (_) {
        if (mounted) showSnack(context, 'File tidak bisa dibuka.');
      }
    }
    if (p == null || !mounted) return;
    final added = await store.import(p);
    if (mounted) showSnack(context, added ? 'Wajah ${p.name} dari ${p.device} ditambahkan.' : 'Wajah ${p.name} sudah ada di ponsel ini.');
  }

  Future<void> _clearAll() async {
    final ok = await _confirm(
        context, 'Hapus semua data uji?', 'Semua wajah dan riwayat scan di ponsel ini dihapus. Ekspor CSV dulu bila hasilnya masih diperlukan.', 'Hapus');
    if (ok) await store.clearAll();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            ScreenHeader(title: 'Uji wajah lintas perangkat', subtitle: 'Ponsel ini: ${store.device}', back: true),
            Expanded(
              child: !store.loaded
                  ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
                  : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                      const InfoBanner(
                        'Daftarkan wajah di ponsel masing-masing, pindahkan ke ponsel lain lewat kode QR, lalu uji scan. Data uji hanya disimpan di ponsel ini.',
                        icon: Icons.science_outlined,
                      ),
                      const SizedBox(height: 12),
                      ThresholdSlider(value: s.settings.threshold, onChanged: s.setThreshold),
                      const SizedBox(height: 18),
                      SectionTitle('Wajah terdaftar (${store.people.length})'),
                      if (store.people.isEmpty)
                        const EmptyState(icon: Icons.face_outlined, text: 'Belum ada wajah. Daftarkan wajah atau ambil dari ponsel lain.')
                      else
                        for (final p in store.people) ...[
                          _PersonCard(person: p, here: store.device, onTap: () => _personSheet(context, p)),
                          const SizedBox(height: 8),
                        ],
                      const SizedBox(height: 8),
                      SecondaryButton(label: 'Daftarkan wajah', icon: Icons.person_add_alt_rounded, onPressed: () => _open(const _RegisterNameScreen())),
                      const SizedBox(height: 10),
                      SecondaryButton(label: 'Ambil wajah dari ponsel lain', icon: Icons.qr_code_scanner_rounded, onPressed: _importSheet),
                      const SizedBox(height: 18),
                      AppCard(
                        onTap: () => _open(const _ResultsScreen()),
                        color: AppColors.primaryTint,
                        borderColor: AppColors.primaryLine,
                        padding: const EdgeInsets.all(8),
                        child: Row(children: [
                          const IconBox(Icons.insights_rounded, size: 36, bg: Colors.white),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('Hasil', style: T.label),
                              const SizedBox(height: 2),
                              Text(store.scans.isEmpty ? 'Belum ada scan' : '${store.scans.length} scan · ekspor CSV', style: T.small),
                            ]),
                          ),
                          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                        ]),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: TextButton.icon(
                          onPressed: store.people.isEmpty && store.scans.isEmpty ? null : _clearAll,
                          style: TextButton.styleFrom(foregroundColor: AppColors.red),
                          icon: const Icon(Icons.delete_outline_rounded, size: 18),
                          label: const Text('Hapus semua data uji', style: TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ]),
            ),
            BottomActions(children: [
              PrimaryButton(
                label: 'Uji scan',
                icon: Icons.center_focus_strong_rounded,
                onPressed: store.people.isEmpty ? null : () => _open(const _ScanSetupScreen()),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

Future<bool> _confirm(BuildContext context, String title, String body, String action) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
        TextButton(onPressed: () => Navigator.pop(c, true), child: Text(action, style: const TextStyle(color: AppColors.red))),
      ],
    ),
  );
  return ok == true;
}

class _PersonCard extends StatelessWidget {
  final TestPerson person;
  final String here;
  final VoidCallback onTap;
  const _PersonCard({required this.person, required this.here, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final local = person.device == here;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        AvatarInitials(person.name, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(person.name, style: T.label),
            const SizedBox(height: 2),
            Text(local ? 'Direkam di ponsel ini' : 'Direkam di ${person.device}', style: T.small),
          ]),
        ),
        Pill(local ? 'Ponsel ini' : 'Ponsel lain', tone: local ? Tone.success : Tone.info),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
      ]),
    );
  }
}

// ------------------------------------------------------------------ kode wajah (QR / file)

Future<void> _personSheet(BuildContext context, TestPerson p) async {
  final store = FaceTestStore.instance;
  final code = FaceCode.encode(p);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, style: T.h3),
          const SizedBox(height: 4),
          Text('Direkam di ${p.device}', style: T.bodyMuted),
          const SizedBox(height: 16),
          Center(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.border)),
              child: QrImageView(
                data: code,
                size: math.min(MediaQuery.of(c).size.width - 72, 360),
                errorCorrectionLevel: QrErrorCorrectLevel.L,
                backgroundColor: Colors.white,
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
              'Di ponsel lain, buka Uji wajah lintas perangkat, ketuk "Ambil wajah dari ponsel lain", lalu pindai kode ini. Naikkan kecerahan layar bila sulit terbaca.',
              style: T.small),
          const SizedBox(height: 16),
          SecondaryButton(
            label: 'Bagikan sebagai file',
            icon: Icons.ios_share_rounded,
            onPressed: () async {
              final dir = await getTemporaryDirectory();
              final safe = p.name.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
              final f = File('${dir.path}/wajah-$safe.pft');
              await f.writeAsString(code);
              await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'text/plain')], subject: 'Wajah ${p.name} (${p.device})'));
            },
          ),
          const SizedBox(height: 10),
          SecondaryButton(
            label: 'Hapus wajah ini',
            icon: Icons.delete_outline_rounded,
            fg: AppColors.red,
            bg: AppColors.redSoft,
            border: AppColors.redLine,
            onPressed: () async {
              final ok = await _confirm(c, 'Hapus wajah ${p.name}?', 'Riwayat scan yang sudah tercatat tetap disimpan.', 'Hapus');
              if (!ok) return;
              await store.removePerson(p);
              if (c.mounted) Navigator.pop(c);
            },
          ),
        ]),
      ),
    ),
  );
}

class _QrImportScreen extends StatefulWidget {
  const _QrImportScreen();
  @override
  State<_QrImportScreen> createState() => _QrImportScreenState();
}

class _QrImportScreenState extends State<_QrImportScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode], facing: CameraFacing.back);
  bool _done = false;
  String? _hint;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      final p = FaceCode.decode(raw);
      if (p != null) {
        _done = true;
        Navigator.of(context).pop(p);
        return;
      }
      if (_hint == null) setState(() => _hint = 'Kode ini bukan kode wajah Presentia.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            const ScreenHeader(title: 'Pindai kode wajah', subtitle: 'Arahkan kamera ke kode QR di ponsel lain', back: true),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: MobileScanner(
                        controller: _controller,
                        onDetect: _onDetect,
                        errorBuilder: (context, error) => Container(
                          color: AppColors.text,
                          alignment: Alignment.center,
                          padding: const EdgeInsets.all(24),
                          child:
                              const Text('Kamera tidak dapat dibuka. Periksa izin kamera.', style: TextStyle(color: Colors.white), textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_hint != null)
                    InfoBanner(_hint!, tone: Tone.warning, icon: Icons.info_outline_rounded)
                  else
                    const Text('Kode terbaca otomatis. Jaga jarak sekitar 20–30 cm dan hindari pantulan cahaya di layar.', style: T.small),
                ]),
              ),
            ),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ daftar wajah

class _RegisterNameScreen extends StatefulWidget {
  const _RegisterNameScreen();
  @override
  State<_RegisterNameScreen> createState() => _RegisterNameScreenState();
}

class _RegisterNameScreenState extends State<_RegisterNameScreen> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Isi nama terlebih dahulu.');
      return;
    }
    FocusScope.of(context).unfocus();
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await nav.push<bool>(MaterialPageRoute(
      builder: (_) => FaceEnrollScreen(
        subtitle: 'Uji wajah · $name',
        onComplete: (vectors) async {
          await FaceTestStore.instance.register(name, vectors);
          nav.pop(true);
        },
        onCancel: () => nav.pop(false),
      ),
    ));
    if (ok == true) {
      nav.pop();
      messenger.showSnackBar(SnackBar(content: Text('Wajah $name tersimpan.')));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Column(children: [
            const ScreenHeader(title: 'Daftarkan wajah', subtitle: 'Uji wajah lintas perangkat', back: true),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                const Text('Siapa yang akan direkam?', style: T.h2),
                const SizedBox(height: 6),
                const Text('Wajah direkam otomatis seperti saat login pertama: lihat lurus, berkedip, lalu tolehkan kepala.', style: T.bodyMuted),
                const SizedBox(height: 18),
                const Text('Nama', style: T.label),
                const SizedBox(height: 6),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _next(),
                  style: T.body,
                  decoration: fieldDecoration(error: _error),
                ),
              ]),
            ),
            BottomActions(children: [PrimaryButton(label: 'Lanjut ke perekaman', icon: Icons.arrow_forward_rounded, onPressed: _next)]),
          ]),
        ),
      );
}

// ------------------------------------------------------------------ persiapan scan

class _ScanSetupScreen extends StatefulWidget {
  const _ScanSetupScreen();
  @override
  State<_ScanSetupScreen> createState() => _ScanSetupScreenState();
}

class _ScanSetupScreenState extends State<_ScanSetupScreen> {
  final store = FaceTestStore.instance;
  String? _personId;

  /// null = orang yang sama dengan data terdaftar.
  String? _actual;
  Lighting _lighting = Lighting.terang;

  TestPerson? get _person {
    for (final p in store.people) {
      if (p.id == _personId) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final person = _person;
        final others = person == null ? <String>[] : store.names.where((n) => n.toLowerCase() != person.name.toLowerCase()).toList();
        if (_actual != null && !others.contains(_actual)) _actual = null;
        return Scaffold(
          body: SafeArea(
            child: Column(children: [
              const ScreenHeader(title: 'Uji scan', subtitle: 'Atur percobaan, lalu mulai', back: true),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                  const Text('1. Cocokkan dengan wajah', style: T.label),
                  const SizedBox(height: 8),
                  for (final p in store.people) ...[
                    _Selectable(
                      selected: p.id == _personId,
                      onTap: () => setState(() => _personId = p.id),
                      title: p.name,
                      subtitle: p.device == store.device ? 'Direkam di ponsel ini' : 'Direkam di ${p.device}',
                    ),
                    const SizedBox(height: 8),
                  ],
                  const SizedBox(height: 10),
                  const Text('2. Siapa yang ada di depan kamera?', style: T.label),
                  const SizedBox(height: 8),
                  if (person == null)
                    const Text('Pilih wajah di langkah 1 terlebih dahulu.', style: T.small)
                  else
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      _chip('${person.name} sendiri (asli)', _actual == null, () => setState(() => _actual = null)),
                      for (final n in others) _chip('$n (penyamar)', _actual == n, () => setState(() => _actual = n)),
                    ]),
                  const SizedBox(height: 18),
                  const Text('3. Cahaya', style: T.label),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final l in Lighting.values) _chip(l.label, _lighting == l, () => setState(() => _lighting = l)),
                  ]),
                  const SizedBox(height: 16),
                  const InfoBanner(
                    'Percobaan penyamar: orang lain sengaja dipindai sebagai wajah terpilih, untuk menghitung berapa kali sistem keliru menerima.',
                    icon: Icons.info_outline_rounded,
                  ),
                ]),
              ),
              BottomActions(children: [
                PrimaryButton(
                  label: 'Mulai scan',
                  icon: Icons.center_focus_strong_rounded,
                  onPressed: person == null
                      ? null
                      : () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => _TestScanScreen(person: person, actualName: _actual ?? person.name, genuine: _actual == null, lighting: _lighting),
                          )),
                ),
              ]),
            ]),
          ),
        );
      },
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
        selectedColor: AppColors.primarySoft,
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? AppColors.primary : AppColors.border),
        labelStyle: TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600, color: selected ? AppColors.primary : AppColors.text),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      );
}

class _Selectable extends StatelessWidget {
  final bool selected;
  final VoidCallback onTap;
  final String title;
  final String subtitle;
  const _Selectable({required this.selected, required this.onTap, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        color: selected ? AppColors.primaryTint : AppColors.surface,
        borderColor: selected ? AppColors.primary : AppColors.border,
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          AvatarInitials(title, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.label),
              const SizedBox(height: 2),
              Text(subtitle, style: T.small),
            ]),
          ),
          Icon(selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
              size: 20, color: selected ? AppColors.primary : AppColors.textFaint),
        ]),
      );
}

// ------------------------------------------------------------------ scan uji

enum _Phase { detecting, matching, done }

class _TestScanScreen extends StatefulWidget {
  final TestPerson person;
  final String actualName;
  final bool genuine;
  final Lighting lighting;
  const _TestScanScreen({required this.person, required this.actualName, required this.genuine, required this.lighting});

  @override
  State<_TestScanScreen> createState() => _TestScanScreenState();
}

class _TestScanScreenState extends State<_TestScanScreen> with WidgetsBindingObserver {
  final _cam = FaceCamera();
  late List<LivenessStep> _steps;
  int _stepIndex = 0;
  late final LivenessTracker _tracker;
  _Phase _phase = _Phase.detecting;
  String? _hint;
  String? _cameraError;
  bool _faceSeen = false;
  TestScan? _last;
  int _count = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _steps = _challenge();
    _tracker = LivenessTracker(_steps.first);
    _start();
  }

  List<LivenessStep> _challenge() => [LivenessStep.blink, math.Random().nextBool() ? LivenessStep.turn : LivenessStep.smile];

  Future<void> _start() async {
    final err = await _cam.init();
    if (!mounted) return;
    if (err != null) {
      setState(() => _cameraError = err);
      return;
    }
    _cam.onFaces = _onFaces;
    setState(() {});
    await _cam.startStream();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      if (_cam.ready && _phase == _Phase.detecting) _cam.stopStream();
    } else if (state == AppLifecycleState.resumed) {
      if (_cameraError != null) {
        _cameraError = null;
        _start();
      } else if (_cam.ready && _phase == _Phase.detecting) {
        _cam.startStream();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cam.dispose();
    super.dispose();
  }

  void _onFaces(List<Face> faces, Size upright) {
    if (!mounted || _phase != _Phase.detecting) return;
    String? hint;
    if (faces.isEmpty) {
      hint = 'Wajah belum terdeteksi';
      _faceSeen = false;
    } else if (faces.length > 1) {
      hint = 'Pastikan hanya satu wajah di bingkai';
    } else {
      _faceSeen = true;
      hint = framingHint(faces.first, upright);
      if (hint == null && _tracker.feed(faces.first)) {
        if (_stepIndex < _steps.length - 1) {
          _stepIndex++;
          _tracker.reset(_steps[_stepIndex]);
          setState(() => _hint = null);
          return;
        }
        _match();
        return;
      }
    }
    if (hint != _hint) setState(() => _hint = hint);
  }

  Future<void> _match() async {
    setState(() {
      _phase = _Phase.matching;
      _hint = null;
    });
    final r = await _cam.captureEmbedding();
    if (!mounted) return;
    if (!r.ok) {
      // Gagal mengambil wajah: tidak dicatat, ulangi.
      _again(embedErrorText(r.error));
      return;
    }
    final store = FaceTestStore.instance;
    final scan = TestScan(
      time: DateTime.now(),
      scanDevice: store.device,
      personId: widget.person.id,
      personName: widget.person.name,
      registerDevice: widget.person.device,
      actualName: widget.actualName,
      genuine: widget.genuine,
      lighting: widget.lighting,
      score: FaceEngine.matchScore(r.vector!, widget.person.vectors),
    );
    await store.addScan(scan);
    if (!mounted) return;
    setState(() {
      _last = scan;
      _count++;
      _phase = _Phase.done;
    });
  }

  Future<void> _again([String? hint]) async {
    _steps = _challenge();
    _stepIndex = 0;
    _tracker.reset(_steps.first);
    setState(() {
      _phase = _Phase.detecting;
      _hint = hint;
      _last = hint == null ? null : _last;
    });
    await _cam.startStream();
  }

  @override
  Widget build(BuildContext context) {
    final threshold = context.watch<Session>().settings.threshold;
    final step = _steps[_stepIndex];
    final last = _last;
    final accepted = last?.accepted(threshold) ?? false;
    final instruction = switch (_phase) {
      _Phase.matching => 'Menghitung skor…',
      _Phase.done => accepted ? 'Cocok' : 'Tidak cocok',
      _Phase.detecting => _hint ?? step.instruction,
    };
    final sameDevice = widget.person.device == FaceTestStore.instance.device;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: 'Uji scan',
            subtitle: '${widget.person.name} · ${sameDevice ? 'ponsel sama' : 'dari ${widget.person.device}'}',
            back: true,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  Pill(widget.genuine ? 'Asli: ${widget.actualName}' : 'Penyamar: ${widget.actualName}', tone: widget.genuine ? Tone.success : Tone.warning),
                  Pill(widget.lighting.label, tone: Tone.neutral, icon: Icons.light_mode_outlined),
                  Pill('$_count scan', tone: Tone.neutral),
                ]),
                const SizedBox(height: 12),
                Viewfinder(
                  controller: _cam.controller,
                  instruction: instruction,
                  instructionIcon: _phase == _Phase.done
                      ? (accepted ? Icons.check_circle_outline_rounded : Icons.cancel_outlined)
                      : (_hint != null ? Icons.info_outline_rounded : step.icon),
                  success: _phase == _Phase.done && accepted,
                  busy: _faceSeen && _phase == _Phase.detecting,
                  errorText: _cameraError,
                ),
                if (last != null && _phase == _Phase.done) ...[
                  const SizedBox(height: 14),
                  _ResultCard(scan: last, threshold: threshold),
                ],
                if (_cameraError != null) ...[
                  const SizedBox(height: 12),
                  InfoBanner(_cameraError!, tone: Tone.danger, icon: Icons.no_photography_outlined),
                ],
              ]),
            ),
          ),
          BottomActions(children: [
            PrimaryButton(label: 'Scan lagi', icon: Icons.refresh_rounded, onPressed: _phase == _Phase.done ? () => _again() : null),
            SecondaryButton(label: 'Selesai', onPressed: () => Navigator.of(context).pop()),
          ]),
        ]),
      ),
    );
  }
}

class _ResultCard extends StatelessWidget {
  final TestScan scan;
  final double threshold;
  const _ResultCard({required this.scan, required this.threshold});

  @override
  Widget build(BuildContext context) {
    final accepted = scan.accepted(threshold);
    final correct = scan.correct(threshold);
    return AppCard(
      child: Row(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Skor', style: T.small),
          Text(_fmt(scan.score), style: T.h1.copyWith(color: accepted ? AppColors.primary : AppColors.red)),
          Text('Ambang ${_fmt(threshold)}', style: T.tiny),
        ]),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Pill(accepted ? 'Cocok' : 'Tidak cocok', tone: accepted ? Tone.success : Tone.danger),
            const SizedBox(height: 8),
            Pill(correct ? 'Keputusan benar' : (scan.genuine ? 'Keliru: orang asli ditolak' : 'Keliru: penyamar diterima'),
                tone: correct ? Tone.success : Tone.warning, icon: correct ? Icons.check_rounded : Icons.warning_amber_rounded),
          ]),
        ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ hasil

class _ResultsScreen extends StatelessWidget {
  const _ResultsScreen();

  Future<void> _export(BuildContext context, FaceTestStore store, double threshold) async {
    final dir = await getTemporaryDirectory();
    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}-${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    final safe = store.device.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-');
    final f = File('${dir.path}/uji-wajah-$safe-$stamp.csv');
    await f.writeAsString(toCsv(store.scans, threshold));
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'text/csv')], subject: 'Hasil uji wajah · ${store.device}'));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final store = FaceTestStore.instance;
    final t = s.settings.threshold;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final pairs = pairStats(store.scans);
        final recent = store.scans.reversed.take(30).toList();
        return Scaffold(
          body: SafeArea(
            child: Column(children: [
              ScreenHeader(title: 'Hasil uji', subtitle: '${store.scans.length} scan di ${store.device}', back: true),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                  ThresholdSlider(value: t, onChanged: s.setThreshold, note: 'Geser untuk menghitung ulang hasil tanpa scan ulang.'),
                  const SizedBox(height: 16),
                  if (pairs.isEmpty) const EmptyState(icon: Icons.insights_rounded, text: 'Belum ada scan. Mulai dari Uji scan.'),
                  for (final p in pairs) ...[
                    _PairCard(stats: p, threshold: t),
                    const SizedBox(height: 10),
                  ],
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    const SectionTitle('Scan terakhir'),
                    AppCard(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: Column(children: [
                        for (var i = 0; i < recent.length; i++) ...[
                          if (i > 0) const Divider(height: 1, color: AppColors.divider),
                          _ScanRow(scan: recent[i], threshold: t),
                        ],
                      ]),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: TextButton(
                        onPressed: () async {
                          if (await _confirm(context, 'Hapus riwayat scan?', 'Wajah terdaftar tetap disimpan.', 'Hapus')) await store.clearScans();
                        },
                        style: TextButton.styleFrom(foregroundColor: AppColors.red),
                        child: const Text('Hapus riwayat scan', style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ],
                ]),
              ),
              BottomActions(children: [
                PrimaryButton(
                  label: 'Ekspor CSV',
                  icon: Icons.ios_share_rounded,
                  onPressed: store.scans.isEmpty ? null : () => _export(context, store, t),
                ),
              ]),
            ]),
          ),
        );
      },
    );
  }
}

class _PairCard extends StatelessWidget {
  final PairStats stats;
  final double threshold;
  const _PairCard({required this.stats, required this.threshold});

  @override
  Widget build(BuildContext context) {
    final g = stats.genuine.length, i = stats.impostor.length;
    final fr = stats.falseRejects(threshold), fa = stats.falseAccepts(threshold);
    final sep = stats.separable;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(stats.sameDevice ? stats.scanDevice : '${stats.registerDevice} → ${stats.scanDevice}', style: T.title),
          ),
          Pill(stats.sameDevice ? 'Ponsel sama' : 'Beda ponsel', tone: stats.sameDevice ? Tone.neutral : Tone.info),
        ]),
        const SizedBox(height: 2),
        Text(stats.sameDevice ? 'Didaftarkan dan dipindai di ponsel yang sama' : 'Didaftarkan di ${stats.registerDevice}, dipindai di ${stats.scanDevice}',
            style: T.small),
        const SizedBox(height: 8),
        const Divider(height: 1, color: AppColors.divider),
        const SizedBox(height: 4),
        KV('Scan asli', g == 0 ? '-' : '$g · ditolak keliru $fr (${_pct(fr, g)})', valueColor: fr > 0 ? AppColors.red : null),
        KV('Scan penyamar', i == 0 ? '-' : '$i · diterima keliru $fa (${_pct(fa, i)})', valueColor: fa > 0 ? AppColors.red : null),
        KV('Skor asli rata-rata', stats.avgGenuine == null ? '-' : _fmt(stats.avgGenuine!)),
        KV('Skor asli terendah', stats.minGenuine == null ? '-' : _fmt(stats.minGenuine!)),
        KV('Skor penyamar tertinggi', stats.maxImpostor == null ? '-' : _fmt(stats.maxImpostor!)),
        if (sep != null) ...[
          const SizedBox(height: 8),
          sep
              ? InfoBanner(
                  'Satu ambang bisa memisahkan: pilih di antara ${_fmt(stats.maxImpostor!)} dan ${_fmt(stats.minGenuine!)}.',
                  icon: Icons.check_circle_outline_rounded,
                )
              : const InfoBanner(
                  'Skor asli dan penyamar bertumpuk: tidak ada ambang yang bebas keliru untuk pasangan ponsel ini.',
                  tone: Tone.warning,
                  icon: Icons.warning_amber_rounded,
                ),
        ],
      ]),
    );
  }
}

class _ScanRow extends StatelessWidget {
  final TestScan scan;
  final double threshold;
  const _ScanRow({required this.scan, required this.threshold});

  @override
  Widget build(BuildContext context) {
    final t = scan.time;
    final hhmm = '${t.hour.toString().padLeft(2, '0')}.${t.minute.toString().padLeft(2, '0')}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(scan.genuine ? scan.personName : '${scan.actualName} sebagai ${scan.personName}', style: T.label),
            const SizedBox(height: 2),
            Text('$hhmm · ${scan.lighting.label} · ${scan.sameDevice ? 'ponsel sama' : 'dari ${scan.registerDevice}'}', style: T.tiny),
          ]),
        ),
        Text(_fmt(scan.score), style: T.label.copyWith(color: scan.accepted(threshold) ? AppColors.primary : AppColors.red)),
        const SizedBox(width: 8),
        Icon(scan.correct(threshold) ? Icons.check_circle_rounded : Icons.error_rounded,
            size: 18, color: scan.correct(threshold) ? AppColors.primary : AppColors.amber),
      ]),
    );
  }
}
