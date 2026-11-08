import 'dart:typed_data';

import '../models/crew.dart';
import '../models/models.dart';

class AuthFailure implements Exception {
  final String message;
  AuthFailure(this.message);
  @override
  String toString() => message;
}

/// Kontrak akses data. Aplikasi demo hanya punya satu implementasi: [DemoRepository],
/// yang menyimpan semuanya di memori selama satu sesi.
abstract class Repository {
  Stream<Employee?> watchEmployee(EmploymentRef ref);
  Future<Employee?> getEmployee(EmploymentRef ref);
  Future<Company?> getCompany(String companyId);
  Stream<List<Project>> watchProjects(String companyId);
  Future<void> markFaceRegistered(EmploymentRef ref);
  Stream<List<EmploymentHistory>> watchEmploymentHistory(String uid);

  // ---------- presensi
  /// Kejadian milik akun ini pada bulan 'yyyy-MM' di perusahaan tertentu.
  Stream<List<AttendanceEvent>> watchMyMonth(String companyId, String uid, String month);

  /// Kejadian milik akun ini pada tanggal-tanggal tertentu (untuk shift berjalan).
  Stream<List<AttendanceEvent>> watchMyDates(String companyId, String uid, List<String> dates);

  /// Menyimpan kejadian dengan ID-nya. Aman dikirim ulang.
  Future<void> saveEvent(AttendanceEvent e);

  // ---------- pengajuan
  Stream<List<LeaveRequest>> watchMyRequests(String companyId, String uid);
  Stream<LeaveRequest?> watchRequest(String companyId, String id);
  Future<LeaveRequest> submitRequest(String companyId, LeaveRequest draft, {Uint8List? photo});
  Future<void> cancelRequest(String companyId, LeaveRequest r);
  Future<Uint8List?> loadPhoto(String companyId, String requestId);

  // ---------- atasan
  Stream<List<LeaveRequest>> watchApprovals(String companyId, String supervisorEid);
  Stream<List<Employee>> watchTeam(String companyId, String supervisorEid);
  Stream<List<AttendanceEvent>> watchEmployeeDates(String companyId, String employeeId, List<String> dates);
  Future<void> reviewRequest(String companyId, LeaveRequest r, bool approve, Person reviewer, {String? note});

  // ---------- kru mandor (catatan pribadi mandor)
  Stream<List<CrewWorker>> watchCrew(String uid);
  Future<void> saveCrewWorker(String uid, CrewWorker w);
  Stream<CrewDay?> watchCrewDay(String uid, String date);
  Stream<List<CrewDay>> watchCrewDays(String uid, String from, String to);
  Future<void> saveCrewDay(String uid, CrewDay d);
}
