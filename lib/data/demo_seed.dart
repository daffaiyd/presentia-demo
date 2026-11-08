import 'dart:math' as math;

import '../core/formatters.dart';
import '../models/attendance.dart';
import '../models/crew.dart';
import '../models/models.dart';
import 'demo_settings.dart';

/// Akun, perusahaan dan proyek aplikasi demo. Semuanya hanya ada di memori.
class Demo {
  static const companyId = 'demo-company';
  static const company = Company(id: companyId, name: 'PT Presentia', address: 'Jl. Raya Solo–Yogyakarta, Kalasan');

  static const uid = 'demo-uid';
  static const eid = 'demo-saya';
  static const name = 'Pengguna Demo';
  static const email = 'demo@presentia.app';
  static const supervisorEid = 'demo-atasan';
  static const supervisorName = 'Atasan Demo';

  static const siteId = 'demo-proyek';
  static const officeId = 'demo-kantor';

  /// Titik contoh untuk riwayat (bukan titik yang dipakai saat presensi langsung).
  static const siteLat = -7.7612, siteLng = 110.4721;

  static const pastCompanyId = 'demo-lama';
  static const pastCompanyName = 'CV Demo Bangun';

  static const projects = [
    Project(id: siteId, name: 'Proyek Kalasan', clientName: 'Contoh klien', address: 'Kalasan, Sleman', lat: siteLat, lng: siteLng, radius: 100),
    Project(id: officeId, name: 'Kantor Sleman', type: 'kantor', address: 'Sleman, Yogyakarta', lat: -7.7166, lng: 110.3550, radius: 80),
  ];

  static const person = Person(
    uid: uid,
    name: name,
    email: email,
    employment: EmploymentRef(companyId: companyId, employeeId: eid, companyName: 'PT Presentia'),
  );

  static Employee me(DemoSettings s, {bool faceRegistered = true}) => Employee(
        id: eid,
        companyId: companyId,
        employeeNo: 'DEMO-01',
        name: name,
        phone: '',
        email: email,
        position: 'Pelaksana',
        supervisorId: supervisorEid,
        supervisorName: supervisorName,
        projectIds: const [siteId, officeId],
        policy: AttendancePolicy.onsite,
        scheduleStart: '07:30',
        scheduleEnd: '17:00',
        workDays: const [1, 2, 3, 4, 5, 6],
        status: 'aktif',
        uid: uid,
        deviceId: 'demo',
        faceRegistered: faceRegistered,
        isMandor: s.allMenus,
      );

  /// Bawahan contoh (hanya bila "Aktifkan semua menu" dipilih).
  static const _team = [
    ('demo-tim-1', 'Wanda', 'Drafter', 'DEMO-02'),
    ('demo-tim-2', 'Clint', 'Surveyor', 'DEMO-03'),
    ('demo-tim-3', 'Sam', 'Staf Logistik', 'DEMO-04'),
  ];

  static List<Employee> team() => [
        for (final t in _team)
          Employee(
            id: t.$1,
            companyId: companyId,
            employeeNo: t.$4,
            name: t.$2,
            phone: '',
            email: '',
            position: t.$3,
            supervisorId: eid,
            supervisorName: name,
            projectIds: const [siteId],
            policy: AttendancePolicy.onsite,
            scheduleStart: '07:30',
            scheduleEnd: '17:00',
            workDays: const [1, 2, 3, 4, 5, 6],
            status: 'aktif',
            uid: 'uid-${t.$1}',
            faceRegistered: true,
          ),
      ];

  /// Letak proyek saat presensi langsung, dihitung dari posisi ponsel.
  /// Di dalam radius: Proyek Kalasan tepat di posisi ponsel. Di luar radius: ±1,1 km dari ponsel.
  /// Kantor Sleman selalu ±3 km dari ponsel.
  static Project place(Project p, double lat, double lng, DemoSettings s) {
    final (north, east) = switch (p.id) {
      siteId => s.outsideRadius ? (800.0, 750.0) : (0.0, 0.0),
      _ => (-1800.0, -2400.0),
    };
    final (la, ln) = offset(lat, lng, north, east);
    return p.copyWith(lat: la, lng: ln);
  }

  /// Titik yang bergeser [north] dan [east] meter dari (lat, lng).
  static (double, double) offset(double lat, double lng, double north, double east) {
    const m = 111320.0;
    return (lat + north / m, lng + east / (m * math.cos(lat * math.pi / 180)));
  }
}

/// Isi awal satu sesi demo.
class DemoData {
  final List<AttendanceEvent> events;
  final List<LeaveRequest> requests;
  final List<CrewWorker> crew;
  final Map<String, CrewDay> crewDays;
  final List<EmploymentHistory> history;

  DemoData({required this.events, required this.requests, required this.crew, required this.crewDays, required this.history});
}

/// Kejadian presensi dari absen darurat yang disetujui (ID = ID pengajuan).
AttendanceEvent emergencyEvent(String cid, LeaveRequest r) {
  return AttendanceEvent(
    id: r.id,
    companyId: cid,
    employeeId: r.employeeId,
    uid: r.uid,
    date: r.eventDate ?? Fmt.dateKey(r.createdAt),
    kind: r.attendanceKind ?? AttendanceKind.masuk,
    projectId: r.projectId,
    projectName: r.projectName,
    time: r.eventTime ?? r.createdAt,
    lat: r.lat ?? 0,
    lng: r.lng ?? 0,
    accuracy: r.accuracy ?? 0,
    distance: r.distance,
    inRadius: false,
    source: 'darurat',
    requestId: r.id,
    lateMinutes: r.lateMinutes,
    earlyMinutes: r.earlyMinutes,
    overtimeMinutes: r.overtimeMinutes,
  );
}

/// Membuat isi awal sesi. Tanpa contoh data: semuanya kosong kecuali riwayat pekerjaan saat ini.
DemoData seedDemo(DateTime now, DemoSettings s) {
  final today = DateTime(now.year, now.month, now.day);
  DateTime day(int offset) => today.add(Duration(days: offset));
  final current = EmploymentHistory(
    companyId: Demo.companyId,
    companyName: Demo.company.name,
    employeeId: Demo.eid,
    employeeNo: 'DEMO-01',
    position: 'Pelaksana',
    linkedAt: day(-120),
  );
  if (!s.sampleData) {
    return DemoData(events: [], requests: [], crew: [], crewDays: {}, history: [current]);
  }

  final me = Demo.me(s);
  final site = Demo.projects[0], office = Demo.projects[1];
  final events = <AttendanceEvent>[];
  final requests = <LeaveRequest>[];
  var seq = 0;
  String id(String p) => 'seed-$p-${seq++}';
  DateTime at(DateTime d, int minutes) => d.add(Duration(minutes: minutes));

  AttendanceEvent ev(Employee e, DateTime time, AttendanceKind kind, Project p, math.Random r,
      {String date = '', String source = 'normal', String companyId = Demo.companyId}) {
    final dk = date.isEmpty ? Fmt.dateKey(time) : date;
    var late = 0, early = 0, overtime = 0;
    if (kind == AttendanceKind.masuk && e.worksOn(Fmt.parseDateKey(dk))) late = lateMinutesFor(time, e.scheduleStart);
    if (kind == AttendanceKind.pulang) (early, overtime) = earlyAndOvertime(time, dk, e);
    final dist = 5.0 + r.nextInt(55);
    final (la, ln) = Demo.offset(p.lat, p.lng, dist * 0.6, dist * 0.8);
    return AttendanceEvent(
      id: id('ev'),
      companyId: companyId,
      employeeId: e.id,
      uid: e.uid ?? '',
      date: dk,
      kind: kind,
      projectId: p.id,
      projectName: p.name,
      time: time,
      lat: la,
      lng: ln,
      accuracy: 4.0 + r.nextInt(12),
      distance: dist,
      inRadius: true,
      source: source,
      deviceId: 'demo',
      lateMinutes: late,
      earlyMinutes: early,
      overtimeMinutes: overtime,
    );
  }

  LeaveRequest req({
    required Employee e,
    required RequestType type,
    String? category,
    required String reason,
    required RequestStatus status,
    required DateTime createdAt,
    DateTime? start,
    DateTime? end,
    String? note,
    bool toMe = false,
    AttendanceKind? kind,
    DateTime? eventTime,
    double distance = 0,
    String? date,
    int overtime = 0,
    DateTime? checkout,
  }) {
    final reviewed = status == RequestStatus.disetujui || status == RequestStatus.ditolak;
    double? la, ln;
    if (type == RequestType.darurat) (la, ln) = Demo.offset(site.lat, site.lng, distance * 0.6, distance * 0.8);
    final t = eventTime ?? createdAt;
    final dk = Fmt.dateKey(t);
    var late = 0, early = 0, ot = overtime;
    if (type == RequestType.darurat && kind == AttendanceKind.masuk) late = lateMinutesFor(t, e.scheduleStart);
    if (type == RequestType.darurat && kind == AttendanceKind.pulang) (early, ot) = earlyAndOvertime(t, dk, e);
    return LeaveRequest(
      id: id('req'),
      type: type,
      category: category,
      employeeId: e.id,
      uid: e.uid ?? '',
      employeeName: e.name,
      employeeNo: e.employeeNo,
      position: e.position,
      approverId: toMe ? Demo.eid : Demo.supervisorEid,
      approverName: toMe ? Demo.name : Demo.supervisorName,
      projectId: site.id,
      projectName: site.name,
      startDate: start,
      endDate: end,
      reason: reason,
      status: status,
      createdAt: createdAt,
      reviewedByName: reviewed ? (toMe ? Demo.name : Demo.supervisorName) : null,
      reviewedAt: reviewed ? createdAt.add(const Duration(hours: 3)) : null,
      reviewNote: note,
      attendanceKind: type == RequestType.darurat ? kind : null,
      eventTime: type == RequestType.darurat ? t : null,
      eventDate: type == RequestType.darurat ? dk : null,
      lat: la,
      lng: ln,
      accuracy: type == RequestType.darurat ? 9 : null,
      distance: type == RequestType.darurat ? distance : null,
      radius: type == RequestType.darurat ? site.radius : null,
      projectLat: type == RequestType.darurat ? site.lat : null,
      projectLng: type == RequestType.darurat ? site.lng : null,
      lateMinutes: late,
      earlyMinutes: early,
      date: date,
      overtimeMinutes: ot,
      scheduleEnd: type == RequestType.lembur ? e.scheduleEnd : null,
      checkoutTime: checkout,
    );
  }

  // ---------- pengajuan izin & sakit milik pengguna
  requests.addAll([
    req(
      e: me,
      type: RequestType.izin,
      category: 'keluarga',
      reason: 'Menghadiri pernikahan saudara di Klaten.',
      status: RequestStatus.disetujui,
      createdAt: at(day(-14), 19 * 60),
      start: day(-10),
      end: day(-9),
    ),
    req(
      e: me,
      type: RequestType.sakit,
      reason: 'Demam sejak semalam, sudah periksa ke puskesmas.',
      status: RequestStatus.disetujui,
      createdAt: at(day(-17), 6 * 60 + 40),
      start: day(-17),
      end: day(-17),
    ),
    req(
      e: me,
      type: RequestType.izin,
      category: 'lainnya',
      reason: 'Mengurus perpanjangan SIM.',
      status: RequestStatus.ditolak,
      createdAt: at(day(-8), 20 * 60),
      start: day(-6),
      end: day(-6),
      note: 'Hari itu ada pengecoran. Mohon ajukan untuk hari lain.',
    ),
    req(
      e: me,
      type: RequestType.izin,
      category: 'tugas_luar',
      reason: 'Mengurus perizinan proyek di kantor dinas.',
      status: RequestStatus.menunggu,
      createdAt: at(day(-1), 18 * 60 + 15),
      start: day(3),
      end: day(3),
    ),
  ]);
  final leaveDays = {for (final r in requests.where((r) => r.status == RequestStatus.disetujui)) for (var d = r.startDate!; !d.isAfter(r.endDate!); d = d.add(const Duration(days: 1))) Fmt.dateKey(d)};

  // ---------- absen darurat milik pengguna
  final daruratOk = req(
    e: me,
    type: RequestType.darurat,
    kind: AttendanceKind.masuk,
    reason: 'Jalan menuju lokasi ditutup karena banjir, saya menunggu di pos depan.',
    status: RequestStatus.disetujui,
    createdAt: at(day(-4), 7 * 60 + 22),
    distance: 1250,
  );
  final daruratNo = req(
    e: me,
    type: RequestType.darurat,
    kind: AttendanceKind.pulang,
    reason: 'Lupa absen pulang, sudah dalam perjalanan pulang.',
    status: RequestStatus.ditolak,
    createdAt: at(day(-12), 17 * 60 + 25),
    distance: 4300,
    note: 'Absen pulang harus dilakukan di lokasi.',
  );
  requests.addAll([daruratOk, daruratNo]);
  events.add(emergencyEvent(Demo.companyId, daruratOk));

  // ---------- riwayat presensi 45 hari terakhir
  final overtimeDays = <AttendanceEvent>[];
  for (var i = 45; i >= 1; i--) {
    final d = day(-i);
    final dk = Fmt.dateKey(d);
    if (!me.worksOn(d) || leaveDays.contains(dk) || i == 20) continue; // i == 20: tidak hadir tanpa keterangan
    final r = math.Random(1000 + i);
    final source = i % 5 == 3 ? 'offline' : 'normal';
    if (i != 4) events.add(ev(me, at(d, 7 * 60 + 5 + r.nextInt(40)), AttendanceKind.masuk, site, r, source: source));
    if (i % 4 == 1) events.add(ev(me, at(d, 12 * 60 + r.nextInt(40)), AttendanceKind.pindah, office, r, source: source));
    if (i == 12) continue; // absen pulang darurat ditolak
    final pulang = ev(me, at(d, 16 * 60 + 40 + r.nextInt(110)), AttendanceKind.pulang, i % 4 == 1 ? office : site, r, source: source);
    events.add(pulang);
    if (pulang.overtimeMinutes > 30) overtimeDays.add(pulang);
  }

  // ---------- pengajuan lembur dari hari-hari yang melewati batas
  const lemburReasons = [
    'Pengecoran pelat lantai 2 harus selesai hari ini.',
    'Menunggu truk material datang sore.',
    'Memperbaiki bekisting yang bergeser setelah hujan.',
    'Rapat koordinasi dengan pengawas sampai sore.',
  ];
  overtimeDays.sort((a, b) => b.time.compareTo(a.time));
  for (var k = 0; k < overtimeDays.length; k++) {
    final p = overtimeDays[k];
    requests.add(req(
      e: me,
      type: RequestType.lembur,
      reason: lemburReasons[k % lemburReasons.length],
      status: k == 0 ? RequestStatus.menunggu : (k % 4 == 2 ? RequestStatus.ditolak : RequestStatus.disetujui),
      createdAt: p.time.add(const Duration(minutes: 4)),
      date: p.date,
      overtime: p.overtimeMinutes,
      checkout: p.time,
      note: k % 4 == 2 ? 'Pekerjaan bisa dilanjutkan besok pagi.' : null,
    ));
  }

  // ---------- presensi di perusahaan sebelumnya
  final past = Employee.fromMap(Demo.eid, Demo.pastCompanyId, {...me.toMap(), 'employeeNo': 'CDB-11'});
  const pastSite = Project(id: 'demo-lama-proyek', name: 'Proyek Maguwo', address: '', lat: -7.7840, lng: 110.4310, radius: 100);
  for (var i = 160; i >= 125; i--) {
    final d = day(-i);
    if (!past.worksOn(d)) continue;
    final r = math.Random(5000 + i);
    events.add(ev(past, at(d, 7 * 60 + 2 + r.nextInt(38)), AttendanceKind.masuk, pastSite, r, companyId: Demo.pastCompanyId));
    events.add(ev(past, at(d, 16 * 60 + 50 + r.nextInt(70)), AttendanceKind.pulang, pastSite, r, companyId: Demo.pastCompanyId));
  }
  final history = [
    current,
    EmploymentHistory(
      companyId: Demo.pastCompanyId,
      companyName: Demo.pastCompanyName,
      employeeId: Demo.eid,
      employeeNo: 'CDB-11',
      position: 'Pelaksana',
      linkedAt: day(-400),
      endedAt: day(-121),
    ),
  ];

  // ---------- tim (bawahan) dan pengajuan yang menunggu keputusan pengguna
  final team = Demo.team();
  final wanda = team[0], clint = team[1], sam = team[2];
  final yesterday = day(-1);
  var t = 0;
  for (final m in team) {
    final r = math.Random(9000 + t++);
    if (m.worksOn(yesterday)) {
      events.add(ev(m, at(yesterday, 7 * 60 + 8 + r.nextInt(30)), AttendanceKind.masuk, site, r));
      events.add(ev(m, at(yesterday, 17 * 60 + r.nextInt(40)), AttendanceKind.pulang, site, r));
    }
  }
  final nowMin = now.hour * 60 + now.minute;
  if (wanda.worksOn(today) && nowMin > 7 * 60 + 12) events.add(ev(wanda, at(today, 7 * 60 + 12), AttendanceKind.masuk, site, math.Random(1)));
  if (clint.worksOn(today) && nowMin > 7 * 60 + 41) events.add(ev(clint, at(today, 7 * 60 + 41), AttendanceKind.masuk, site, math.Random(2)));
  final samTime = nowMin > 7 * 60 + 25 ? at(today, 7 * 60 + 25) : at(yesterday, 7 * 60 + 25);
  final clintOt = [for (final e in events) if (e.employeeId == clint.id && e.kind == AttendanceKind.pulang) e].firstOrNull;
  requests.addAll([
    req(
      e: sam,
      toMe: true,
      type: RequestType.darurat,
      kind: AttendanceKind.masuk,
      reason: 'Ban motor bocor di jalan, sedang ditambal sekitar 1 km dari lokasi.',
      status: RequestStatus.menunggu,
      createdAt: samTime,
      distance: 1050,
    ),
    req(
      e: wanda,
      toMe: true,
      type: RequestType.izin,
      category: 'keluarga',
      reason: 'Menemani anak kontrol ke rumah sakit.',
      status: RequestStatus.menunggu,
      createdAt: at(yesterday, 19 * 60 + 30),
      start: day(2),
      end: day(3),
    ),
    if (clintOt != null)
      req(
        e: clint,
        toMe: true,
        type: RequestType.lembur,
        reason: 'Pengukuran ulang as kolom setelah revisi gambar.',
        status: RequestStatus.menunggu,
        createdAt: clintOt.time.add(const Duration(minutes: 3)),
        date: clintOt.date,
        overtime: math.max(clintOt.overtimeMinutes, 45),
        checkout: clintOt.time,
      ),
    req(
      e: wanda,
      toMe: true,
      type: RequestType.sakit,
      reason: 'Flu dan demam.',
      status: RequestStatus.disetujui,
      createdAt: at(day(-8), 6 * 60 + 15),
      start: day(-8),
      end: day(-8),
    ),
    req(
      e: sam,
      toMe: true,
      type: RequestType.izin,
      category: 'lainnya',
      reason: 'Acara keluarga di luar kota.',
      status: RequestStatus.ditolak,
      createdAt: at(day(-16), 20 * 60),
      start: day(-14),
      end: day(-13),
      note: 'Material datang hari itu, mohon geser jadwalnya.',
    ),
  ]);

  // ---------- kru harian mandor
  const crew = [
    CrewWorker(id: 'demo-kru-1', name: 'Tony', role: 'Tukang Batu'),
    CrewWorker(id: 'demo-kru-2', name: 'Steve', role: 'Tukang Besi'),
    CrewWorker(id: 'demo-kru-3', name: 'Bruce', role: 'Kenek'),
    CrewWorker(id: 'demo-kru-4', name: 'Peter', role: 'Laden'),
  ];
  final crewDays = <String, CrewDay>{};
  for (var i = 21; i >= 1; i--) {
    final d = day(-i);
    if (!me.worksOn(d)) continue;
    final r = math.Random(7000 + i);
    final dk = Fmt.dateKey(d);
    crewDays[dk] = CrewDay(
      date: dk,
      companyId: Demo.companyId,
      companyName: Demo.company.name,
      projectId: site.id,
      projectName: site.name,
      entries: {
        for (final w in crew)
          w.id: () {
            final x = r.nextDouble();
            final status = x < 0.8 ? CrewStatus.hadir : (x < 0.9 ? CrewStatus.setengah : CrewStatus.absen);
            return CrewEntry(
              name: w.name,
              role: w.role,
              status: status,
              overtimeHours: status == CrewStatus.hadir && r.nextDouble() < 0.25 ? (1 + r.nextInt(2)).toDouble() : 0,
              note: status == CrewStatus.absen ? (r.nextBool() ? 'Sakit' : 'Pulang kampung') : '',
            );
          }(),
      },
    );
  }

  return DemoData(events: events, requests: requests, crew: [...crew], crewDays: crewDays, history: history);
}
