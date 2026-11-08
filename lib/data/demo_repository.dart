import 'dart:async';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../models/crew.dart';
import '../models/models.dart';
import 'demo_seed.dart';
import 'demo_settings.dart';
import 'repository.dart';

/// Data satu sesi demo, hanya di memori. Tidak ada koneksi database dan tidak ada yang
/// ditulis ke penyimpanan perangkat: menutup sesi (Keluar) atau aplikasi menghapus semuanya,
/// dan sesi berikutnya dimulai lagi dari isi awal yang sama.
class DemoRepository implements Repository {
  DemoRepository(this.settings, {DateTime? now}) {
    final d = seedDemo(now ?? DateTime.now(), settings);
    _events = d.events;
    _requests = d.requests;
    _crew = d.crew;
    _crewDays = d.crewDays;
    _history = d.history;
    _me = Demo.me(settings, faceRegistered: settings.skipFace);
  }

  final DemoSettings settings;
  final _changes = StreamController<void>.broadcast();
  late List<AttendanceEvent> _events;
  late List<LeaveRequest> _requests;
  late List<CrewWorker> _crew;
  late Map<String, CrewDay> _crewDays;
  late List<EmploymentHistory> _history;
  late Employee _me;
  final Map<String, Uint8List> _photos = {};

  void _changed() => _changes.add(null);

  Stream<T> _watch<T>(T Function() compute) async* {
    yield compute();
    await for (final _ in _changes.stream) {
      yield compute();
    }
  }

  void dispose() => _changes.close();

  // ------------------------------------------------------------------ kepegawaian

  Employee? _employee(String eid) {
    if (eid == Demo.eid) return _me;
    for (final e in Demo.team()) {
      if (e.id == eid) return e;
    }
    return null;
  }

  @override
  Stream<Employee?> watchEmployee(EmploymentRef ref) => _watch(() => _employee(ref.employeeId));
  @override
  Future<Employee?> getEmployee(EmploymentRef ref) async => _employee(ref.employeeId);
  @override
  Future<Company?> getCompany(String companyId) async => Demo.company;
  @override
  Stream<List<Project>> watchProjects(String companyId) => _watch(() => Demo.projects);

  @override
  Future<void> markFaceRegistered(EmploymentRef ref) async {
    _me = Employee.fromMap(_me.id, _me.companyId, {..._me.toMap(), 'faceRegistered': true});
    _changed();
  }

  @override
  Stream<List<EmploymentHistory>> watchEmploymentHistory(String uid) => _watch(() => List.of(_history));

  // ------------------------------------------------------------------ presensi

  List<AttendanceEvent> get _sorted => [..._events]..sort((a, b) => a.time.compareTo(b.time));

  @override
  Stream<List<AttendanceEvent>> watchMyMonth(String companyId, String uid, String month) =>
      _watch(() => _sorted.where((e) => e.companyId == companyId && e.uid == uid && e.month == month).toList());

  @override
  Stream<List<AttendanceEvent>> watchMyDates(String companyId, String uid, List<String> dates) =>
      _watch(() => _sorted.where((e) => e.companyId == companyId && e.uid == uid && dates.contains(e.date)).toList());

  @override
  Future<void> saveEvent(AttendanceEvent e) async {
    if (_events.any((x) => x.id == e.id)) return;
    _events.add(e);
    _changed();
  }

  // ------------------------------------------------------------------ pengajuan

  List<LeaveRequest> get _reqs => [..._requests]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  void _replace(LeaveRequest r) {
    _requests = [for (final x in _requests) x.id == r.id ? r : x];
    _changed();
  }

  @override
  Stream<List<LeaveRequest>> watchMyRequests(String companyId, String uid) => _watch(() => _reqs.where((r) => r.uid == uid).toList());

  @override
  Stream<LeaveRequest?> watchRequest(String companyId, String id) => _watch(() {
        for (final r in _requests) {
          if (r.id == id) return r;
        }
        return null;
      });

  @override
  Future<LeaveRequest> submitRequest(String companyId, LeaveRequest draft, {Uint8List? photo}) async {
    final id = const Uuid().v4().replaceAll('-', '');
    final r = LeaveRequest.fromMap(id, {...draft.toMap(), 'hasPhoto': photo != null, 'createdAt': DateTime.now()});
    if (photo != null) _photos[id] = photo;
    _requests.add(r);
    _changed();
    return r;
  }

  @override
  Future<void> cancelRequest(String companyId, LeaveRequest r) async =>
      _replace(r.copyWith(status: RequestStatus.dibatalkan, reviewedAt: DateTime.now()));

  @override
  Future<Uint8List?> loadPhoto(String companyId, String requestId) async => _photos[requestId];

  // ------------------------------------------------------------------ atasan

  @override
  Stream<List<LeaveRequest>> watchApprovals(String companyId, String supervisorEid) =>
      _watch(() => settings.allMenus ? _reqs.where((r) => r.approverId == supervisorEid).toList() : const <LeaveRequest>[]);

  @override
  Stream<List<Employee>> watchTeam(String companyId, String supervisorEid) =>
      _watch(() => settings.allMenus && supervisorEid == Demo.eid ? Demo.team() : const <Employee>[]);

  @override
  Stream<List<AttendanceEvent>> watchEmployeeDates(String companyId, String employeeId, List<String> dates) =>
      _watch(() => _sorted.where((e) => e.companyId == companyId && e.employeeId == employeeId && dates.contains(e.date)).toList());

  @override
  Future<void> reviewRequest(String companyId, LeaveRequest r, bool approve, Person reviewer, {String? note}) async {
    _replace(r.copyWith(
      status: approve ? RequestStatus.disetujui : RequestStatus.ditolak,
      reviewedByName: reviewer.name,
      reviewedAt: DateTime.now(),
      reviewNote: note,
    ));
    if (approve && r.type == RequestType.darurat) await saveEvent(emergencyEvent(companyId, r));
  }

  // ------------------------------------------------------------------ kru mandor

  @override
  Stream<List<CrewWorker>> watchCrew(String uid) =>
      _watch(() => [..._crew]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));

  @override
  Future<void> saveCrewWorker(String uid, CrewWorker w) async {
    _crew = [..._crew.where((x) => x.id != w.id), w];
    _changed();
  }

  @override
  Stream<CrewDay?> watchCrewDay(String uid, String date) => _watch(() => _crewDays[date]);

  @override
  Stream<List<CrewDay>> watchCrewDays(String uid, String from, String to) => _watch(() => [
        for (final e in _crewDays.entries)
          if (e.key.compareTo(from) >= 0 && e.key.compareTo(to) <= 0) e.value,
      ]);

  @override
  Future<void> saveCrewDay(String uid, CrewDay d) async {
    _crewDays[d.date] = d;
    _changed();
  }
}
