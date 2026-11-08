import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/attendance.dart';
import '../models/models.dart';
import '../widgets/common.dart';

/// Tim saya: bawahan langsung dan kehadiran mereka hari ini.
class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          ScreenHeader(title: 'Tim saya', subtitle: Fmt.dateLong(DateTime.now()), back: true),
          Expanded(
            child: s.team.isEmpty
                ? const EmptyState(icon: Icons.groups_2_outlined, text: 'Belum ada karyawan yang atasannya Anda.')
                : ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), children: [
                    for (final e in s.team) ...[_MemberCard(member: e), const SizedBox(height: 8)],
                    const FooterNote('Atasan diatur oleh admin perusahaan di panel admin.'),
                  ]),
          ),
        ]),
      ),
    );
  }
}

class _MemberCard extends StatefulWidget {
  final Employee member;
  const _MemberCard({required this.member});

  @override
  State<_MemberCard> createState() => _MemberCardState();
}

class _MemberCardState extends State<_MemberCard> {
  late final Stream<List<AttendanceEvent>> _events;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _events = s.repo!.watchEmployeeDates(s.cid, widget.member.id, s.recentDates);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final e = widget.member;
    final now = DateTime.now();
    final onLeave = s.approvals.any((r) =>
        r.employeeId == e.id && r.status == RequestStatus.disetujui && (r.type == RequestType.izin || r.type == RequestType.sakit) && r.coversDay(now));
    return StreamBuilder<List<AttendanceEvent>>(
      stream: _events,
      builder: (context, snap) {
        final events = snap.data ?? const <AttendanceEvent>[];
        final open = openShift(events, now);
        final today = open ?? shiftOn(events, s.todayKey);
        final Pill status;
        final String detail;
        if (e.policy == AttendancePolicy.none) {
          status = const Pill('Tidak wajib', tone: Tone.neutral);
          detail = 'Presensi tidak diwajibkan';
        } else if (onLeave) {
          status = const Pill('Izin / sakit', tone: Tone.neutral);
          detail = 'Pengajuan disetujui untuk hari ini';
        } else if (open != null) {
          final v = open.currentVisit;
          status = Pill(open.lateMinutes > 0 ? 'Telat ${open.lateMinutes} mnt' : 'Hadir', tone: open.lateMinutes > 0 ? Tone.warning : Tone.success);
          detail = '${v == null || v.projectName.isEmpty ? 'Lokasi bebas' : v.projectName} sejak ${Fmt.time(v?.start ?? open.start)}';
        } else if (today != null) {
          status = const Pill('Sudah pulang', tone: Tone.neutral);
          detail = 'Masuk ${today.masuk == null ? '-' : Fmt.time(today.masuk!.time)} · pulang ${today.pulang == null ? '-' : Fmt.time(today.pulang!.time)}';
        } else if (!e.worksOn(now)) {
          status = const Pill('Libur', tone: Tone.neutral);
          detail = 'Bukan hari kerja';
        } else {
          status = const Pill('Belum hadir', tone: Tone.danger);
          detail = 'Jadwal masuk ${Fmt.hhmm(e.scheduleStart)} WIB';
        }
        return AppCard(
          child: Row(children: [
            AvatarInitials(e.name, size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.name, style: T.title),
                const SizedBox(height: 2),
                Text(e.position, style: T.small),
                const SizedBox(height: 4),
                Text(detail, style: T.tiny.copyWith(color: AppColors.textMuted)),
              ]),
            ),
            status,
          ]),
        );
      },
    );
  }
}
