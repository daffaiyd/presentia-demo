import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:uuid/uuid.dart';

import '../core/formatters.dart';
import '../models/attendance.dart';
import '../models/models.dart';
import '../services/face_store.dart';
import 'demo_repository.dart';
import 'demo_seed.dart';
import 'demo_settings.dart';
import 'repository.dart';

/// signedOut = layar Pengaturan demo (tidak ada sesi berjalan).
enum AppStage { loading, signedOut, needsFace, ready }

enum LocState { checking, serviceOff, denied, deniedForever, ok }

class AttendanceResult {
  final AttendanceEvent event;
  final bool offline;

  /// Menit lembur bila melebihi batas perusahaan (untuk ditawarkan sebagai pengajuan lembur).
  final int overtimeToOffer;
  AttendanceResult(this.event, this.offline, {this.overtimeToOffer = 0});
}

/// Aksi presensi berikutnya untuk tombol di Beranda.
class AttendanceAction {
  final AttendanceKind kind;
  final Project? project;
  const AttendanceAction(this.kind, this.project);

  String get label => switch (kind) {
        AttendanceKind.masuk => 'Absen Masuk',
        AttendanceKind.pindah => 'Pindah ke ${project?.name ?? 'lokasi lain'}',
        AttendanceKind.pulang => 'Absen Pulang',
      };
}

/// Sesi aplikasi demo. Semua data sesi ada di [DemoRepository] (memori) dan hilang saat [logout].
class Session extends ChangeNotifier {
  AppStage stage = AppStage.loading;
  DemoSettings settings = const DemoSettings();
  DemoRepository? _repo;
  Repository? get repo => _repo;
  Person? person;
  Company? company;
  Employee? employee;
  String deviceId = 'demo';

  List<Project> _projects = [];
  List<AttendanceEvent> _recent = [];
  List<LeaveRequest> myRequests = [];
  List<AttendanceEvent> pending = [];
  List<LeaveRequest> approvals = [];
  List<Employee> team = [];

  Position? position;
  LocState locState = LocState.checking;
  bool online = true;
  bool syncing = false;

  String _todayKey = Fmt.dateKey(DateTime.now());
  StreamSubscription? _empSub, _projSub, _recentSub, _reqSub, _apprSub, _teamSub, _posSub, _connSub;
  Timer? _clock;

  String get todayKey => _todayKey;
  String get cid => person?.employment?.companyId ?? '';
  EmploymentRef? get ref => person?.employment;
  bool get isSupervisor => team.isNotEmpty || approvals.isNotEmpty;

  /// Mandor yang mengelola kru harian. Di demo: bila "Aktifkan semua menu" dipilih.
  bool get isMandor => employee?.isMandor == true && employee!.isActive;

  /// Proyek untuk lembar kru hari ini: lokasi presensi yang sedang berjalan, lalu lokasi terdekat.
  Project? get crewProject {
    final current = projectById(currentShift?.currentVisit?.projectId);
    if (current != null) return current;
    final here = projectHere();
    if (here != null) return here;
    return myProjects.length == 1 ? myProjects.first : nearestProject();
  }

  int get pendingApprovals => approvals.where((r) => r.status == RequestStatus.menunggu).length;
  bool get attendanceRequired => employee?.policy != AttendancePolicy.none;

  // ---------- lokasi & proyek

  /// Proyek aktif yang ditugaskan, diletakkan relatif terhadap posisi ponsel sesuai pengaturan radius.
  List<Project> get myProjects {
    final e = employee;
    final pos = position;
    if (e == null || pos == null) return const [];
    return [
      for (final p in _projects)
        if (p.isActive && e.projectIds.contains(p.id)) Demo.place(p, pos.latitude, pos.longitude, settings),
    ];
  }

  Project? projectById(String? id) {
    for (final p in myProjects) {
      if (p.id == id) return p;
    }
    for (final p in _projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  double? distanceTo(Project p, [double? lat, double? lng]) {
    final la = lat ?? position?.latitude, ln = lng ?? position?.longitude;
    if (la == null || ln == null) return null;
    return Geolocator.distanceBetween(p.lat, p.lng, la, ln);
  }

  /// Proyek yang radiusnya mencakup posisi saat ini (yang terdekat bila lebih dari satu).
  Project? projectHere([double? lat, double? lng]) {
    Project? best;
    double bestD = double.infinity;
    for (final p in myProjects) {
      final d = distanceTo(p, lat, lng);
      if (d != null && d <= p.radius && d < bestD) {
        best = p;
        bestD = d;
      }
    }
    return best;
  }

  Project? nearestProject([double? lat, double? lng]) {
    Project? best;
    double bestD = double.infinity;
    for (final p in myProjects) {
      final d = distanceTo(p, lat, lng);
      if (d != null && d < bestD) {
        best = p;
        bestD = d;
      }
    }
    return best;
  }

  /// Proyek yang ditampilkan di Beranda: lokasi kunjungan berjalan, lokasi saat ini, atau yang terdekat.
  Project? get focusProject => projectById(currentShift?.currentVisit?.projectId) ?? projectHere() ?? nearestProject() ?? (myProjects.isEmpty ? null : myProjects.first);

  // ---------- presensi

  List<AttendanceEvent> get events {
    final ids = _recent.map((e) => e.id).toSet();
    return [..._recent, ...pending.where((e) => !ids.contains(e.id))];
  }

  Shift? get currentShift => openShift(events, DateTime.now());
  Shift? get todayShift => currentShift ?? shiftOn(events, _todayKey);

  LeaveRequest? get leaveToday {
    final now = DateTime.now();
    for (final r in myRequests) {
      if ((r.type == RequestType.izin || r.type == RequestType.sakit) && r.status == RequestStatus.disetujui && r.coversDay(now)) return r;
    }
    return null;
  }

  LeaveRequest? get pendingEmergencyToday {
    final now = DateTime.now();
    final open = currentShift != null;
    for (final r in myRequests) {
      if (r.type != RequestType.darurat || r.status != RequestStatus.menunggu) continue;
      if (!Fmt.sameDay(r.eventTime ?? r.createdAt, now)) continue;
      if ((r.attendanceKind == AttendanceKind.masuk) != open) return r;
    }
    return null;
  }

  bool isPendingOffline(String id) => pending.any((e) => e.id == id);

  /// Alasan tombol presensi tidak dapat dipakai saat ini (null = boleh).
  String? get blockReason {
    final e = employee;
    if (e == null) return 'Memuat data karyawan…';
    if (e.policy == AttendancePolicy.none) return 'Presensi tidak diwajibkan untuk Anda.';
    if (leaveToday != null) return 'Anda tercatat ${leaveToday!.title.toLowerCase()} hari ini.';
    final shift = currentShift;
    if (shift == null && todayShift != null && !todayShift!.isOpen) return 'Presensi hari ini sudah lengkap.';
    if (pendingEmergencyToday != null) return 'Absen Darurat Anda sedang ditinjau atasan.';
    if (locState != LocState.ok) return 'Aktifkan izin lokasi untuk melakukan presensi.';
    if (position == null) return 'Sedang mencari lokasi Anda…';
    if (e.policy == AttendancePolicy.onsite && myProjects.isEmpty) return 'Anda belum ditugaskan ke proyek mana pun. Hubungi admin.';
    if (e.policy == AttendancePolicy.onsite && projectHere() == null) return 'Anda di luar radius lokasi kerja. Gunakan Absen Darurat bila ada kendala.';
    return null;
  }

  /// Aksi utama berikutnya (null bila presensi tidak bisa dilakukan sekarang).
  AttendanceAction? get nextAction {
    if (blockReason != null) return null;
    final here = projectHere();
    final shift = currentShift;
    if (shift == null) return AttendanceAction(AttendanceKind.masuk, here ?? nearestProject());
    final current = shift.currentVisit?.projectId;
    if (here != null && here.id != current) return AttendanceAction(AttendanceKind.pindah, here);
    return AttendanceAction(AttendanceKind.pulang, projectById(current) ?? here);
  }

  /// Aksi kedua (pulang) saat aksi utama adalah pindah lokasi.
  AttendanceAction? get secondaryAction {
    final a = nextAction;
    if (a == null || a.kind != AttendanceKind.pindah) return null;
    return AttendanceAction(AttendanceKind.pulang, a.project);
  }

  /// Jenis presensi untuk Absen Darurat (di luar radius).
  AttendanceKind get emergencyKind => currentShift == null ? AttendanceKind.masuk : AttendanceKind.pulang;

  // ---------- siklus hidup

  Future<void> start() async {
    settings = await DemoSettings.load();
    _setStage(AppStage.signedOut);
  }

  /// Memulai sesi demo baru dengan pengaturan [s].
  Future<void> begin(DemoSettings s) async {
    settings = s;
    await s.save();
    _setStage(AppStage.loading);
    final r = DemoRepository(s);
    _repo = r;
    person = Demo.person;
    company = await r.getCompany(Demo.companyId);
    employee = await r.getEmployee(person!.employment!);
    _projects = Demo.projects;
    pending = [];
    await _resolve();
  }

  /// Mengubah ambang skor wajah (dari Pengaturan demo atau uji wajah) dan menyimpannya.
  Future<void> setThreshold(double v) async {
    settings = settings.copyWith(threshold: v);
    notifyListeners();
    await settings.save();
  }

  /// Wajah wajib direkam dulu bila "Lewati perekaman wajah" tidak dipilih.
  Future<void> _resolve() async {
    _stopStreams();
    if (!settings.skipFace && !await FaceStore.has(person!.uid)) {
      return _setStage(AppStage.needsFace);
    }
    _setStage(AppStage.ready);
    _startStreams();
  }

  Future<void> completeFaceEnrollment(List<List<double>> vectors) async {
    await FaceStore.save(person!.uid, vectors);
    await _repo!.markFaceRegistered(ref!);
    employee = await _repo!.getEmployee(ref!);
    await _resolve();
  }

  /// Mengakhiri sesi: semua data sesi (termasuk wajah) dibuang, kembali ke Pengaturan demo.
  Future<void> logout() async {
    _stopStreams();
    _repo?.dispose();
    _repo = null;
    FaceStore.clear();
    person = null;
    employee = null;
    company = null;
    _projects = [];
    _recent = [];
    myRequests = [];
    pending = [];
    approvals = [];
    team = [];
    _setStage(AppStage.signedOut);
  }

  void _setStage(AppStage s) {
    stage = s;
    notifyListeners();
  }

  // ---------- data langsung

  void _startStreams() {
    final p = person!;
    final r = _repo!;
    final ref = p.employment!;
    _stopStreams();
    _empSub = r.watchEmployee(ref).listen((e) {
      employee = e;
      notifyListeners();
    }, onError: (e) => debugPrint('employee stream: $e'));
    _projSub = r.watchProjects(ref.companyId).listen((list) {
      _projects = list;
      notifyListeners();
    });
    _subscribeRecent();
    _reqSub = r.watchMyRequests(ref.companyId, p.uid).listen((list) {
      myRequests = list;
      notifyListeners();
    });
    _apprSub = r.watchApprovals(ref.companyId, ref.employeeId).listen((list) {
      approvals = list;
      notifyListeners();
    });
    _teamSub = r.watchTeam(ref.companyId, ref.employeeId).listen((list) {
      team = list;
      notifyListeners();
    });
    _startLocation();
    _startConnectivity();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      final k = Fmt.dateKey(DateTime.now());
      if (k != _todayKey) {
        _todayKey = k;
        _subscribeRecent();
      }
      notifyListeners();
    });
  }

  /// Kejadian kemarin dan hari ini (cukup untuk shift malam yang melewati tengah malam).
  List<String> get recentDates => [Fmt.dateKey(DateTime.now().subtract(const Duration(days: 1))), _todayKey];

  void _subscribeRecent() {
    _recentSub?.cancel();
    _recentSub = _repo!.watchMyDates(cid, person!.uid, recentDates).listen((list) {
      _recent = list;
      notifyListeners();
    });
  }

  void _stopStreams() {
    for (final s in [_empSub, _projSub, _recentSub, _reqSub, _apprSub, _teamSub, _posSub, _connSub]) {
      s?.cancel();
    }
    _empSub = _projSub = _recentSub = _reqSub = _apprSub = _teamSub = _posSub = _connSub = null;
    _clock?.cancel();
    _clock = null;
  }

  @override
  void dispose() {
    _stopStreams();
    super.dispose();
  }

  // ---------- lokasi

  Future<LocState> _ensurePermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocState.serviceOff;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.deniedForever) return LocState.deniedForever;
    if (perm == LocationPermission.denied) return LocState.denied;
    return LocState.ok;
  }

  Future<void> _startLocation() async {
    locState = await _ensurePermission();
    notifyListeners();
    if (locState != LocState.ok) return;
    _posSub?.cancel();
    _posSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 3),
    ).listen((p) {
      position = p;
      notifyListeners();
    }, onError: (e) => debugPrint('position stream: $e'));
    try {
      position ??= await Geolocator.getLastKnownPosition();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> retryLocation() => _startLocation();

  Future<void> openLocationSettings() async {
    if (locState == LocState.serviceOff) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }

  void onResume() {
    if (stage == AppStage.ready && locState != LocState.ok) _startLocation();
  }

  /// Posisi terbaru yang akurat untuk pencatatan kehadiran.
  Future<Position?> freshPosition() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.best, timeLimit: Duration(seconds: 15)),
      );
      position = p;
      notifyListeners();
      return p;
    } catch (_) {
      return position;
    }
  }

  // ---------- koneksi & presensi offline (antrean di memori, dikirim ke data sesi saat online lagi)

  Future<void> _startConnectivity() async {
    final c = Connectivity();
    try {
      final initial = await c.checkConnectivity();
      online = initial.any((r) => r != ConnectivityResult.none);
    } catch (_) {}
    notifyListeners();
    _connSub?.cancel();
    _connSub = c.onConnectivityChanged.listen((results) {
      final was = online;
      online = results.any((r) => r != ConnectivityResult.none);
      notifyListeners();
      if (!was && online) syncOffline();
    });
    if (online && pending.isNotEmpty) syncOffline();
  }

  /// Mencatat presensi (masuk / pindah / pulang) setelah wajah terverifikasi.
  Future<AttendanceResult> recordAttendance(AttendanceKind kind, Project? project, Position pos) async {
    final e = employee!;
    final now = DateTime.now();
    final shift = currentShift;
    final date = kind == AttendanceKind.masuk || shift == null ? shiftDateFor(now, e) : shift.date;
    final dist = project == null ? null : distanceTo(project, pos.latitude, pos.longitude);
    var late = 0, early = 0, overtime = 0;
    if (kind == AttendanceKind.masuk && e.worksOn(Fmt.parseDateKey(date))) late = lateMinutesFor(now, e.scheduleStart);
    if (kind == AttendanceKind.pulang) (early, overtime) = earlyAndOvertime(now, date, e);
    final ev = AttendanceEvent(
      id: const Uuid().v4().replaceAll('-', ''),
      companyId: cid,
      employeeId: e.id,
      uid: person!.uid,
      date: date,
      kind: kind,
      projectId: project?.id,
      projectName: project?.name ?? '',
      time: now,
      lat: pos.latitude,
      lng: pos.longitude,
      accuracy: pos.accuracy,
      distance: dist,
      inRadius: project != null && dist != null && dist <= project.radius,
      deviceId: deviceId,
      lateMinutes: late,
      earlyMinutes: early,
      overtimeMinutes: overtime,
    );
    final threshold = company?.overtimeThreshold ?? 30;
    final offer = overtime > threshold ? overtime : 0;
    if (online) {
      await _repo!.saveEvent(ev);
      return AttendanceResult(ev, false, overtimeToOffer: offer);
    }
    final rec = ev.withSource('offline');
    pending = [...pending, rec];
    notifyListeners();
    return AttendanceResult(rec, true, overtimeToOffer: offer);
  }

  /// Memindahkan presensi offline ke data sesi. Mengembalikan jumlah yang berhasil.
  Future<int> syncOffline() async {
    if (person == null || syncing || pending.isEmpty || _repo == null) return 0;
    syncing = true;
    notifyListeners();
    var done = 0;
    for (final ev in List<AttendanceEvent>.from(pending)) {
      await _repo!.saveEvent(ev);
      pending = pending.where((x) => x.id != ev.id).toList();
      done++;
    }
    syncing = false;
    notifyListeners();
    return done;
  }

  // ---------- pengajuan

  /// Draf pengajuan dengan data karyawan dan atasan saat ini.
  LeaveRequest draft({
    required RequestType type,
    String? category,
    Project? project,
    DateTime? startDate,
    DateTime? endDate,
    required String reason,
    String? photoName,
  }) {
    final e = employee!;
    final p = project ?? focusProject;
    return LeaveRequest(
      id: '',
      type: type,
      category: category,
      employeeId: e.id,
      uid: person!.uid,
      employeeName: e.name,
      employeeNo: e.employeeNo,
      position: e.position,
      approverId: e.supervisorId,
      approverName: e.supervisorName,
      projectId: p?.id,
      projectName: p?.name ?? '',
      startDate: startDate,
      endDate: endDate,
      reason: reason,
      photoName: photoName,
      status: RequestStatus.menunggu,
      createdAt: DateTime.now(),
    );
  }

  Future<LeaveRequest> submitRequest(LeaveRequest draft, {Uint8List? photo}) => _repo!.submitRequest(cid, draft, photo: photo);

  /// Absen darurat: di luar radius, ditinjau atasan. Jam pengajuan dipakai sebagai jam presensi bila disetujui.
  Future<LeaveRequest> submitEmergency(AttendanceKind kind, String reason, Position pos) async {
    final e = employee!;
    final now = DateTime.now();
    final shift = currentShift;
    final date = kind == AttendanceKind.masuk || shift == null ? shiftDateFor(now, e) : shift.date;
    final p = kind == AttendanceKind.masuk ? nearestProject(pos.latitude, pos.longitude) : (projectById(shift?.currentVisit?.projectId) ?? nearestProject(pos.latitude, pos.longitude));
    var late = 0, early = 0, overtime = 0;
    if (kind == AttendanceKind.masuk && e.worksOn(Fmt.parseDateKey(date))) late = lateMinutesFor(now, e.scheduleStart);
    if (kind == AttendanceKind.pulang) (early, overtime) = earlyAndOvertime(now, date, e);
    final base = draft(type: RequestType.darurat, project: p, reason: reason);
    final m = {
      ...base.toMap(),
      'attendanceKind': kind.name,
      'eventTime': now,
      'eventDate': date,
      'lat': pos.latitude,
      'lng': pos.longitude,
      'accuracy': pos.accuracy,
      'distance': p == null ? null : distanceTo(p, pos.latitude, pos.longitude),
      'radius': p?.radius,
      'projectLat': p?.lat,
      'projectLng': p?.lng,
      'lateMinutes': late,
      'earlyMinutes': early,
      'overtimeMinutes': overtime,
    };
    return submitRequest(LeaveRequest.fromMap('', m));
  }

  /// Pengajuan lembur setelah absen pulang.
  Future<LeaveRequest> submitOvertime(AttendanceEvent pulang, String reason) {
    final e = employee!;
    final base = draft(type: RequestType.lembur, project: projectById(pulang.projectId), reason: reason);
    return submitRequest(LeaveRequest.fromMap('', {
      ...base.toMap(),
      'date': pulang.date,
      'overtimeMinutes': pulang.overtimeMinutes,
      'scheduleEnd': e.scheduleEnd,
      'checkoutTime': pulang.time,
    }));
  }

  Future<void> cancelRequest(LeaveRequest r) => _repo!.cancelRequest(cid, r);

  Future<void> reviewRequest(LeaveRequest r, bool approve, {String? note}) => _repo!.reviewRequest(cid, r, approve, person!, note: note);
}
