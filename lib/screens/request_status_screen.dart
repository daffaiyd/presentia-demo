import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'history_detail_screens.dart';

class RequestStatusScreen extends StatefulWidget {
  final LeaveRequest request;
  const RequestStatusScreen({super.key, required this.request});

  @override
  State<RequestStatusScreen> createState() => _RequestStatusScreenState();
}

class _RequestStatusScreenState extends State<RequestStatusScreen> {
  late final Stream<LeaveRequest?> _stream;
  bool _cancelling = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _stream = s.repo!.watchRequest(s.cid, widget.request.id);
  }

  Future<void> _cancel(LeaveRequest r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Batalkan pengajuan?'),
        content: Text('${r.title} ini tidak akan ditinjau lagi.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Tidak')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Batalkan', style: TextStyle(color: AppColors.red))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _cancelling = true);
    try {
      await context.read<Session>().cancelRequest(r);
    } catch (_) {
      if (mounted) showSnack(context, 'Gagal membatalkan. Periksa koneksi lalu coba lagi.');
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<LeaveRequest?>(
      stream: _stream,
      initialData: widget.request,
      builder: (context, snap) => _content(context, snap.data ?? widget.request),
    );
  }

  Widget _content(BuildContext context, LeaveRequest r) {
    final darurat = r.type == RequestType.darurat;
    void home() => Navigator.of(context).popUntil((x) => x.isFirst);

    final (IconData icon, String title, String subtitle) = switch (r.status) {
      RequestStatus.menunggu => darurat
          ? (Icons.schedule_rounded, 'Menunggu persetujuan', '${r.reviewerLabel} akan meninjau lokasi dan alasan Anda')
          : (Icons.description_outlined, 'Pengajuan terkirim', '${r.title} Anda akan ditinjau ${r.reviewerLabel}.'),
      RequestStatus.disetujui => (
          Icons.task_alt_rounded,
          'Pengajuan disetujui',
          darurat ? '${r.attendanceKind?.label ?? 'Kehadiran'} Anda sudah dicatat.' : '${r.title} Anda telah disetujui.'
        ),
      RequestStatus.ditolak => (Icons.highlight_off_rounded, 'Pengajuan ditolak', 'Hubungi ${r.reviewerLabel} untuk informasi lebih lanjut.'),
      RequestStatus.dibatalkan => (Icons.block_rounded, 'Pengajuan dibatalkan', 'Pengajuan ini tidak berlaku.'),
    };
    final negative = r.status == RequestStatus.ditolak || r.status == RequestStatus.dibatalkan;

    final String note;
    if (r.status == RequestStatus.menunggu) {
      note = darurat ? 'Kehadiran belum tercatat. Pantau keputusan di Riwayat > Absen Darurat.' : 'Pantau keputusan pengajuan di Riwayat.';
    } else {
      final who = r.reviewedByName ?? r.reviewerLabel;
      note = '${r.status == RequestStatus.dibatalkan ? 'Dibatalkan' : 'Diputuskan'} oleh $who${r.reviewedAt != null ? ' pada ${Fmt.dateShort(r.reviewedAt!)}, ${Fmt.timeWib(r.reviewedAt!)}' : ''}.';
    }

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Status pengajuan', onLeading: home),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 16), children: [
              Center(
                child: Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(color: negative ? AppColors.redSoft : AppColors.primarySoft, shape: BoxShape.circle),
                  child: Center(
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)),
                      child: Icon(icon, color: negative ? AppColors.red : AppColors.primary, size: 26),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Center(child: Text(title, style: T.h2, textAlign: TextAlign.center)),
              const SizedBox(height: 6),
              Center(child: Text(subtitle, style: T.bodyMuted, textAlign: TextAlign.center)),
              const SizedBox(height: 18),
              AppCard(
                child: Column(children: [
                  Row(children: [Expanded(child: Text(r.title, style: T.title)), Pill.status(r.status.label)]),
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: AppColors.divider),
                  const SizedBox(height: 6),
                  KV('Karyawan', r.employeeName),
                  ...switch (r.type) {
                    RequestType.darurat => [
                        KV('Jenis presensi', r.attendanceKind?.label ?? 'Absen Masuk'),
                        KV('Waktu', '${Fmt.dateShort(r.eventTime ?? r.createdAt)}, ${Fmt.timeWib(r.eventTime ?? r.createdAt)}'),
                        KV('Lokasi kerja', r.projectName.isEmpty ? '-' : r.projectName),
                        KV('Jarak', r.distance == null ? '-' : '${Fmt.meters(r.distance!)} · Di luar radius'),
                      ],
                    RequestType.lembur => [
                        KV('Tanggal', r.date == null ? '-' : Fmt.date(Fmt.parseDateKey(r.date!))),
                        KV('Durasi lembur', Fmt.duration(r.overtimeMinutes)),
                        KV('Absen pulang', r.checkoutTime == null ? '-' : Fmt.timeWib(r.checkoutTime!)),
                      ],
                    _ => [
                        KV(r.type == RequestType.sakit ? 'Tanggal sakit' : 'Tanggal izin', requestRange(r)),
                        KV('Durasi', '${r.days} hari'),
                        KV('Diajukan', Fmt.date(r.createdAt)),
                      ],
                  },
                  const SizedBox(height: 8),
                  const Divider(height: 1, color: AppColors.divider),
                  const SizedBox(height: 10),
                  Row(children: [
                    const Icon(Icons.person_outline_rounded, size: 16, color: AppColors.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Ditinjau oleh ${r.approverName == null ? 'admin perusahaan' : '${r.approverName} · Atasan'}', style: T.small.copyWith(color: AppColors.text))),
                  ]),
                ]),
              ),
              if (r.reviewNote != null && r.reviewNote!.isNotEmpty) ...[
                const SizedBox(height: 12),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Catatan peninjau', style: T.label),
                    const SizedBox(height: 6),
                    Text(r.reviewNote!, style: T.body),
                  ]),
                ),
              ],
              const SizedBox(height: 12),
              InfoBanner(
                note,
                icon: r.status == RequestStatus.menunggu && darurat ? Icons.warning_amber_rounded : Icons.info_outline_rounded,
                tone: r.status == RequestStatus.menunggu && darurat ? Tone.warning : (negative ? Tone.danger : Tone.info),
              ),
              if (r.status == RequestStatus.menunggu) ...[
                const SizedBox(height: 6),
                Center(
                  child: TextButton(
                    onPressed: _cancelling ? null : () => _cancel(r),
                    child: Text(_cancelling ? 'Membatalkan…' : 'Batalkan pengajuan', style: const TextStyle(color: AppColors.red, fontWeight: FontWeight.w600)),
                  ),
                ),
              ],
            ]),
          ),
          BottomActions(children: [
            PrimaryButton(label: 'Kembali ke Beranda', onPressed: home),
            SecondaryButton(
              label: 'Lihat Pengajuan',
              onPressed: () {
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => RequestListScreen(type: r.type, month: DateTime(r.refDate.year, r.refDate.month))),
                  (x) => x.isFirst,
                );
              },
            ),
          ]),
        ]),
      ),
    );
  }
}

String requestRange(LeaveRequest r) {
  if (r.startDate == null) return '-';
  if (r.endDate == null || Fmt.sameDay(r.startDate!, r.endDate!)) return Fmt.date(r.startDate!);
  return '${Fmt.dayMonthShort(r.startDate!)} – ${Fmt.dateShort(r.endDate!)}';
}
