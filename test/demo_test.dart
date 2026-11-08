import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:presentia/core/formatters.dart';
import 'package:presentia/data/demo_repository.dart';
import 'package:presentia/data/demo_seed.dart';
import 'package:presentia/data/demo_settings.dart';
import 'package:presentia/models/models.dart';

void main() {
  // Rabu siang, agar contoh untuk hari ini (tim) ikut terbentuk.
  final now = DateTime(2026, 11, 4, 13, 0);
  const sample = DemoSettings(sampleData: true, allMenus: true);
  const clean = DemoSettings(sampleData: false);

  test('clean data starts with nothing but the current employment', () {
    final d = seedDemo(now, clean);
    expect(d.events, isEmpty);
    expect(d.requests, isEmpty);
    expect(d.crew, isEmpty);
    expect(d.crewDays, isEmpty);
    expect(d.history.single.companyId, Demo.companyId);
  });

  test('sample data covers every kind of record', () {
    final d = seedDemo(now, sample);
    final mine = d.events.where((e) => e.uid == Demo.uid && e.companyId == Demo.companyId).toList();
    expect(mine.any((e) => e.lateMinutes > 0), isTrue, reason: 'telat');
    expect(mine.any((e) => e.source == 'offline'), isTrue, reason: 'presensi offline');
    expect(mine.any((e) => e.source == 'darurat'), isTrue, reason: 'absen darurat disetujui');
    expect(mine.any((e) => e.kind == AttendanceKind.pindah), isTrue, reason: 'pindah lokasi');
    expect(mine.any((e) => e.overtimeMinutes > 30), isTrue, reason: 'lembur');
    expect(mine.where((e) => e.date == Fmt.dateKey(now)), isEmpty, reason: 'hari ini dibiarkan kosong untuk dicoba');

    final reqs = d.requests.where((r) => r.uid == Demo.uid).toList();
    for (final t in RequestType.values) {
      expect(reqs.any((r) => r.type == t), isTrue, reason: t.name);
    }
    expect(reqs.map((r) => r.status).toSet(), containsAll([RequestStatus.menunggu, RequestStatus.disetujui, RequestStatus.ditolak]));

    // Tidak ada presensi pada hari izin/sakit yang disetujui.
    for (final r in reqs.where((r) => (r.type == RequestType.izin || r.type == RequestType.sakit) && r.status == RequestStatus.disetujui)) {
      expect(mine.where((e) => r.coversDay(Fmt.parseDateKey(e.date))), isEmpty, reason: r.reason);
    }
    // Setiap lembur menunjuk hari dengan absen pulang yang memang melewati batas.
    for (final r in reqs.where((r) => r.type == RequestType.lembur)) {
      expect(mine.any((e) => e.kind == AttendanceKind.pulang && e.date == r.date && e.overtimeMinutes == r.overtimeMinutes), isTrue);
    }

    expect(d.crew.length, 4);
    expect(d.crewDays, isNotEmpty);
    expect(d.history.length, 2);
    expect(d.events.any((e) => e.companyId == Demo.pastCompanyId), isTrue);
  });

  test('team and approvals appear only with all menus enabled', () async {
    final on = DemoRepository(sample, now: now);
    expect((await on.watchTeam(Demo.companyId, Demo.eid).first).length, 3);
    final waiting = (await on.watchApprovals(Demo.companyId, Demo.eid).first).where((r) => r.status == RequestStatus.menunggu);
    expect(waiting, isNotEmpty);
    expect((await on.getEmployee(Demo.person.employment!))!.isMandor, isTrue);

    final off = DemoRepository(const DemoSettings(sampleData: true, allMenus: false), now: now);
    expect(await off.watchTeam(Demo.companyId, Demo.eid).first, isEmpty);
    expect(await off.watchApprovals(Demo.companyId, Demo.eid).first, isEmpty);
    expect((await off.getEmployee(Demo.person.employment!))!.isMandor, isFalse);
  });

  test('project placement follows the radius setting', () {
    const lat = -7.78, lng = 110.40;
    final site = Demo.projects.first;
    final inside = Demo.place(site, lat, lng, const DemoSettings(outsideRadius: false));
    final outside = Demo.place(site, lat, lng, const DemoSettings(outsideRadius: true));
    expect(Geolocator.distanceBetween(inside.lat, inside.lng, lat, lng), lessThan(1));
    final d = Geolocator.distanceBetween(outside.lat, outside.lng, lat, lng);
    expect(d, greaterThan(900));
    expect(d, lessThan(1300));
    final office = Demo.place(Demo.projects[1], lat, lng, const DemoSettings());
    expect(Geolocator.distanceBetween(office.lat, office.lng, lat, lng), greaterThan(office.radius));
  });

  test('a new session starts again from the defaults', () async {
    final first = DemoRepository(sample, now: now);
    final before = (await first.watchMyRequests(Demo.companyId, Demo.uid).first).length;
    final pending = (await first.watchMyRequests(Demo.companyId, Demo.uid).first).firstWhere((r) => r.status == RequestStatus.menunggu);
    await first.cancelRequest(Demo.companyId, pending);
    await first.submitRequest(
      Demo.companyId,
      LeaveRequest(id: '', type: RequestType.sakit, employeeId: Demo.eid, uid: Demo.uid, employeeName: Demo.name, position: '', reason: 'x', status: RequestStatus.menunggu, createdAt: now),
    );
    expect((await first.watchMyRequests(Demo.companyId, Demo.uid).first).length, before + 1);

    final second = DemoRepository(sample, now: now);
    final again = await second.watchMyRequests(Demo.companyId, Demo.uid).first;
    expect(again.length, before);
    expect(again.firstWhere((r) => r.id == pending.id).status, RequestStatus.menunggu);
  });

  test('face registration is required only when it is not skipped', () async {
    final skip = DemoRepository(const DemoSettings(skipFace: true), now: now);
    expect((await skip.getEmployee(Demo.person.employment!))!.faceRegistered, isTrue);
    final real = DemoRepository(const DemoSettings(skipFace: false), now: now);
    expect((await real.getEmployee(Demo.person.employment!))!.faceRegistered, isFalse);
    await real.markFaceRegistered(Demo.person.employment!);
    expect((await real.getEmployee(Demo.person.employment!))!.faceRegistered, isTrue);
  });
}
