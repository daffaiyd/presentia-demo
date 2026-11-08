import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/attendance.dart';
import '../models/models.dart';
import '../widgets/common.dart';
import 'history_screen.dart';

/// Riwayat pekerjaan seseorang: semua perusahaan yang pernah menautkan akunnya.
class EmploymentHistoryScreen extends StatefulWidget {
  const EmploymentHistoryScreen({super.key});

  @override
  State<EmploymentHistoryScreen> createState() => _EmploymentHistoryScreenState();
}

class _EmploymentHistoryScreenState extends State<EmploymentHistoryScreen> {
  late final Stream<List<EmploymentHistory>> _stream;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _stream = s.repo!.watchEmploymentHistory(s.person!.uid);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final active = s.person?.employment;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          const ScreenHeader(title: 'Riwayat pekerjaan', back: true),
          Expanded(
            child: StreamBuilder<List<EmploymentHistory>>(
              stream: _stream,
              builder: (context, snap) {
                final list = snap.data ?? const <EmploymentHistory>[];
                if (snap.connectionState == ConnectionState.waiting && list.isEmpty) {
                  return const Center(child: CircularProgressIndicator(strokeWidth: 2));
                }
                if (list.isEmpty) return const EmptyState(icon: Icons.work_history_outlined, text: 'Belum ada riwayat pekerjaan.');
                return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                  for (final h in list) ...[
                    AppCard(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => PastAttendanceScreen(history: h))),
                      child: Row(children: [
                        const IconBox(Icons.apartment_rounded, size: 40),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(h.companyName, style: T.title),
                            const SizedBox(height: 2),
                            if (h.position.isNotEmpty) Text(h.position, style: T.small),
                            const SizedBox(height: 2),
                            Text(
                              '${h.linkedAt == null ? '' : 'Sejak ${Fmt.dateShort(h.linkedAt!)}'}${h.endedAt == null ? '' : ' · berakhir ${Fmt.dateShort(h.endedAt!)}'}',
                              style: T.tiny,
                            ),
                          ]),
                        ),
                        if (active?.companyId == h.companyId && active?.employeeId == h.employeeId)
                          const Pill('Aktif', tone: Tone.success)
                        else
                          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                      ]),
                    ),
                    const SizedBox(height: 8),
                  ],
                  const FooterNote('Riwayat presensi tetap bisa Anda lihat walau sudah tidak bekerja di perusahaan tersebut.'),
                ]);
              },
            ),
          ),
        ]),
      ),
    );
  }
}

/// Riwayat presensi bulanan di perusahaan tertentu (hanya baca).
class PastAttendanceScreen extends StatefulWidget {
  final EmploymentHistory history;
  const PastAttendanceScreen({super.key, required this.history});

  @override
  State<PastAttendanceScreen> createState() => _PastAttendanceScreenState();
}

class _PastAttendanceScreenState extends State<PastAttendanceScreen> {
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  Stream<List<AttendanceEvent>>? _stream;
  String? _key;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final key = Fmt.monthKey(_month);
    if (_key != key) {
      _key = key;
      _stream = s.repo!.watchMyMonth(widget.history.companyId, s.person!.uid, key);
    }
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(
            title: widget.history.companyName,
            subtitle: 'Riwayat presensi',
            back: true,
            trailing: MonthButton(month: _month, onChanged: (m) => setState(() => _month = m)),
          ),
          Expanded(
            child: StreamBuilder<List<AttendanceEvent>>(
              stream: _stream,
              builder: (context, snap) {
                if (snap.hasError) {
                  return const EmptyState(icon: Icons.cloud_off_rounded, text: 'Riwayat tidak bisa dimuat. Periksa koneksi internet.');
                }
                final shifts = buildShifts(snap.data ?? const []);
                if (snap.connectionState == ConnectionState.waiting && snap.data == null) {
                  return const Center(child: CircularProgressIndicator(strokeWidth: 2));
                }
                if (shifts.isEmpty) return EmptyState(icon: Icons.event_busy_outlined, text: 'Tidak ada presensi pada ${Fmt.monthYear(_month)}.');
                final late = shifts.where((x) => x.lateMinutes > 0).length;
                return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                  AppCard(
                    color: AppColors.primaryTint,
                    borderColor: AppColors.primaryLine,
                    child: Row(children: [
                      const IconBox(Icons.event_available_outlined, size: 38, bg: Colors.white),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${shifts.length} hari hadir', style: T.h3),
                          const SizedBox(height: 2),
                          Text('$late hari terlambat · ${Fmt.monthYear(_month)}', style: T.small),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  for (final d in shifts) ...[
                    AppCard(
                      child: Row(children: [
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(Fmt.dateLong(Fmt.parseDateKey(d.date)), style: T.title),
                            const SizedBox(height: 4),
                            Text(
                              'Masuk ${d.masuk == null ? '-' : Fmt.time(d.masuk!.time)} · Pulang ${d.pulang == null ? '-' : Fmt.time(d.pulang!.time)}',
                              style: T.small,
                            ),
                            if (d.visits.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(d.visits.map((v) => v.projectName.isEmpty ? 'Lokasi bebas' : v.projectName).toSet().join(' → '), style: T.tiny),
                            ],
                          ]),
                        ),
                        if (d.lateMinutes > 0) Pill('Telat ${d.lateMinutes} mnt', tone: Tone.warning),
                      ]),
                    ),
                    const SizedBox(height: 8),
                  ],
                ]);
              },
            ),
          ),
        ]),
      ),
    );
  }
}
