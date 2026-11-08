import '../core/formatters.dart';
import 'models.dart';

/// Catatan pribadi mandor tentang kru hariannya (tukang, kenek, laden).
/// Disimpan di bawah akun mandor (users/{uid}/crew dan users/{uid}/crewDays) dan tidak terlihat oleh admin perusahaan.

const crewRoles = ['Tukang', 'Kenek', 'Laden', 'Tukang Besi', 'Tukang Kayu', 'Tukang Batu', 'Operator', 'Lainnya'];

enum CrewStatus { hadir, setengah, absen }

extension CrewStatusX on CrewStatus {
  String get label => switch (this) {
        CrewStatus.hadir => 'Hadir',
        CrewStatus.setengah => '½ hari',
        CrewStatus.absen => 'Tidak hadir',
      };

  /// Nilai hari kerja untuk rekap upah.
  double get dayValue => switch (this) {
        CrewStatus.hadir => 1,
        CrewStatus.setengah => 0.5,
        CrewStatus.absen => 0,
      };
}

CrewStatus? crewStatusFrom(dynamic v) => switch (v?.toString()) {
      'hadir' => CrewStatus.hadir,
      'setengah' => CrewStatus.setengah,
      'absen' => CrewStatus.absen,
      _ => null,
    };

/// Anggota kru (users/{uid}/crew/{id}). Tidak punya akun; hanya dicatat oleh mandornya.
class CrewWorker {
  final String id;
  final String name;
  final String role;
  final String phone;
  final bool active;
  final DateTime? createdAt;

  const CrewWorker({required this.id, required this.name, required this.role, this.phone = '', this.active = true, this.createdAt});

  factory CrewWorker.fromMap(String id, Map m) => CrewWorker(
        id: id,
        name: (m['name'] ?? '').toString(),
        role: (m['role'] ?? '').toString(),
        phone: (m['phone'] ?? '').toString(),
        active: m['active'] != false,
        createdAt: toDate(m['createdAt']),
      );

  Map<String, dynamic> toMap() => {'name': name, 'role': role, 'phone': phone, 'active': active};

  CrewWorker copyWith({String? name, String? role, String? phone, bool? active}) => CrewWorker(
        id: id,
        name: name ?? this.name,
        role: role ?? this.role,
        phone: phone ?? this.phone,
        active: active ?? this.active,
        createdAt: createdAt,
      );
}

/// Kehadiran satu anggota kru pada satu hari. Nama dan peran disalin agar rekap tetap utuh
/// walau data anggota kemudian diubah.
class CrewEntry {
  final String name;
  final String role;
  final CrewStatus status;
  final double overtimeHours;
  final String note;

  const CrewEntry({required this.name, required this.role, required this.status, this.overtimeHours = 0, this.note = ''});

  factory CrewEntry.fromMap(Map m) => CrewEntry(
        name: (m['name'] ?? '').toString(),
        role: (m['role'] ?? '').toString(),
        status: crewStatusFrom(m['status']) ?? CrewStatus.absen,
        overtimeHours: toDouble(m['overtimeHours']),
        note: (m['note'] ?? '').toString(),
      );

  Map<String, dynamic> toMap() => {'name': name, 'role': role, 'status': status.name, 'overtimeHours': overtimeHours, 'note': note};

  CrewEntry copyWith({CrewStatus? status, double? overtimeHours, String? note}) => CrewEntry(
        name: name,
        role: role,
        status: status ?? this.status,
        overtimeHours: overtimeHours ?? this.overtimeHours,
        note: note ?? this.note,
      );
}

/// Lembar absensi kru untuk satu tanggal (users/{uid}/crewDays/{yyyy-MM-dd}).
class CrewDay {
  final String date;
  final String? companyId;
  final String companyName;
  final String? projectId;
  final String projectName;
  final Map<String, CrewEntry> entries;

  const CrewDay({
    required this.date,
    this.companyId,
    this.companyName = '',
    this.projectId,
    this.projectName = '',
    this.entries = const {},
  });

  factory CrewDay.fromMap(String date, Map m) => CrewDay(
        date: date,
        companyId: toStr(m['companyId']),
        companyName: (m['companyName'] ?? '').toString(),
        projectId: toStr(m['projectId']),
        projectName: (m['projectName'] ?? '').toString(),
        entries: {
          for (final e in (m['entries'] as Map? ?? const {}).entries)
            if (e.value is Map) e.key.toString(): CrewEntry.fromMap(e.value as Map),
        },
      );

  Map<String, dynamic> toMap() => {
        'date': date,
        'companyId': companyId,
        'companyName': companyName,
        'projectId': projectId,
        'projectName': projectName,
        'entries': entries.map((k, v) => MapEntry(k, v.toMap())),
      };

  CrewDay withEntry(String workerId, CrewEntry? e) {
    final next = Map<String, CrewEntry>.from(entries);
    if (e == null) {
      next.remove(workerId);
    } else {
      next[workerId] = e;
    }
    return CrewDay(date: date, companyId: companyId, companyName: companyName, projectId: projectId, projectName: projectName, entries: next);
  }

  CrewDay withProject({String? companyId, String companyName = '', String? projectId, String projectName = ''}) =>
      CrewDay(date: date, companyId: companyId, companyName: companyName, projectId: projectId, projectName: projectName, entries: entries);

  int count(CrewStatus s) => entries.values.where((e) => e.status == s).length;
}

/// Tanggal-tanggal Senin–Minggu dari minggu yang memuat [d].
List<String> weekDates(DateTime d) {
  final monday = Fmt.dayOnly(d).subtract(Duration(days: d.weekday - 1));
  return [for (var i = 0; i < 7; i++) Fmt.dateKey(monday.add(Duration(days: i)))];
}

/// Satu baris rekap mingguan untuk satu anggota kru.
class CrewWeekRow {
  final String workerId;
  final String name;
  final String role;
  final Map<String, CrewStatus> byDate;
  final double overtimeHours;

  const CrewWeekRow({required this.workerId, required this.name, required this.role, required this.byDate, required this.overtimeHours});

  double get days => byDate.values.fold(0.0, (a, s) => a + s.dayValue);
}

/// Rekap per anggota untuk [dates]. Anggota yang tidak aktif dan tidak pernah tercatat di minggu itu dilewati.
List<CrewWeekRow> crewWeekRecap(List<CrewDay> days, List<CrewWorker> workers, List<String> dates) {
  final inRange = days.where((d) => dates.contains(d.date)).toList();
  final ids = <String>{
    for (final w in workers)
      if (w.active) w.id,
    for (final d in inRange) ...d.entries.keys,
  };
  final byId = {for (final w in workers) w.id: w};
  final rows = <CrewWeekRow>[];
  for (final id in ids) {
    final byDate = <String, CrewStatus>{};
    var overtime = 0.0;
    String? name = byId[id]?.name;
    String? role = byId[id]?.role;
    for (final d in inRange) {
      final e = d.entries[id];
      if (e == null) continue;
      byDate[d.date] = e.status;
      overtime += e.overtimeHours;
      name ??= e.name;
      role ??= e.role;
    }
    rows.add(CrewWeekRow(workerId: id, name: name ?? '-', role: role ?? '', byDate: byDate, overtimeHours: overtime));
  }
  rows.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return rows;
}

String fmtDays(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1).replaceAll('.', ',');

/// Teks rekap untuk ditempel di WhatsApp.
String crewRecapText(String mandorName, List<String> dates, List<CrewWeekRow> rows) {
  final from = Fmt.parseDateKey(dates.first), to = Fmt.parseDateKey(dates.last);
  final b = StringBuffer()
    ..writeln('*Rekap kru $mandorName*')
    ..writeln('${Fmt.dayMonthShort(from)} – ${Fmt.dateShort(to)}')
    ..writeln();
  var total = 0.0, totalOt = 0.0;
  for (var i = 0; i < rows.length; i++) {
    final r = rows[i];
    total += r.days;
    totalOt += r.overtimeHours;
    final ot = r.overtimeHours > 0 ? ', lembur ${fmtDays(r.overtimeHours)} jam' : '';
    b.writeln('${i + 1}. ${r.name}${r.role.isEmpty ? '' : ' (${r.role})'}: ${fmtDays(r.days)} hari$ot');
  }
  b
    ..writeln()
    ..write('Total: ${fmtDays(total)} hari kerja');
  if (totalOt > 0) b.write(', lembur ${fmtDays(totalOt)} jam');
  return b.toString();
}
