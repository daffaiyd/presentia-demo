import '../core/formatters.dart';

DateTime? toDate(dynamic v) {
  if (v == null) return null;
  if (v is DateTime) return v;
  if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
  if (v is String) return DateTime.tryParse(v);
  return null;
}

double toDouble(dynamic v, [double fallback = 0]) {
  if (v == null) return fallback;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? fallback;
}

int toInt(dynamic v, [int fallback = 0]) {
  if (v == null) return fallback;
  if (v is num) return v.toInt();
  return int.tryParse(v.toString()) ?? fallback;
}

String? toStr(dynamic v) => v?.toString();

/// Mengubah DateTime di dalam map menjadi bentuk yang sesuai tujuan penyimpanan.
dynamic encodeDates(dynamic v, dynamic Function(DateTime) enc) {
  if (v is DateTime) return enc(v);
  if (v is Map) return v.map<String, dynamic>((k, val) => MapEntry(k.toString(), encodeDates(val, enc)));
  if (v is List) return v.map((e) => encodeDates(e, enc)).toList();
  return v;
}

// ------------------------------------------------------------------ akun & kepegawaian

/// Akun seseorang (users/{uid}). Tidak terikat permanen pada perusahaan mana pun.
class Person {
  final String uid;
  final String name;
  final String email;
  final EmploymentRef? employment;

  const Person({required this.uid, required this.name, required this.email, this.employment});

  factory Person.fromMap(String uid, Map<String, dynamic> m) => Person(
        uid: uid,
        name: (m['name'] ?? '').toString(),
        email: (m['email'] ?? '').toString(),
        employment: m['employment'] is Map ? EmploymentRef.fromMap(m['employment'] as Map) : null,
      );

  Map<String, dynamic> toMap() => {'name': name, 'email': email, 'employment': employment?.toMap()};

  Person copyWith({String? name, EmploymentRef? employment, bool clearEmployment = false}) => Person(
        uid: uid,
        name: name ?? this.name,
        email: email,
        employment: clearEmployment ? null : (employment ?? this.employment),
      );
}

/// Penunjuk kepegawaian aktif di dokumen akun.
class EmploymentRef {
  final String companyId;
  final String employeeId;
  final String companyName;
  const EmploymentRef({required this.companyId, required this.employeeId, required this.companyName});

  factory EmploymentRef.fromMap(Map m) => EmploymentRef(
        companyId: (m['companyId'] ?? '').toString(),
        employeeId: (m['employeeId'] ?? '').toString(),
        companyName: (m['companyName'] ?? '').toString(),
      );

  Map<String, dynamic> toMap() => {'companyId': companyId, 'employeeId': employeeId, 'companyName': companyName};
}

/// Riwayat kepegawaian seseorang (users/{uid}/employments).
class EmploymentHistory {
  final String companyId;
  final String companyName;
  final String employeeId;
  final String employeeNo;
  final String position;
  final DateTime? linkedAt;
  final DateTime? endedAt;

  const EmploymentHistory({
    required this.companyId,
    required this.companyName,
    required this.employeeId,
    required this.employeeNo,
    required this.position,
    this.linkedAt,
    this.endedAt,
  });

  factory EmploymentHistory.fromMap(Map m) => EmploymentHistory(
        companyId: (m['companyId'] ?? '').toString(),
        companyName: (m['companyName'] ?? '').toString(),
        employeeId: (m['employeeId'] ?? '').toString(),
        employeeNo: (m['employeeNo'] ?? '').toString(),
        position: (m['position'] ?? '').toString(),
        linkedAt: toDate(m['linkedAt']),
        endedAt: toDate(m['endedAt']),
      );
}

class Company {
  final String id;
  final String name;
  final String address;
  final int overtimeThreshold;

  const Company({required this.id, required this.name, this.address = '', this.overtimeThreshold = 30});

  factory Company.fromMap(String id, Map<String, dynamic> m) => Company(
        id: id,
        name: (m['name'] ?? '').toString(),
        address: (m['address'] ?? '').toString(),
        overtimeThreshold: toInt(m['overtimeThreshold'], 30),
      );
}

/// Kebijakan presensi karyawan.
enum AttendancePolicy { onsite, flexible, none }

extension AttendancePolicyX on AttendancePolicy {
  String get label => switch (this) {
        AttendancePolicy.onsite => 'Di lokasi',
        AttendancePolicy.flexible => 'Fleksibel',
        AttendancePolicy.none => 'Tidak wajib presensi',
      };
}

/// Data karyawan milik perusahaan (companies/{cid}/employees/{eid}).
class Employee {
  final String id;
  final String companyId;
  final String employeeNo;
  final String name;
  final String phone;
  final String email;
  final String position;
  final String? supervisorId;
  final String? supervisorName;
  final List<String> projectIds;
  final AttendancePolicy policy;
  final String scheduleStart;
  final String scheduleEnd;
  final List<int> workDays;
  final String status;
  final String? uid;
  final String? deviceId;
  final bool faceRegistered;

  /// Mandor yang mengelola kru harian (tukang, kenek, laden). Diatur admin di panel.
  final bool isMandor;

  const Employee({
    required this.id,
    required this.companyId,
    required this.employeeNo,
    required this.name,
    required this.phone,
    required this.email,
    required this.position,
    this.supervisorId,
    this.supervisorName,
    required this.projectIds,
    required this.policy,
    required this.scheduleStart,
    required this.scheduleEnd,
    required this.workDays,
    required this.status,
    this.uid,
    this.deviceId,
    this.faceRegistered = false,
    this.isMandor = false,
  });

  bool get isActive => status == 'aktif';
  bool get isOvernight => Fmt.minutesOf(scheduleEnd) < Fmt.minutesOf(scheduleStart);
  bool worksOn(DateTime d) => workDays.contains(d.weekday);

  factory Employee.fromMap(String id, String companyId, Map<String, dynamic> m) {
    final p = (m['policy'] ?? 'onsite').toString();
    return Employee(
      id: id,
      companyId: companyId,
      employeeNo: (m['employeeNo'] ?? '').toString(),
      name: (m['name'] ?? '').toString(),
      phone: (m['phone'] ?? '').toString(),
      email: (m['email'] ?? '').toString(),
      position: (m['position'] ?? '').toString(),
      supervisorId: toStr(m['supervisorId']),
      supervisorName: toStr(m['supervisorName']),
      projectIds: (m['projectIds'] as List? ?? const []).map((e) => e.toString()).toList(),
      policy: p == 'flexible' ? AttendancePolicy.flexible : (p == 'none' ? AttendancePolicy.none : AttendancePolicy.onsite),
      scheduleStart: (m['scheduleStart'] ?? '07:30').toString(),
      scheduleEnd: (m['scheduleEnd'] ?? '17:00').toString(),
      workDays: (m['workDays'] as List? ?? const [1, 2, 3, 4, 5, 6]).map((e) => toInt(e)).toList(),
      status: (m['status'] ?? 'aktif').toString(),
      uid: toStr(m['uid']),
      deviceId: toStr(m['deviceId']),
      faceRegistered: m['faceRegistered'] == true,
      isMandor: m['isMandor'] == true,
    );
  }

  Map<String, dynamic> toMap() => {
        'employeeNo': employeeNo,
        'name': name,
        'phone': phone,
        'email': email,
        'position': position,
        'supervisorId': supervisorId,
        'supervisorName': supervisorName,
        'projectIds': projectIds,
        'policy': policy.name,
        'scheduleStart': scheduleStart,
        'scheduleEnd': scheduleEnd,
        'workDays': workDays,
        'status': status,
        'uid': uid,
        'deviceId': deviceId,
        'faceRegistered': faceRegistered,
        'isMandor': isMandor,
      };
}

class Project {
  final String id;
  final String name;
  final String type; // proyek | kantor
  final String clientName;
  final String address;
  final double lat;
  final double lng;
  final int radius;
  final String status; // aktif | selesai

  const Project({
    required this.id,
    required this.name,
    this.type = 'proyek',
    this.clientName = '',
    required this.address,
    required this.lat,
    required this.lng,
    required this.radius,
    this.status = 'aktif',
  });

  bool get isOffice => type == 'kantor';
  bool get isActive => status == 'aktif';

  factory Project.fromMap(String id, Map<String, dynamic> m) => Project(
        id: id,
        name: (m['name'] ?? '').toString(),
        type: (m['type'] ?? 'proyek').toString(),
        clientName: (m['clientName'] ?? '').toString(),
        address: (m['address'] ?? '').toString(),
        lat: toDouble(m['lat']),
        lng: toDouble(m['lng']),
        radius: toInt(m['radius'], 100),
        status: (m['status'] ?? 'aktif').toString(),
      );

  Map<String, dynamic> toMap() => {
        'name': name,
        'type': type,
        'clientName': clientName,
        'address': address,
        'lat': lat,
        'lng': lng,
        'radius': radius,
        'status': status,
      };

  Project copyWith({double? lat, double? lng, int? radius}) => Project(
        id: id,
        name: name,
        type: type,
        clientName: clientName,
        address: address,
        lat: lat ?? this.lat,
        lng: lng ?? this.lng,
        radius: radius ?? this.radius,
        status: status,
      );
}

// ------------------------------------------------------------------ presensi

/// masuk = awal shift, pindah = keluar dari lokasi lama sekaligus masuk lokasi baru, pulang = akhir shift.
enum AttendanceKind { masuk, pindah, pulang }

extension AttendanceKindX on AttendanceKind {
  String get label => switch (this) {
        AttendanceKind.masuk => 'Absen Masuk',
        AttendanceKind.pindah => 'Pindah Lokasi',
        AttendanceKind.pulang => 'Absen Pulang',
      };
  String get short => switch (this) {
        AttendanceKind.masuk => 'Masuk',
        AttendanceKind.pindah => 'Pindah',
        AttendanceKind.pulang => 'Pulang',
      };
}

AttendanceKind kindFrom(dynamic v) => switch (v?.toString()) {
      'pulang' => AttendanceKind.pulang,
      'pindah' => AttendanceKind.pindah,
      _ => AttendanceKind.masuk,
    };

/// Satu kejadian presensi (companies/{cid}/attendance/{id}). Tidak pernah diubah setelah dibuat.
class AttendanceEvent {
  final String id;
  final String companyId;
  final String employeeId;
  final String uid;
  final String date; // yyyy-MM-dd, tanggal awal shift
  final AttendanceKind kind;
  final String? projectId;
  final String projectName;
  final DateTime time;
  final double lat;
  final double lng;
  final double accuracy;
  final double? distance;
  final bool inRadius;

  /// normal | offline | darurat | manual
  final String source;
  final String deviceId;
  final String? requestId;
  final int lateMinutes;
  final int earlyMinutes;
  final int overtimeMinutes;

  const AttendanceEvent({
    required this.id,
    required this.companyId,
    required this.employeeId,
    required this.uid,
    required this.date,
    required this.kind,
    this.projectId,
    this.projectName = '',
    required this.time,
    required this.lat,
    required this.lng,
    this.accuracy = 0,
    this.distance,
    this.inRadius = true,
    this.source = 'normal',
    this.deviceId = '',
    this.requestId,
    this.lateMinutes = 0,
    this.earlyMinutes = 0,
    this.overtimeMinutes = 0,
  });

  String get month => date.substring(0, 7);

  factory AttendanceEvent.fromMap(String id, Map m, {String companyId = ''}) => AttendanceEvent(
        id: id,
        companyId: (m['companyId'] ?? companyId).toString(),
        employeeId: (m['employeeId'] ?? '').toString(),
        uid: (m['uid'] ?? '').toString(),
        date: (m['date'] ?? '').toString(),
        kind: kindFrom(m['kind']),
        projectId: toStr(m['projectId']),
        projectName: (m['projectName'] ?? '').toString(),
        time: toDate(m['time']) ?? DateTime.now(),
        lat: toDouble(m['lat']),
        lng: toDouble(m['lng']),
        accuracy: toDouble(m['accuracy']),
        distance: m['distance'] == null ? null : toDouble(m['distance']),
        inRadius: m['inRadius'] != false,
        source: (m['source'] ?? 'normal').toString(),
        deviceId: (m['deviceId'] ?? '').toString(),
        requestId: toStr(m['requestId']),
        lateMinutes: toInt(m['lateMinutes']),
        earlyMinutes: toInt(m['earlyMinutes']),
        overtimeMinutes: toInt(m['overtimeMinutes']),
      );

  /// Bentuk dokumen Firestore (tanpa companyId; serverTime diisi repository).
  Map<String, dynamic> toMap() => {
        'employeeId': employeeId,
        'uid': uid,
        'date': date,
        'month': month,
        'kind': kind.name,
        'projectId': projectId,
        'projectName': projectName,
        'time': time,
        'lat': lat,
        'lng': lng,
        'accuracy': accuracy,
        'distance': distance,
        'inRadius': inRadius,
        'source': source,
        'deviceId': deviceId,
        'requestId': requestId,
        'lateMinutes': lateMinutes,
        'earlyMinutes': earlyMinutes,
        'overtimeMinutes': overtimeMinutes,
      };

  /// Untuk antrean offline di perangkat (JSON).
  Map<String, dynamic> toJson() =>
      encodeDates({...toMap(), 'id': id, 'companyId': companyId}, (d) => d.millisecondsSinceEpoch) as Map<String, dynamic>;

  factory AttendanceEvent.fromJson(Map m) => AttendanceEvent.fromMap(m['id'].toString(), m);

  AttendanceEvent withSource(String s) => AttendanceEvent.fromMap(id, {...toMap(), 'source': s, 'companyId': companyId});
}

// ------------------------------------------------------------------ pengajuan

enum RequestType { izin, sakit, darurat, lembur }

enum RequestStatus { menunggu, disetujui, ditolak, dibatalkan }

extension RequestStatusX on RequestStatus {
  String get label => switch (this) {
        RequestStatus.menunggu => 'Menunggu',
        RequestStatus.disetujui => 'Disetujui',
        RequestStatus.ditolak => 'Ditolak',
        RequestStatus.dibatalkan => 'Dibatalkan',
      };
}

extension RequestTypeX on RequestType {
  String get label => switch (this) {
        RequestType.izin => 'Izin',
        RequestType.sakit => 'Sakit',
        RequestType.darurat => 'Absen Darurat',
        RequestType.lembur => 'Lembur',
      };
}

/// Pengajuan izin, sakit, absen darurat atau lembur (companies/{cid}/requests/{id}).
class LeaveRequest {
  final String id;
  final RequestType type;

  /// Untuk izin: keluarga | tugas_luar | lainnya
  final String? category;
  final String employeeId;
  final String uid;
  final String employeeName;
  final String employeeNo;
  final String position;
  final String? approverId;
  final String? approverName;
  final String? projectId;
  final String projectName;
  final DateTime? startDate;
  final DateTime? endDate;
  final String reason;
  final bool hasPhoto;
  final String? photoName;
  final RequestStatus status;
  final DateTime createdAt;
  final String? reviewedByName;
  final DateTime? reviewedAt;
  final String? reviewNote;

  // Absen darurat
  final AttendanceKind? attendanceKind;
  final DateTime? eventTime;
  final String? eventDate;
  final double? lat;
  final double? lng;
  final double? accuracy;
  final double? distance;
  final int? radius;
  final double? projectLat;
  final double? projectLng;
  final int lateMinutes;
  final int earlyMinutes;

  // Lembur
  final String? date;
  final int overtimeMinutes;
  final String? scheduleEnd;
  final DateTime? checkoutTime;

  const LeaveRequest({
    required this.id,
    required this.type,
    this.category,
    required this.employeeId,
    required this.uid,
    required this.employeeName,
    this.employeeNo = '',
    required this.position,
    this.approverId,
    this.approverName,
    this.projectId,
    this.projectName = '',
    this.startDate,
    this.endDate,
    required this.reason,
    this.hasPhoto = false,
    this.photoName,
    required this.status,
    required this.createdAt,
    this.reviewedByName,
    this.reviewedAt,
    this.reviewNote,
    this.attendanceKind,
    this.eventTime,
    this.eventDate,
    this.lat,
    this.lng,
    this.accuracy,
    this.distance,
    this.radius,
    this.projectLat,
    this.projectLng,
    this.lateMinutes = 0,
    this.earlyMinutes = 0,
    this.date,
    this.overtimeMinutes = 0,
    this.scheduleEnd,
    this.checkoutTime,
  });

  int get days {
    if (startDate == null || endDate == null) return 1;
    return Fmt.dayOnly(endDate!).difference(Fmt.dayOnly(startDate!)).inDays + 1;
  }

  String get categoryLabel => switch (category) { 'keluarga' => 'Keluarga', 'tugas_luar' => 'Tugas Luar', 'lainnya' => 'Lainnya', _ => '' };

  /// "Izin keluarga", "Sakit", "Absen Darurat", "Lembur"
  String get title => switch (type) {
        RequestType.izin => switch (category) { 'tugas_luar' => 'Tugas luar', 'lainnya' => 'Izin', _ => 'Izin keluarga' },
        RequestType.sakit => 'Sakit',
        RequestType.darurat => 'Absen Darurat',
        RequestType.lembur => 'Lembur',
      };

  bool get toAdmin => approverId == null;
  String get reviewerLabel => approverName ?? 'Admin perusahaan';

  /// Tanggal acuan untuk pengelompokan riwayat.
  DateTime get refDate => switch (type) {
        RequestType.darurat => eventTime ?? createdAt,
        RequestType.lembur => date == null ? createdAt : Fmt.parseDateKey(date!),
        _ => startDate ?? createdAt,
      };

  bool coversDay(DateTime d) {
    if (startDate == null || endDate == null) return false;
    final x = Fmt.dayOnly(d);
    return !x.isBefore(Fmt.dayOnly(startDate!)) && !x.isAfter(Fmt.dayOnly(endDate!));
  }

  static RequestType _type(dynamic v) => switch (v?.toString()) {
        'sakit' => RequestType.sakit,
        'darurat' => RequestType.darurat,
        'lembur' => RequestType.lembur,
        _ => RequestType.izin,
      };

  static RequestStatus _status(dynamic v) => switch (v?.toString()) {
        'disetujui' => RequestStatus.disetujui,
        'ditolak' => RequestStatus.ditolak,
        'dibatalkan' => RequestStatus.dibatalkan,
        _ => RequestStatus.menunggu,
      };

  static DateTime? _day(dynamic v) => v is String && v.length == 10 ? Fmt.parseDateKey(v) : toDate(v);

  factory LeaveRequest.fromMap(String id, Map m) => LeaveRequest(
        id: id,
        type: _type(m['type']),
        category: toStr(m['category']),
        employeeId: (m['employeeId'] ?? '').toString(),
        uid: (m['uid'] ?? '').toString(),
        employeeName: (m['employeeName'] ?? '').toString(),
        employeeNo: (m['employeeNo'] ?? '').toString(),
        position: (m['position'] ?? '').toString(),
        approverId: toStr(m['approverId']),
        approverName: toStr(m['approverName']),
        projectId: toStr(m['projectId']),
        projectName: (m['projectName'] ?? '').toString(),
        startDate: _day(m['startDate']),
        endDate: _day(m['endDate']),
        reason: (m['reason'] ?? '').toString(),
        hasPhoto: m['hasPhoto'] == true,
        photoName: toStr(m['photoName']),
        status: _status(m['status']),
        createdAt: toDate(m['createdAt']) ?? DateTime.now(),
        reviewedByName: toStr(m['reviewedByName']),
        reviewedAt: toDate(m['reviewedAt']),
        reviewNote: toStr(m['reviewNote']),
        attendanceKind: m['attendanceKind'] == null ? null : kindFrom(m['attendanceKind']),
        eventTime: toDate(m['eventTime']),
        eventDate: toStr(m['eventDate']),
        lat: m['lat'] == null ? null : toDouble(m['lat']),
        lng: m['lng'] == null ? null : toDouble(m['lng']),
        accuracy: m['accuracy'] == null ? null : toDouble(m['accuracy']),
        distance: m['distance'] == null ? null : toDouble(m['distance']),
        radius: m['radius'] == null ? null : toInt(m['radius']),
        projectLat: m['projectLat'] == null ? null : toDouble(m['projectLat']),
        projectLng: m['projectLng'] == null ? null : toDouble(m['projectLng']),
        lateMinutes: toInt(m['lateMinutes']),
        earlyMinutes: toInt(m['earlyMinutes']),
        date: toStr(m['date']),
        overtimeMinutes: toInt(m['overtimeMinutes']),
        scheduleEnd: toStr(m['scheduleEnd']),
        checkoutTime: toDate(m['checkoutTime']),
      );

  /// Bentuk dokumen. Tanggal izin/sakit disimpan sebagai kunci yyyy-MM-dd agar tidak bergeser zona waktu.
  Map<String, dynamic> toMap() => {
        'type': type.name,
        'category': category,
        'employeeId': employeeId,
        'uid': uid,
        'employeeName': employeeName,
        'employeeNo': employeeNo,
        'position': position,
        'approverId': approverId,
        'approverName': approverName,
        'projectId': projectId,
        'projectName': projectName,
        'startDate': startDate == null ? null : Fmt.dateKey(startDate!),
        'endDate': endDate == null ? null : Fmt.dateKey(endDate!),
        'reason': reason,
        'hasPhoto': hasPhoto,
        'photoName': photoName,
        'status': status.name,
        'createdAt': createdAt,
        'reviewedBy': null,
        'reviewedByName': reviewedByName,
        'reviewedAt': reviewedAt,
        'reviewNote': reviewNote,
        if (type == RequestType.darurat) ...{
          'attendanceKind': attendanceKind?.name,
          'eventTime': eventTime,
          'eventDate': eventDate,
          'lat': lat,
          'lng': lng,
          'accuracy': accuracy,
          'distance': distance,
          'radius': radius,
          'projectLat': projectLat,
          'projectLng': projectLng,
          'lateMinutes': lateMinutes,
          'earlyMinutes': earlyMinutes,
          'overtimeMinutes': overtimeMinutes,
        },
        if (type == RequestType.lembur) ...{
          'date': date,
          'overtimeMinutes': overtimeMinutes,
          'scheduleEnd': scheduleEnd,
          'checkoutTime': checkoutTime,
        },
      };

  LeaveRequest copyWith({RequestStatus? status, String? reviewedByName, DateTime? reviewedAt, String? reviewNote, String? id}) =>
      LeaveRequest.fromMap(id ?? this.id, {
        ...toMap(),
        if (status != null) 'status': status.name,
        if (reviewedByName != null) 'reviewedByName': reviewedByName,
        if (reviewedAt != null) 'reviewedAt': reviewedAt,
        if (reviewNote != null) 'reviewNote': reviewNote,
      });
}
