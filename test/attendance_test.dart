import 'package:flutter_test/flutter_test.dart';
import 'package:presentia/models/attendance.dart';
import 'package:presentia/models/models.dart';

Employee emp({String start = '07:30', String end = '17:00'}) => Employee(
      id: 'e1',
      companyId: 'c1',
      employeeNo: 'K-1',
      name: 'Andi',
      phone: '',
      email: '',
      position: 'Pelaksana',
      projectIds: const ['p1', 'p2'],
      policy: AttendancePolicy.onsite,
      scheduleStart: start,
      scheduleEnd: end,
      workDays: const [1, 2, 3, 4, 5, 6],
      status: 'aktif',
    );

AttendanceEvent ev(String id, AttendanceKind kind, DateTime t, {String date = '2026-11-05', String? project = 'p1', int late = 0}) => AttendanceEvent(
      id: id,
      companyId: 'c1',
      employeeId: 'e1',
      uid: 'u1',
      date: date,
      kind: kind,
      projectId: project,
      projectName: project == null ? '' : 'Proyek $project',
      time: t,
      lat: 0,
      lng: 0,
      lateMinutes: late,
    );

void main() {
  group('lateMinutesFor', () {
    test('on time and late', () {
      expect(lateMinutesFor(DateTime(2026, 11, 5, 7, 20), '07:30'), 0);
      expect(lateMinutesFor(DateTime(2026, 11, 5, 7, 52), '07:30'), 22);
    });
    test('night shift across midnight', () {
      expect(lateMinutesFor(DateTime(2026, 11, 5, 21, 50), '22:00'), 0);
      expect(lateMinutesFor(DateTime(2026, 11, 6, 0, 30), '22:00'), 150);
    });
  });

  group('shift dates and schedule end', () {
    test('day shift is today', () {
      expect(shiftDateFor(DateTime(2026, 11, 5, 7, 0), emp()), '2026-11-05');
    });
    test('night shift checked in after midnight belongs to yesterday', () {
      final night = emp(start: '22:00', end: '06:00');
      expect(shiftDateFor(DateTime(2026, 11, 6, 0, 30), night), '2026-11-05');
      expect(shiftDateFor(DateTime(2026, 11, 5, 21, 55), night), '2026-11-05');
    });
    test('early leave and overtime', () {
      expect(earlyAndOvertime(DateTime(2026, 11, 5, 16, 30), '2026-11-05', emp()), (30, 0));
      expect(earlyAndOvertime(DateTime(2026, 11, 5, 19, 5), '2026-11-05', emp()), (0, 125));
      final night = emp(start: '22:00', end: '06:00');
      expect(earlyAndOvertime(DateTime(2026, 11, 6, 6, 45), '2026-11-05', night), (0, 45));
    });
  });

  group('shifts', () {
    test('masuk, pindah, pulang builds two visits', () {
      final s = Shift.fromEvents([
        ev('3', AttendanceKind.pulang, DateTime(2026, 11, 5, 17, 5), project: 'p2'),
        ev('1', AttendanceKind.masuk, DateTime(2026, 11, 5, 7, 40), late: 10),
        ev('2', AttendanceKind.pindah, DateTime(2026, 11, 5, 12, 0), project: 'p2'),
      ]);
      expect(s.visits.length, 2);
      expect(s.visits[0].projectId, 'p1');
      expect(s.visits[0].end, DateTime(2026, 11, 5, 12, 0));
      expect(s.visits[1].projectId, 'p2');
      expect(s.visits[1].end, DateTime(2026, 11, 5, 17, 5));
      expect(s.isOpen, false);
      expect(s.lateMinutes, 10);
    });
    test('a repeated masuk at the same project is ignored', () {
      final s = Shift.fromEvents([
        ev('1', AttendanceKind.masuk, DateTime(2026, 11, 5, 7, 25)),
        ev('2', AttendanceKind.masuk, DateTime(2026, 11, 5, 7, 26)),
      ]);
      expect(s.visits.length, 1);
      expect(s.currentVisit!.projectId, 'p1');
    });
    test('open shift expires after the maximum shift length', () {
      final events = [ev('1', AttendanceKind.masuk, DateTime(2026, 11, 4, 7, 30), date: '2026-11-04')];
      expect(openShift(events, DateTime(2026, 11, 4, 18, 0)), isNotNull);
      expect(openShift(events, DateTime(2026, 11, 5, 7, 0)), isNull);
    });
    test('a finished shift is not open', () {
      final events = [
        ev('1', AttendanceKind.masuk, DateTime(2026, 11, 5, 7, 30)),
        ev('2', AttendanceKind.pulang, DateTime(2026, 11, 5, 17, 0)),
      ];
      expect(openShift(events, DateTime(2026, 11, 5, 18, 0)), isNull);
      expect(shiftOn(events, '2026-11-05')!.pulang, isNotNull);
    });
  });

  group('requests', () {
    test('leave dates round-trip as date keys', () {
      final r = LeaveRequest(
        id: 'r1',
        type: RequestType.izin,
        category: 'keluarga',
        employeeId: 'e1',
        uid: 'u1',
        employeeName: 'Andi',
        position: 'Pelaksana',
        approverId: 'e2',
        startDate: DateTime(2026, 11, 8),
        endDate: DateTime(2026, 11, 9),
        reason: 'Acara keluarga',
        status: RequestStatus.menunggu,
        createdAt: DateTime(2026, 11, 5, 9),
      );
      final m = r.toMap();
      expect(m['startDate'], '2026-11-08');
      final back = LeaveRequest.fromMap('r1', m);
      expect(back.days, 2);
      expect(back.coversDay(DateTime(2026, 11, 9, 15)), true);
      expect(back.coversDay(DateTime(2026, 11, 10)), false);
      expect(back.toAdmin, false);
    });
  });
}
