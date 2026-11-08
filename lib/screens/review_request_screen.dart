import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import '../widgets/project_map.dart';
import 'history_detail_screens.dart';
import 'request_status_screen.dart';

/// Atasan meninjau pengajuan bawahan: setujui atau tolak, dengan catatan opsional.
class ReviewRequestScreen extends StatefulWidget {
  final LeaveRequest request;
  const ReviewRequestScreen({super.key, required this.request});

  @override
  State<ReviewRequestScreen> createState() => _ReviewRequestScreenState();
}

class _ReviewRequestScreenState extends State<ReviewRequestScreen> {
  late final Stream<LeaveRequest?> _stream;
  final _note = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _stream = s.repo!.watchRequest(s.cid, widget.request.id);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _decide(LeaveRequest r, bool approve) async {
    if (!approve) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Tolak pengajuan?'),
          content: Text('Pengajuan ${r.employeeName} akan ditolak${r.type == RequestType.darurat ? ' dan kehadiran tidak dicatat' : ''}.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Tolak', style: TextStyle(color: AppColors.red))),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<Session>().reviewRequest(r, approve, note: _note.text.trim());
    } catch (_) {
      if (mounted) showSnack(context, 'Gagal menyimpan keputusan. Periksa koneksi lalu coba lagi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<LeaveRequest?>(
      stream: _stream,
      initialData: widget.request,
      builder: (context, snap) {
        final r = snap.data ?? widget.request;
        final darurat = r.type == RequestType.darurat;
        final decided = r.status != RequestStatus.menunggu;
        final kindLabel = r.attendanceKind?.label ?? 'Absen Masuk';
        final when = r.eventTime ?? r.createdAt;

        return Scaffold(
          body: SafeArea(
            child: Column(children: [
              ScreenHeader(title: 'Tinjau ${r.type.label}', subtitle: r.projectName.isEmpty ? (context.read<Session>().company?.name ?? '') : r.projectName),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                  AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      AvatarInitials(r.employeeName, size: 40),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(r.employeeName, style: T.title),
                          const SizedBox(height: 2),
                          Text([r.employeeNo, r.position].where((x) => x.isNotEmpty).join(' · '), style: T.small),
                        ]),
                      ),
                      Pill.status(r.status.label),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (darurat && r.lat != null && r.lng != null) ...[
                    AppCard(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        ProjectMap(
                          center: LatLng(r.projectLat ?? r.lat!, r.projectLng ?? r.lng!),
                          radius: r.radius ?? 100,
                          user: LatLng(r.lat!, r.lng!),
                          userAccuracy: r.accuracy,
                          height: 170,
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: Text('${Fmt.coord(r.lat!)}, ${Fmt.coord(r.lng!)} · GPS ±${(r.accuracy ?? 0).round()} m', style: T.tiny)),
                          Text('${Fmt.meters(r.distance ?? 0)} / ${r.radius ?? 100} m', style: T.label.copyWith(color: AppColors.amber)),
                        ]),
                      ]),
                    ),
                    const SizedBox(height: 12),
                  ],
                  AppCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ...switch (r.type) {
                        RequestType.darurat => [
                            KV('Jenis presensi', kindLabel),
                            KV('Waktu', '${Fmt.date(when)}, ${Fmt.timeWib(when)}'),
                            if (r.lateMinutes > 0) KV('Terlambat', '${r.lateMinutes} menit'),
                          ],
                        RequestType.lembur => [
                            KV('Tanggal', r.date == null ? '-' : Fmt.date(Fmt.parseDateKey(r.date!))),
                            KV('Jadwal pulang', r.scheduleEnd == null ? '-' : '${Fmt.hhmm(r.scheduleEnd!)} WIB'),
                            KV('Absen pulang', r.checkoutTime == null ? '-' : Fmt.timeWib(r.checkoutTime!)),
                            KV('Durasi lembur', Fmt.duration(r.overtimeMinutes)),
                          ],
                        _ => [
                            KV('Jenis', r.title),
                            KV('Tanggal', requestRange(r)),
                            KV('Durasi', '${r.days} hari'),
                          ],
                      },
                      KV('Diajukan', '${Fmt.dateShort(r.createdAt)}, ${Fmt.timeWib(r.createdAt)}'),
                      const SizedBox(height: 8),
                      const Divider(height: 1, color: AppColors.divider),
                      const SizedBox(height: 10),
                      Text(r.type == RequestType.lembur ? 'Pekerjaan saat lembur' : 'Alasan', style: T.label),
                      const SizedBox(height: 6),
                      Text(r.reason, style: T.body),
                      if (r.hasPhoto) ...[
                        const SizedBox(height: 10),
                        GestureDetector(
                          onTap: () => showRequestPhoto(context, r),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.attach_file_rounded, size: 15, color: AppColors.primary),
                            const SizedBox(width: 4),
                            Text(r.photoName ?? 'Foto pendukung', style: T.small.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
                          ]),
                        ),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (!decided) ...[
                    const Text('Catatan untuk karyawan', style: T.label),
                    const SizedBox(height: 6),
                    TextField(controller: _note, minLines: 2, maxLines: 4, maxLength: 300, textCapitalization: TextCapitalization.sentences, style: T.body, decoration: fieldDecoration()),
                    const Text('Opsional.', style: T.tiny),
                    const SizedBox(height: 10),
                    InfoBanner(switch (r.type) {
                      RequestType.darurat => 'Jika disetujui, $kindLabel dicatat sesuai waktu pengajuan: ${Fmt.timeWib(when)}.',
                      RequestType.lembur => 'Jika disetujui, lembur ${Fmt.duration(r.overtimeMinutes)} masuk ke rekap.',
                      _ => 'Jika disetujui, karyawan tercatat ${r.type == RequestType.sakit ? 'sakit' : 'izin'} selama ${r.days} hari.',
                    }),
                  ] else
                    InfoBanner(
                      '${r.status == RequestStatus.disetujui ? 'Disetujui' : (r.status == RequestStatus.dibatalkan ? 'Dibatalkan' : 'Ditolak')} '
                      '${r.reviewedByName ?? ''}${r.reviewedAt != null ? ' pada ${Fmt.timeWib(r.reviewedAt!)}' : ''}.'
                      '${r.reviewNote == null || r.reviewNote!.isEmpty ? '' : ' Catatan: ${r.reviewNote}'}',
                      icon: r.status == RequestStatus.disetujui ? Icons.task_alt_rounded : Icons.highlight_off_rounded,
                      tone: r.status == RequestStatus.disetujui ? Tone.info : Tone.danger,
                    ),
                ]),
              ),
              BottomActions(children: [
                if (!decided)
                  Row(children: [
                    Expanded(
                      child: SecondaryButton(
                        label: 'Tolak',
                        icon: Icons.close_rounded,
                        fg: AppColors.red,
                        bg: AppColors.redSoft,
                        border: AppColors.redLine,
                        onPressed: _busy ? null : () => _decide(r, false),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: PrimaryButton(label: 'Setujui', icon: Icons.check_rounded, loading: _busy, onPressed: () => _decide(r, true))),
                  ])
                else
                  SecondaryButton(label: 'Kembali', onPressed: () => Navigator.of(context).pop()),
              ]),
            ]),
          ),
        );
      },
    );
  }
}
