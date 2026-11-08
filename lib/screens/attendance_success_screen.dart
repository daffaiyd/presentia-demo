import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/repository.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/common.dart';

class AttendanceSuccessScreen extends StatefulWidget {
  final AttendanceResult result;
  const AttendanceSuccessScreen({super.key, required this.result});

  @override
  State<AttendanceSuccessScreen> createState() => _AttendanceSuccessScreenState();
}

class _AttendanceSuccessScreenState extends State<AttendanceSuccessScreen> {
  final _reason = TextEditingController();
  bool _sending = false;
  bool _overtimeSent = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _sendOvertime() async {
    final text = _reason.text.trim();
    if (text.length < 5) {
      setState(() => _error = 'Tuliskan pekerjaan yang dikerjakan saat lembur.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await context.read<Session>().submitOvertime(widget.result.event, text);
      if (mounted) setState(() => _overtimeSent = true);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Gagal mengirim pengajuan lembur. Coba lagi dari Riwayat.');
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.read<Session>();
    if (s.employee == null) return const Scaffold(); // sesi dikosongkan; layar sedang ditutup
    final e = s.employee!;
    final ev = widget.result.event;
    final kind = ev.kind;
    void home() => Navigator.of(context).popUntil((r) => r.isFirst);

    final Pill badge = switch (kind) {
      AttendanceKind.masuk => ev.lateMinutes > 0 ? Pill('Telat ${ev.lateMinutes} menit', tone: Tone.warning) : const Pill('Tepat waktu', tone: Tone.success),
      AttendanceKind.pindah => const Pill('Lokasi baru', tone: Tone.info),
      AttendanceKind.pulang => ev.earlyMinutes > 0
          ? Pill('Lebih awal ${ev.earlyMinutes} menit', tone: Tone.warning)
          : (ev.overtimeMinutes > 0 ? Pill('Lebih ${Fmt.duration(ev.overtimeMinutes)}', tone: Tone.info) : const Pill('Sesuai jadwal', tone: Tone.success)),
    };
    final heading = switch (kind) {
      AttendanceKind.masuk => 'Selamat bekerja, ${Fmt.firstName(e.name)}!',
      AttendanceKind.pindah => 'Lokasi diperbarui',
      AttendanceKind.pulang => 'Terima kasih, ${Fmt.firstName(e.name)}!',
    };
    final where = ev.projectName.isEmpty ? 'Lokasi bebas (fleksibel)' : ev.projectName;
    final distance = ev.distance == null ? '—' : '${Fmt.meters(ev.distance!)} · ${ev.inRadius ? 'Dalam radius' : 'Di luar radius'}';

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Kehadiran', onLeading: home),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: const BoxDecoration(color: AppColors.primarySoft, shape: BoxShape.circle),
                  child: Center(
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                      child: Icon(kind == AttendanceKind.pindah ? Icons.swap_horiz_rounded : Icons.done_all_rounded, color: AppColors.primary, size: 26),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(child: Text(heading, style: T.h2, textAlign: TextAlign.center)),
              const SizedBox(height: 6),
              Center(child: Text('${kind.label} Anda sudah tercatat.', style: T.bodyMuted)),
              const SizedBox(height: 18),
              AppCard(
                child: Column(children: [
                  Row(children: [Expanded(child: Text(kind.label, style: T.title)), badge]),
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: AppColors.divider),
                  const SizedBox(height: 6),
                  KV('Karyawan', e.name),
                  KV('Tanggal', Fmt.date(ev.time)),
                  KV('Waktu', Fmt.timeWib(ev.time)),
                  KV('Lokasi', where),
                  KV('Jarak dari titik', distance),
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: AppColors.divider),
                  const SizedBox(height: 10),
                  Row(children: const [
                    Icon(Icons.verified_user_outlined, size: 16, color: AppColors.primary),
                    SizedBox(width: 8),
                    Text('Wajah dan lokasi terverifikasi', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.primary)),
                  ]),
                ]),
              ),
              const SizedBox(height: 12),
              if (widget.result.offline) ...[
                const InfoBanner(
                  'Koneksi terputus. Catatan disimpan di perangkat dan dikirim otomatis saat koneksi tersedia. Pantau di Riwayat > Presensi Offline.',
                  icon: Icons.cloud_off_rounded,
                  tone: Tone.warning,
                ),
                const SizedBox(height: 10),
              ],
              if (widget.result.overtimeToOffer > 0) ...[
                AppCard(
                  color: AppColors.primaryTint,
                  borderColor: AppColors.primaryLine,
                  child: _overtimeSent
                      ? Row(children: [
                          const Icon(Icons.task_alt_rounded, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Expanded(child: Text('Pengajuan lembur ${Fmt.duration(widget.result.overtimeToOffer)} dikirim ke ${e.supervisorName ?? 'admin perusahaan'}.', style: T.small.copyWith(color: AppColors.text))),
                        ])
                      : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Ajukan lembur ${Fmt.duration(widget.result.overtimeToOffer)}?', style: T.title),
                          const SizedBox(height: 4),
                          Text('Anda pulang ${Fmt.duration(widget.result.overtimeToOffer)} setelah jadwal (${Fmt.hhmm(e.scheduleEnd)}). Lembur dihitung bila disetujui ${e.supervisorName ?? 'admin perusahaan'}.', style: T.small),
                          const SizedBox(height: 12),
                          const Text('Pekerjaan yang dikerjakan', style: T.label),
                          const SizedBox(height: 6),
                          TextField(
                            controller: _reason,
                            minLines: 2,
                            maxLines: 4,
                            maxLength: 300,
                            textCapitalization: TextCapitalization.sentences,
                            style: T.body,
                            decoration: fieldDecoration(error: _error),
                          ),
                          const SizedBox(height: 4),
                          PrimaryButton(label: 'Kirim pengajuan lembur', icon: Icons.send_rounded, loading: _sending, onPressed: _sendOvertime),
                        ]),
                ),
                const SizedBox(height: 10),
              ],
              InfoBanner(
                switch (kind) {
                  AttendanceKind.masuk => 'Jadwal pulang ${Fmt.hhmm(e.scheduleEnd)} WIB. Bila pindah ke lokasi kerja lain, buka Beranda saat tiba di sana.',
                  AttendanceKind.pindah => 'Jam kerja tetap dihitung sejak absen masuk. Gunakan Absen Pulang saat pekerjaan selesai.',
                  AttendanceKind.pulang => 'Presensi hari ini lengkap. Hati-hati di jalan.',
                },
                icon: Icons.schedule_rounded,
              ),
            ]),
          ),
          BottomActions(children: [PrimaryButton(label: 'Kembali ke Beranda', onPressed: home)]),
        ]),
      ),
    );
  }
}
