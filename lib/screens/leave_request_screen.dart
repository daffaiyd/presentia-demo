import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/calendar_sheet.dart';
import '../widgets/common.dart';
import 'request_status_screen.dart';

class LeaveRequestScreen extends StatefulWidget {
  const LeaveRequestScreen({super.key});

  @override
  State<LeaveRequestScreen> createState() => _LeaveRequestScreenState();
}

/// Foto dikecilkan di perangkat agar muat di Firestore (batas aturan ±350 KB).
Uint8List? compressPhoto(Uint8List bytes) {
  const maxBytes = 340 * 1024;
  if (bytes.length <= maxBytes) return bytes;
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  var image = decoded;
  for (final (width, quality) in [(1280, 70), (1080, 60), (900, 55), (720, 50), (600, 45)]) {
    if (image.width > width) image = img.copyResize(decoded, width: width);
    final out = Uint8List.fromList(img.encodeJpg(image, quality: quality));
    if (out.length <= maxBytes) return out;
  }
  return null;
}

class _LeaveRequestScreenState extends State<LeaveRequestScreen> {
  static const _maxPhotoBytes = 10 * 1024 * 1024;

  // sakit | keluarga | tugas_luar
  String _kind = 'keluarga';
  late DateTime _start;
  late DateTime _end;
  final _reason = TextEditingController();
  Uint8List? _photo;
  String? _photoName;
  String? _reasonError;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _start = Fmt.dayOnly(DateTime.now());
    _end = _start;
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool start) async {
    final today = Fmt.dayOnly(DateTime.now());
    final first = start ? today.subtract(const Duration(days: 30)) : _start;
    final picked = await showCalendarSheet(
      context,
      initial: start ? _start : _end,
      first: first,
      last: today.add(const Duration(days: 90)),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _start = picked;
        if (_end.isBefore(_start)) _end = _start;
      } else {
        _end = picked;
      }
    });
  }

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined, color: AppColors.primary),
            title: const Text('Ambil foto', style: T.title),
            onTap: () => Navigator.pop(c, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined, color: AppColors.primary),
            title: const Text('Pilih dari galeri', style: T.title),
            onTap: () => Navigator.pop(c, ImageSource.gallery),
          ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (source == null) return;
    try {
      final x = await ImagePicker().pickImage(source: source, maxWidth: 1280, imageQuality: 70);
      if (x == null) return;
      final raw = await x.readAsBytes();
      if (raw.length > _maxPhotoBytes) {
        if (mounted) showSnack(context, 'Ukuran foto melebihi 10 MB.');
        return;
      }
      final lower = x.name.toLowerCase();
      if (!(lower.endsWith('.jpg') || lower.endsWith('.jpeg') || lower.endsWith('.png'))) {
        if (mounted) showSnack(context, 'Format foto harus JPG atau PNG.');
        return;
      }
      final small = await compute(compressPhoto, raw);
      if (small == null) {
        if (mounted) showSnack(context, 'Foto tidak bisa diproses. Coba foto lain.');
        return;
      }
      setState(() {
        _photo = small;
        _photoName = x.name.replaceAll(RegExp(r'\.(png|jpeg)$', caseSensitive: false), '.jpg');
      });
    } catch (_) {
      if (mounted) showSnack(context, 'Tidak dapat membuka kamera atau galeri.');
    }
  }

  Future<void> _submit() async {
    final text = _reason.text.trim();
    if (text.length < 5) {
      setState(() => _reasonError = 'Tuliskan alasan pengajuan.');
      return;
    }
    setState(() {
      _reasonError = null;
      _sending = true;
    });
    final s = context.read<Session>();
    try {
      final draft = s.draft(
        type: _kind == 'sakit' ? RequestType.sakit : RequestType.izin,
        category: _kind == 'sakit' ? null : _kind,
        startDate: _start,
        endDate: _end,
        reason: text,
        photoName: _photoName,
      );
      final r = await s.submitRequest(draft, photo: _photo);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => RequestStatusScreen(request: r)));
    } on AuthFailure catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (_) {
      if (mounted) showSnack(context, 'Gagal mengirim pengajuan. Periksa koneksi lalu coba lagi.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Pengajuan Izin', subtitle: 'Ditinjau ${s.employee?.supervisorName ?? 'admin perusahaan'}'),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              const Text('Keperluan Izin', style: T.label),
              const SizedBox(height: 8),
              Row(children: [
                _kindChip('sakit', 'Sakit', Icons.medical_services_outlined),
                const SizedBox(width: 8),
                _kindChip('keluarga', 'Keluarga', Icons.family_restroom_rounded),
                const SizedBox(width: 8),
                _kindChip('tugas_luar', 'Tugas Luar', Icons.work_outline_rounded),
              ]),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: _dateField('Tanggal mulai', _start, () => _pickDate(true))),
                const SizedBox(width: 10),
                Expanded(child: _dateField('Tanggal selesai', _end, () => _pickDate(false))),
              ]),
              const SizedBox(height: 16),
              const Text('Alasan', style: T.label),
              const SizedBox(height: 6),
              TextField(
                controller: _reason,
                minLines: 4,
                maxLines: 6,
                maxLength: 300,
                textCapitalization: TextCapitalization.sentences,
                style: T.body,
                decoration: fieldDecoration(error: _reasonError),
              ),
              const SizedBox(height: 6),
              Row(children: [
                const Expanded(child: Text('Foto pendukung', style: T.label)),
                Text('Opsional', style: T.tiny.copyWith(color: AppColors.textMuted)),
              ]),
              const SizedBox(height: 6),
              _photo == null ? _photoPicker() : _photoPreview(),
              const SizedBox(height: 14),
              const InfoBanner('Keluarga dan Tugas Luar masuk kategori Izin. Pengajuan Sakit dicatat terpisah.'),
            ]),
          ),
          BottomActions(children: [
            PrimaryButton(label: 'Kirim Pengajuan', icon: Icons.send_rounded, loading: _sending, onPressed: _submit),
          ]),
        ]),
      ),
    );
  }

  Widget _kindChip(String value, String label, IconData icon) {
    final selected = _kind == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _kind = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 64,
          decoration: BoxDecoration(
            color: selected ? AppColors.primaryTint : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border, width: selected ? 1.5 : 1),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(icon, size: 20, color: selected ? AppColors.primary : AppColors.textMuted),
            const SizedBox(height: 5),
            Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: selected ? AppColors.primary : AppColors.text)),
          ]),
        ),
      ),
    );
  }

  Widget _dateField(String label, DateTime value, VoidCallback onTap) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: T.label),
        const SizedBox(height: 6),
        InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 46,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border.all(color: AppColors.border)),
            child: Row(children: [
              Expanded(child: Text(Fmt.dateShort(value), style: T.body)),
              const Icon(Icons.calendar_today_outlined, size: 16, color: AppColors.textFaint),
            ]),
          ),
        ),
      ]);

  Widget _photoPicker() => InkWell(
        onTap: _pickPhoto,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 92,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.primaryLine),
          ),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.add_a_photo_outlined, color: AppColors.primary, size: 22),
            const SizedBox(height: 6),
            Text('Ambil atau pilih foto', style: T.label.copyWith(color: AppColors.primary)),
            const SizedBox(height: 2),
            const Text('JPG / PNG · dikecilkan otomatis', style: T.tiny),
          ]),
        ),
      );

  Widget _photoPreview() => AppCard(
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(_photo!, width: 56, height: 56, fit: BoxFit.cover)),
          const SizedBox(width: 10),
          Expanded(child: Text(_photoName ?? 'Foto pendukung', style: T.label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          IconButton(
            onPressed: () => setState(() {
              _photo = null;
              _photoName = null;
            }),
            icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
          ),
        ]),
      );
}
