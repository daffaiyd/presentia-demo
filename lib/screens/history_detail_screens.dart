import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/attendance.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'history_screen.dart';
import 'request_status_screen.dart';

/// Menampilkan foto lampiran pengajuan (dimuat dari server bila perlu).
Future<void> showRequestPhoto(BuildContext context, LeaveRequest r) async {
  final s = context.read<Session>();
  Uint8List? bytes;
  var started = false;
  showDialog(
    context: context,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: StatefulBuilder(builder: (c, setD) {
        if (!started) {
          started = true;
          s.repo!.loadPhoto(s.cid, r.id).then((b) {
            if (c.mounted) setD(() => bytes = b ?? Uint8List(0));
          }).catchError((_) {
            if (c.mounted) setD(() => bytes = Uint8List(0));
          });
        }
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Flexible(
            child: bytes == null
                ? const Padding(padding: EdgeInsets.all(40), child: CircularProgressIndicator())
                : bytes!.isEmpty
                    ? const Padding(padding: EdgeInsets.all(28), child: Text('Foto tidak bisa dimuat.', style: T.bodyMuted))
                    : InteractiveViewer(child: Image.memory(bytes!, fit: BoxFit.contain)),
          ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup')),
        ]);
      }),
    ),
  );
}

Map<String, List<E>> groupByDate<E>(List<E> items, DateTime Function(E) dateOf) {
  final map = <String, List<E>>{};
  for (final i in items) {
    map.putIfAbsent(Fmt.dateKey(dateOf(i)), () => []).add(i);
  }
  final keys = map.keys.toList()..sort((a, b) => b.compareTo(a));
  return {for (final k in keys) k: map[k]!};
}

class _SummaryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const _SummaryCard({required this.icon, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) => AppCard(
        color: AppColors.primaryTint,
        borderColor: AppColors.primaryLine,
        child: Row(children: [
          IconBox(icon, size: 38, bg: Colors.white),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.h3),
              const SizedBox(height: 2),
              Text(subtitle, style: T.small),
            ]),
          ),
        ]),
      );
}

class RequestListScreen extends StatefulWidget {
  final RequestType type;
  final DateTime month;
  const RequestListScreen({super.key, required this.type, required this.month});

  @override
  State<RequestListScreen> createState() => _RequestListScreenState();
}

class _RequestListScreenState extends State<RequestListScreen> {
  late DateTime _month = widget.month;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final list = s.myRequests.where((r) => r.type == widget.type && inMonth(r.refDate, _month)).toList()
      ..sort((a, b) => b.refDate.compareTo(a.refDate));
    final waiting = list.where((r) => r.status == RequestStatus.menunggu).length;
    final approved = list.where((r) => r.status == RequestStatus.disetujui).length;
    final rejected = list.where((r) => r.status == RequestStatus.ditolak).length;
    final title = widget.type.label;

    final String sub = switch (widget.type) {
      RequestType.izin => 'Keluarga & Tugas Luar · Tidak termasuk Sakit',
      RequestType.sakit => 'Pengajuan khusus alasan kesehatan',
      RequestType.lembur => '${Fmt.duration(list.where((r) => r.status == RequestStatus.disetujui).fold<int>(0, (a, r) => a + r.overtimeMinutes))} disetujui',
      RequestType.darurat => ['$waiting menunggu', '$approved disetujui', if (rejected > 0) '$rejected ditolak'].join(' · '),
    };
    final groups = groupByDate(list, (r) => r.refDate);

    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: title,
            subtitle: '${Fmt.monthYear(_month)} · ${s.company?.name ?? ''}',
            back: true,
            trailing: MonthButton(month: _month, onChanged: (m) => setState(() => _month = m)),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              _SummaryCard(
                icon: switch (widget.type) {
                  RequestType.izin => Icons.event_note_outlined,
                  RequestType.sakit => Icons.medical_services_outlined,
                  RequestType.darurat => Icons.error_outline_rounded,
                  RequestType.lembur => Icons.more_time_rounded,
                },
                title: '${list.length} pengajuan',
                subtitle: sub,
              ),
              if (list.isEmpty)
                EmptyState(icon: Icons.inbox_outlined, text: 'Belum ada pengajuan ${title.toLowerCase()} pada ${Fmt.monthYear(_month)}.')
              else
                for (final e in groups.entries) ...[
                  DateHeading(Fmt.date(Fmt.parseDateKey(e.key))),
                  for (final r in e.value) ...[RequestCard(r), const SizedBox(height: 8)],
                ],
              if (widget.type == RequestType.sakit) ...[
                const SizedBox(height: 8),
                const InfoBanner('Pengajuan Keluarga dan Tugas Luar tercatat di kategori Izin.'),
              ],
              if (list.isNotEmpty) const FooterNote('Semua catatan pengajuan bulan ini telah ditampilkan.'),
            ]),
          ),
        ]),
      ),
    );
  }
}

class RequestCard extends StatelessWidget {
  final LeaveRequest r;
  final VoidCallback? onTap;
  final bool showName;
  const RequestCard(this.r, {super.key, this.onTap, this.showName = false});

  @override
  Widget build(BuildContext context) {
    final String head = switch (r.type) {
      RequestType.darurat => '${r.attendanceKind?.label ?? 'Absen Masuk'} · ${Fmt.time(r.eventTime ?? r.createdAt)}',
      RequestType.sakit => 'Sakit · ${r.days} hari',
      RequestType.izin => '${r.categoryLabel.isEmpty ? 'Izin' : r.categoryLabel} · ${r.days} hari',
      RequestType.lembur => 'Lembur · ${Fmt.duration(r.overtimeMinutes)}',
    };
    final String foot;
    if (r.type == RequestType.darurat) {
      foot = '${r.distance == null ? '' : '${Fmt.meters(r.distance!)} dari titik · '}${r.status == RequestStatus.menunggu ? 'Ditinjau ${r.reviewerLabel}' : (r.reviewedByName ?? r.reviewerLabel)}';
    } else if (r.status == RequestStatus.menunggu) {
      foot = 'Diajukan ${Fmt.dayMonthShort(r.createdAt)} · ${Fmt.timeWib(r.createdAt)} · ke ${r.reviewerLabel}';
    } else {
      final at = r.reviewedAt ?? r.createdAt;
      foot = '${r.reviewedByName ?? r.reviewerLabel} · ${Fmt.dayMonthShort(at)}, ${Fmt.timeWib(at)}';
    }

    return AppCard(
      onTap: onTap ?? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RequestStatusScreen(request: r))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (showName) ...[
          Row(children: [
            AvatarInitials(r.employeeName, size: 30),
            const SizedBox(width: 8),
            Expanded(child: Text('${r.employeeName} · ${r.position}', style: T.label)),
          ]),
          const SizedBox(height: 8),
        ],
        Row(children: [
          Expanded(child: Text(head, style: T.title)),
          const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textFaint),
        ]),
        const SizedBox(height: 6),
        Pill.status(r.status.label),
        const SizedBox(height: 8),
        Text(r.reason, style: T.body.copyWith(fontSize: 13), maxLines: 3, overflow: TextOverflow.ellipsis),
        if (r.hasPhoto) ...[
          const SizedBox(height: 8),
          GestureDetector(
            onTap: () => showRequestPhoto(context, r),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.attach_file_rounded, size: 14, color: AppColors.primary),
              const SizedBox(width: 4),
              Text(r.photoName ?? 'Foto pendukung', style: T.small.copyWith(color: AppColors.primary, fontWeight: FontWeight.w600)),
            ]),
          ),
        ],
        const SizedBox(height: 8),
        const Divider(height: 1, color: AppColors.divider),
        const SizedBox(height: 8),
        Text(foot, style: T.tiny),
      ]),
    );
  }
}

class LateListScreen extends StatefulWidget {
  final DateTime month;
  const LateListScreen({super.key, required this.month});

  @override
  State<LateListScreen> createState() => _LateListScreenState();
}

class _LateListScreenState extends State<LateListScreen> {
  late DateTime _month = widget.month;
  Stream<List<AttendanceEvent>>? _stream;
  String? _key;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    if (s.employee == null || s.repo == null || s.person == null) return const Scaffold();
    final e = s.employee!;
    final key = Fmt.monthKey(_month);
    if (_key != key) {
      _key = key;
      _stream = s.repo!.watchMyMonth(s.cid, s.person!.uid, key);
    }
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: 'Telat',
            subtitle: '${Fmt.monthYear(_month)} · ${s.company?.name ?? ''}',
            back: true,
            trailing: MonthButton(month: _month, onChanged: (m) => setState(() => _month = m)),
          ),
          Expanded(
            child: StreamBuilder<List<AttendanceEvent>>(
              stream: _stream,
              builder: (context, snap) {
                final late = monthShifts(s, snap.data ?? const [], _month).where((d) => d.lateMinutes > 0).toList();
                final total = late.fold<int>(0, (a, d) => a + d.lateMinutes);
                final groups = groupByDate(late, (d) => Fmt.parseDateKey(d.date));
                return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
                  _SummaryCard(
                    icon: Icons.timer_outlined,
                    title: '$total menit terlambat',
                    subtitle: '${late.length} hari · Jadwal masuk ${Fmt.hhmm(e.scheduleStart)} WIB',
                  ),
                  if (snap.connectionState == ConnectionState.waiting && snap.data == null)
                    const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
                  else if (late.isEmpty)
                    EmptyState(icon: Icons.verified_outlined, text: 'Tidak ada keterlambatan pada ${Fmt.monthYear(_month)}.')
                  else
                    for (final g in groups.entries) ...[
                      DateHeading(Fmt.date(Fmt.parseDateKey(g.key))),
                      for (final d in g.value) ...[_lateCard(d, e.scheduleStart), const SizedBox(height: 8)],
                    ],
                  if (late.isNotEmpty) const FooterNote('Semua catatan keterlambatan bulan ini telah ditampilkan.'),
                ]);
              },
            ),
          ),
        ]),
      ),
    );
  }

  Widget _lateCard(Shift d, String start) {
    final m = d.masuk!;
    final how = switch (m.source) {
      'darurat' => 'Disetujui melalui Absen Darurat',
      'offline' => 'Tersimpan offline · ${m.projectName.isEmpty ? 'lokasi bebas' : m.projectName}',
      _ => 'Masuk tercatat · ${m.projectName.isEmpty ? 'lokasi bebas' : m.projectName}${m.distance == null ? '' : ', ${Fmt.meters(m.distance!)}'}',
    };
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Masuk ${Fmt.timeWib(m.time)}', style: T.title),
        const SizedBox(height: 6),
        Pill('Telat ${m.lateMinutes} menit', tone: Tone.warning),
        const SizedBox(height: 8),
        Text('Jadwal masuk ${Fmt.hhmm(start)} WIB', style: T.small),
        const SizedBox(height: 8),
        const Divider(height: 1, color: AppColors.divider),
        const SizedBox(height: 8),
        Text(how, style: T.tiny),
      ]),
    );
  }
}

class OfflineListScreen extends StatefulWidget {
  const OfflineListScreen({super.key});

  @override
  State<OfflineListScreen> createState() => _OfflineListScreenState();
}

class _OfflineListScreenState extends State<OfflineListScreen> {
  Future<void> _sync() async {
    final s = context.read<Session>();
    final total = s.pending.length;
    final n = await s.syncOffline();
    if (!mounted) return;
    if (n == total) {
      showSnack(context, '$n catatan berhasil disinkronkan.');
    } else {
      showSnack(context, '$n dari $total catatan tersinkron. Coba lagi saat koneksi stabil.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final list = [...s.pending]..sort((a, b) => b.time.compareTo(a.time));
    final groups = groupByDate(list, (r) => r.time);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Presensi Offline', subtitle: '${Fmt.monthYear(DateTime.now())} · ${s.company?.name ?? ''}', back: true),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
              _SummaryCard(
                icon: Icons.cloud_off_rounded,
                title: list.isEmpty ? 'Semua tersinkron' : '${list.length} catatan',
                subtitle: list.isEmpty
                    ? 'Tidak ada catatan presensi yang tertunda di perangkat.'
                    : '${list.length} catatan tersimpan di perangkat. Sinkronkan saat koneksi tersedia.',
              ),
              if (list.isEmpty)
                const EmptyState(icon: Icons.cloud_done_outlined, text: 'Presensi offline akan muncul di sini bila koneksi terputus saat absen.')
              else
                for (final e in groups.entries) ...[
                  DateHeading(Fmt.date(Fmt.parseDateKey(e.key))),
                  for (final r in e.value) ...[
                    AppCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${r.kind.label} · ${Fmt.time(r.time)}', style: T.title),
                        const SizedBox(height: 6),
                        const Pill('Belum terkirim', tone: Tone.info),
                        const SizedBox(height: 8),
                        const Text('Tersimpan di perangkat saat koneksi terputus.', style: T.small),
                        const SizedBox(height: 8),
                        const Divider(height: 1, color: AppColors.divider),
                        const SizedBox(height: 8),
                        Text(
                          '${r.projectName.isEmpty ? 'Lokasi bebas' : r.projectName}${r.distance == null ? '' : ' · ${r.inRadius ? 'Dalam radius' : 'Di luar radius'}, ${Fmt.meters(r.distance!)}'}',
                          style: T.tiny,
                        ),
                      ]),
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
            ]),
          ),
          BottomActions(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(s.online ? Icons.wifi_rounded : Icons.wifi_off_rounded, size: 14, color: s.online ? AppColors.primary : AppColors.textMuted),
              const SizedBox(width: 6),
              Text(s.online ? 'Koneksi tersedia' : 'Tidak ada koneksi', style: T.small.copyWith(color: s.online ? AppColors.primary : AppColors.textMuted)),
            ]),
            PrimaryButton(
              label: list.isEmpty ? 'Tidak ada catatan' : 'Sinkronkan ${list.length} Catatan',
              icon: Icons.sync_rounded,
              loading: s.syncing,
              onPressed: list.isEmpty || !s.online ? null : _sync,
            ),
          ]),
        ]),
      ),
    );
  }
}
