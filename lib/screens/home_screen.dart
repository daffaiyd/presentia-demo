import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';

import '../core/formatters.dart';
import '../core/theme.dart';
import '../data/session.dart';
import '../models/crew.dart';
import '../models/models.dart';
import '../services/navigation.dart';
import '../widgets/common.dart';
import '../widgets/project_map.dart';
import 'crew_screen.dart';
import 'leave_request_screen.dart';
import 'main_shell.dart';
import 'request_status_screen.dart';

class HomeScreen extends StatelessWidget {
  final VoidCallback onOpenProfile;
  const HomeScreen({super.key, required this.onOpenProfile});

  @override
  Widget build(BuildContext context) {
    final s = context.watch<Session>();
    final e = s.employee;
    final now = DateTime.now();
    final required = s.attendanceRequired;
    final outside = required && e?.policy == AttendancePolicy.onsite && s.position != null && s.myProjects.isNotEmpty && s.projectHere() == null;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(Fmt.dateLong(now), style: T.small),
                const SizedBox(height: 3),
                Text('${Fmt.greeting(now)}, ${Fmt.firstName(e?.name ?? s.person?.name ?? '')}.', style: T.h1),
                const SizedBox(height: 2),
                Text(s.company?.name ?? s.person?.employment?.companyName ?? '', style: T.small),
              ]),
            ),
            GestureDetector(onTap: onOpenProfile, child: AvatarInitials(e?.name ?? s.person?.name ?? '', size: 38)),
          ]),
          const SizedBox(height: 14),
          if (!s.online) ...[
            const InfoBanner('Tidak ada koneksi. Presensi tetap bisa dilakukan dan disimpan di perangkat.', icon: Icons.cloud_off_rounded, tone: Tone.warning),
            const SizedBox(height: 10),
          ],
          if (required && s.locState != LocState.ok && s.locState != LocState.checking) ...[
            InfoBanner(
              s.locState == LocState.serviceOff ? 'Layanan lokasi (GPS) mati. Aktifkan untuk melakukan presensi.' : 'Izin lokasi dibutuhkan untuk memastikan Anda berada di lokasi kerja.',
              icon: Icons.location_off_outlined,
              tone: Tone.danger,
              action: GestureDetector(
                onTap: () async {
                  if (s.locState == LocState.denied) {
                    await s.retryLocation();
                  } else {
                    await s.openLocationSettings();
                  }
                },
                child: Text(
                  s.locState == LocState.denied ? 'Izinkan lokasi' : 'Buka pengaturan',
                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: AppColors.red, decoration: TextDecoration.underline),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (required) ...[_ProjectCard(session: s), const SizedBox(height: 12)],
          _TodayCard(session: s),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: _ActionTile(
                icon: Icons.event_note_outlined,
                title: 'Ajukan Izin',
                subtitle: 'Sakit atau keperluan lain',
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LeaveRequestScreen())),
              ),
            ),
            if (e?.policy == AttendancePolicy.onsite) ...[
              const SizedBox(width: 10),
              Expanded(
                child: _ActionTile(
                  icon: Icons.error_outline_rounded,
                  title: 'Absen Darurat',
                  subtitle: 'Kendala di lapangan',
                  highlighted: outside && s.leaveToday == null && (s.currentShift != null || s.todayShift == null),
                  onTap: () => startEmergency(context),
                ),
              ),
            ],
          ]),
          if (s.isMandor) ...[const SizedBox(height: 12), const _CrewTodayCard()],
        ],
      ),
    );
  }
}

/// Ringkasan absensi kru hari ini untuk mandor; membuka Kru Saya.
class _CrewTodayCard extends StatefulWidget {
  const _CrewTodayCard();

  @override
  State<_CrewTodayCard> createState() => _CrewTodayCardState();
}

class _CrewTodayCardState extends State<_CrewTodayCard> {
  late final Stream<List<CrewWorker>> _crew;
  late final Stream<CrewDay?> _today;

  @override
  void initState() {
    super.initState();
    final s = context.read<Session>();
    _crew = s.repo!.watchCrew(s.person!.uid);
    _today = s.repo!.watchCrewDay(s.person!.uid, Fmt.dateKey(DateTime.now()));
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<CrewWorker>>(
        stream: _crew,
        builder: (context, crewSnap) => StreamBuilder<CrewDay?>(
          stream: _today,
          builder: (context, daySnap) {
            final active = (crewSnap.data ?? const <CrewWorker>[]).where((w) => w.active).toList();
            final day = daySnap.data;
            final recorded = active.where((w) => day?.entries.containsKey(w.id) == true).length;
            final present = day == null ? 0 : day.count(CrewStatus.hadir) + day.count(CrewStatus.setengah);
            final String subtitle;
            if (active.isEmpty) {
              subtitle = 'Tambahkan tukang, kenek atau laden Anda';
            } else if (recorded == 0) {
              subtitle = 'Belum dicatat · ${active.length} anggota';
            } else {
              subtitle = '$present hadir · $recorded dari ${active.length} sudah dicatat';
            }
            final done = active.isNotEmpty && recorded >= active.length;
            return AppCard(
              color: done ? Colors.white : AppColors.primaryTint,
              borderColor: done ? AppColors.border : AppColors.primaryLine,
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CrewScreen())),
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                IconBox(Icons.groups_outlined, size: 38, bg: done ? AppColors.primarySoft : Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Absensi kru hari ini', style: T.label),
                    const SizedBox(height: 2),
                    Text(subtitle, style: T.small),
                  ]),
                ),
                if (done) const Pill('Lengkap', tone: Tone.success),
                const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
              ]),
            );
          },
        ),
      );
}

/// Kartu lokasi kerja: peta, status radius, penanda bila ditugaskan di beberapa lokasi,
/// dan tombol rute Google Maps.
class _ProjectCard extends StatefulWidget {
  final Session session;
  const _ProjectCard({required this.session});

  @override
  State<_ProjectCard> createState() => _ProjectCardState();
}

class _ProjectCardState extends State<_ProjectCard> {
  /// Lokasi yang sedang dipratinjau di peta (dipilih dari chip); null = lokasi utama saat ini.
  String? _previewId;

  /// Lokasi kerja diurutkan dari yang terdekat (bila posisi diketahui).
  List<Project> _byDistance(Session s) {
    final list = [...s.myProjects];
    if (s.position != null) list.sort((a, b) => (s.distanceTo(a) ?? double.infinity).compareTo(s.distanceTo(b) ?? double.infinity));
    return list;
  }

  Future<void> _go(List<Project> stops) async {
    if (!await openDirections(stops) && mounted) showSnack(context, 'Google Maps tidak dapat dibuka di perangkat ini.');
  }

  Future<void> _navigate(Session s, Project shown) async {
    final all = _byDistance(s);
    if (all.length <= 1) return _go([shown]);
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Navigasi ke lokasi kerja', style: T.h3),
            const SizedBox(height: 4),
            Text('Anda ditugaskan di ${all.length} lokasi. Rute dibuka di Google Maps dari posisi Anda sekarang.', style: T.small),
            const SizedBox(height: 12),
            for (final p in all)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                  onTap: () {
                    Navigator.pop(c);
                    _go([p]);
                  },
                  child: Row(children: [
                    IconBox(p.isOffice ? Icons.apartment_rounded : Icons.construction_rounded, size: 34),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(p.name, style: T.title),
                        Text(
                          [if (s.distanceTo(p) != null) Fmt.meters(s.distanceTo(p)!), if (p.address.isNotEmpty) p.address].join(' · '),
                          style: T.small,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ]),
                    ),
                    const Icon(Icons.directions_rounded, color: AppColors.primary),
                    const SizedBox(width: 6),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
            PrimaryButton(
              label: 'Rute ke semua lokasi',
              icon: Icons.alt_route_rounded,
              onPressed: () {
                Navigator.pop(c);
                _go(all);
              },
            ),
            const SizedBox(height: 6),
            Center(child: Text(s.position == null ? 'Urutan mengikuti daftar lokasi.' : 'Urutan dari lokasi terdekat.', style: T.tiny)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    final sites = s.myProjects;
    final multi = sites.length > 1;
    final preview = _previewId == null ? null : s.projectById(_previewId);
    final p = (preview != null && sites.any((x) => x.id == preview.id)) ? preview : s.focusProject;
    final pos = s.position;
    final d = p == null ? null : s.distanceTo(p);
    final flexible = s.employee?.policy == AttendancePolicy.flexible;
    final here = s.projectHere();
    final inThis = p != null && here?.id == p.id;
    return AppCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p?.name ?? (sites.isEmpty ? 'Belum ada lokasi kerja' : 'Memuat lokasi…'), style: T.title),
              const SizedBox(height: 2),
              Text(p?.address ?? (sites.isEmpty ? 'Hubungi admin untuk ditugaskan ke proyek.' : ''), style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 8),
          if (multi)
            Semantics(
              label: 'Ditugaskan di ${sites.length} lokasi kerja',
              child: Pill('${sites.length} lokasi kerja', tone: Tone.info, icon: Icons.layers_outlined),
            )
          else
            Icon(p?.isOffice == true ? Icons.apartment_rounded : Icons.near_me_outlined, size: 18, color: AppColors.primary),
        ]),
        const SizedBox(height: 10),
        ProjectMap(
          key: ValueKey(p?.id), // ganti lokasi pratinjau -> peta dipusatkan ulang
          center: p == null ? (pos == null ? null : LatLng(pos.latitude, pos.longitude)) : LatLng(p.lat, p.lng),
          radius: p?.radius ?? 0,
          user: pos == null ? null : LatLng(pos.latitude, pos.longitude),
          userAccuracy: pos?.accuracy,
          height: 150,
        ),
        const SizedBox(height: 10),
        Row(children: [
          if (pos == null)
            const Pill('Mencari lokasi…', tone: Tone.neutral, icon: Icons.gps_not_fixed_rounded)
          else if (flexible)
            const Pill('Presensi fleksibel', tone: Tone.info, icon: Icons.public_rounded)
          else if (inThis || (!multi && here != null))
            const Pill('Dalam radius', tone: Tone.success, icon: Icons.check_circle_outline_rounded)
          else
            const Pill('Di luar radius', tone: Tone.warning, icon: Icons.warning_amber_rounded),
          const SizedBox(width: 8),
          if (d != null) Expanded(child: Text('${Fmt.meters(d)} dari titik', style: T.small, overflow: TextOverflow.ellipsis)) else const Spacer(),
          if (p != null)
            TextButton.icon(
              onPressed: () => _navigate(s, p),
              icon: const Icon(Icons.directions_rounded, size: 18),
              label: const Text('Navigasi'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.primary,
                backgroundColor: AppColors.primarySoft,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(0, 38),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                textStyle: const TextStyle(fontFamily: 'Inter', fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
        ]),
        if (multi) ...[
          const SizedBox(height: 10),
          const Divider(height: 1, color: AppColors.divider),
          const SizedBox(height: 8),
          Text('Lokasi kerja Anda · ketuk untuk melihat di peta', style: T.tiny.copyWith(fontWeight: FontWeight.w600, color: AppColors.textMuted)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final o in _byDistance(s)) _SiteChip(
              project: o,
              distance: s.distanceTo(o),
              selected: o.id == p?.id,
              here: here?.id == o.id,
              onTap: () => setState(() => _previewId = o.id),
            ),
          ]),
        ],
      ]),
    );
  }
}

/// Chip satu lokasi kerja; yang terpilih tampil di peta, yang sedang ditempati diberi tanda centang.
class _SiteChip extends StatelessWidget {
  final Project project;
  final double? distance;
  final bool selected;
  final bool here;
  final VoidCallback onTap;
  const _SiteChip({required this.project, required this.distance, required this.selected, required this.here, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppColors.primary : AppColors.text;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.primarySoft : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9), side: BorderSide(color: selected ? AppColors.primaryLine : AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (here) ...[const Icon(Icons.check_circle_rounded, size: 14, color: AppColors.primary), const SizedBox(width: 5)],
                Text(project.name, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: fg)),
                if (distance != null) Text(' · ${Fmt.meters(distance!)}', style: TextStyle(fontSize: 12, color: selected ? AppColors.primary : AppColors.textMuted)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  final Session session;
  const _TodayCard({required this.session});

  @override
  Widget build(BuildContext context) {
    final s = session;
    final e = s.employee;
    final shift = s.todayShift;
    final open = s.currentShift;
    final leave = s.leaveToday;
    final pendingEm = s.pendingEmergencyToday;
    final action = s.nextAction;
    final second = s.secondaryAction;

    Pill badge;
    if (e?.policy == AttendancePolicy.none) {
      badge = const Pill('Tidak wajib', tone: Tone.neutral);
    } else if (leave != null) {
      badge = Pill(leave.type == RequestType.sakit ? 'Sakit' : 'Izin', tone: Tone.neutral);
    } else if (shift != null && !shift.isOpen) {
      badge = const Pill('Selesai', tone: Tone.success);
    } else if (open != null) {
      badge = const Pill('Sedang bekerja', tone: Tone.success);
    } else if (pendingEm != null) {
      badge = const Pill('Ditinjau atasan', tone: Tone.warning);
    } else {
      badge = const Pill('Belum absen', tone: Tone.info);
    }

    final visit = open?.currentVisit;
    final where = visit == null ? null : '${visit.projectName.isEmpty ? 'Lokasi bebas' : visit.projectName} sejak ${Fmt.time(visit.start)}';
    final reason = s.blockReason;

    String label;
    if (e?.policy == AttendancePolicy.none) {
      label = 'Presensi tidak diwajibkan';
    } else if (leave != null) {
      label = 'Anda ${leave.type == RequestType.sakit ? 'sakit' : 'izin'} hari ini';
    } else if (pendingEm != null) {
      label = 'Menunggu tinjauan atasan';
    } else if (shift != null && !shift.isOpen && open == null) {
      label = 'Presensi selesai';
    } else {
      label = action?.label ?? (open == null ? 'Absen Masuk' : 'Absen Pulang');
    }

    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [const Expanded(child: Text('Kehadiran hari ini', style: T.title)), badge]),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: _timeCol('Masuk', shift?.masuk, s)),
          Expanded(child: _timeCol('Pulang', shift?.pulang, s)),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Jadwal', style: T.small),
              const SizedBox(height: 4),
              Text(e == null || e.policy == AttendancePolicy.none ? '—' : '${Fmt.hhmm(e.scheduleStart)}–${Fmt.hhmm(e.scheduleEnd)}', style: T.label.copyWith(fontSize: 13)),
            ]),
          ),
        ]),
        if (where != null) ...[
          const SizedBox(height: 10),
          Row(children: [
            const Icon(Icons.place_outlined, size: 15, color: AppColors.primary),
            const SizedBox(width: 6),
            Expanded(child: Text(where, style: T.small.copyWith(color: AppColors.text))),
          ]),
        ],
        if (shift != null && shift.visits.length > 1) ...[
          const SizedBox(height: 4),
          Text('${shift.visits.length} lokasi hari ini', style: T.tiny),
        ],
        const SizedBox(height: 14),
        PrimaryButton(
          label: label,
          icon: action == null ? null : (action.kind == AttendanceKind.masuk ? Icons.center_focus_weak_rounded : (action.kind == AttendanceKind.pindah ? Icons.swap_horiz_rounded : Icons.logout_rounded)),
          onPressed: action == null ? null : () => startAttendance(context, action),
        ),
        if (second != null) ...[
          const SizedBox(height: 8),
          SecondaryButton(label: second.label, icon: Icons.logout_rounded, onPressed: () => startAttendance(context, second)),
        ],
        if (action == null && reason != null && e?.policy != AttendancePolicy.none && leave == null && pendingEm == null && !(shift != null && !shift.isOpen && open == null)) ...[
          const SizedBox(height: 8),
          Text(reason, style: T.small, textAlign: TextAlign.center),
        ],
        if (pendingEm != null) ...[
          const SizedBox(height: 8),
          Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => RequestStatusScreen(request: pendingEm))),
              child: const Text('Lihat status pengajuan', style: TextStyle(color: AppColors.primary, fontWeight: FontWeight.w600, fontSize: 12.5)),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _timeCol(String label, AttendanceEvent? m, Session s) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: T.small),
        const SizedBox(height: 2),
        Row(children: [
          Text(m == null ? '— —' : Fmt.time(m.time), style: T.h2.copyWith(fontSize: m == null ? 16 : 22, color: m == null ? AppColors.textFaint : AppColors.text)),
          if (m != null && s.isPendingOffline(m.id)) ...[const SizedBox(width: 4), const Icon(Icons.cloud_off_rounded, size: 13, color: AppColors.amber)],
        ]),
      ]);
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool highlighted;
  const _ActionTile({required this.icon, required this.title, required this.subtitle, required this.onTap, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      onTap: onTap,
      color: highlighted ? AppColors.amberSoft : Colors.white,
      borderColor: highlighted ? AppColors.amberLine : AppColors.border,
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconBox(icon,
            size: 32,
            bg: highlighted ? const Color(0xFFFBE3BA) : AppColors.primarySoft,
            fg: highlighted ? AppColors.amber : AppColors.primary),
        const SizedBox(height: 10),
        Text(title, style: T.label),
        const SizedBox(height: 2),
        Text(subtitle, style: T.tiny.copyWith(color: AppColors.textMuted)),
      ]),
    );
  }
}
