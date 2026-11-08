import '../core/formatters.dart';
import 'models.dart';

/// Logika presensi murni (tanpa Firebase), sejalan dengan panel/lib/attendance.js.

/// Shift yang lebih lama dari ini sejak absen masuk dianggap selesai walau tanpa absen pulang.
const kMaxShiftHours = 20;

/// Menit terlambat terhadap jam masuk, aman untuk shift yang melewati tengah malam.
int lateMinutesFor(DateTime t, String scheduleStart) {
  var diff = t.hour * 60 + t.minute - Fmt.minutesOf(scheduleStart);
  if (diff > 720) diff -= 1440;
  if (diff < -720) diff += 1440;
  return diff > 0 ? diff : 0;
}

/// Tanggal awal shift untuk absen masuk pada waktu [t]. Shift malam yang dimulai kemarin
/// (mis. 22.00–06.00, masuk 00.30) tetap tercatat pada tanggal kemarin.
String shiftDateFor(DateTime t, Employee e) {
  if (e.isOvernight) {
    final m = t.hour * 60 + t.minute;
    if (m < Fmt.minutesOf(e.scheduleEnd) + 240 && m < Fmt.minutesOf(e.scheduleStart) - 240) {
      return Fmt.dateKey(t.subtract(const Duration(days: 1)));
    }
  }
  return Fmt.dateKey(t);
}

/// Waktu pulang terjadwal untuk shift yang dimulai pada [shiftDate].
DateTime scheduledEnd(String shiftDate, Employee e) {
  final d = Fmt.parseDateKey(shiftDate);
  final end = Fmt.minutesOf(e.scheduleEnd);
  return DateTime(d.year, d.month, d.day).add(Duration(days: e.isOvernight ? 1 : 0, minutes: end));
}

/// (pulang lebih awal, lebih lama dari jadwal) dalam menit.
(int early, int overtime) earlyAndOvertime(DateTime t, String shiftDate, Employee e) {
  final diff = t.difference(scheduledEnd(shiftDate, e)).inMinutes;
  return diff < 0 ? (-diff, 0) : (0, diff);
}

class Visit {
  final String? projectId;
  final String projectName;
  final DateTime start;
  DateTime? end;
  final String source;
  Visit(this.projectId, this.projectName, this.start, this.source);
}

/// Satu shift karyawan, disusun dari kejadian-kejadiannya.
class Shift {
  final String date;
  final List<AttendanceEvent> events;
  final AttendanceEvent? masuk;
  final AttendanceEvent? pulang;
  final List<Visit> visits;

  Shift._(this.date, this.events, this.masuk, this.pulang, this.visits);

  factory Shift.fromEvents(List<AttendanceEvent> list) {
    final evs = [...list]..sort((a, b) => a.time.compareTo(b.time));
    AttendanceEvent? masuk;
    AttendanceEvent? pulang;
    for (final e in evs) {
      if (e.kind == AttendanceKind.masuk) masuk ??= e;
      if (e.kind == AttendanceKind.pulang) pulang = e;
    }
    final visits = <Visit>[];
    for (final e in evs) {
      final open = visits.isNotEmpty && visits.last.end == null ? visits.last : null;
      // "masuk" kedua di lokasi yang sama (mis. kirim ulang) diabaikan; di lokasi lain dianggap pindah.
      if (e.kind == AttendanceKind.masuk && open != null && open.projectId == e.projectId) continue;
      if (open != null) open.end = e.time;
      if (e.kind != AttendanceKind.pulang) visits.add(Visit(e.projectId, e.projectName, e.time, e.source));
    }
    return Shift._((masuk ?? evs.first).date, evs, masuk, pulang, visits);
  }

  bool get isOpen => pulang == null;
  Visit? get currentVisit => visits.isNotEmpty && visits.last.end == null ? visits.last : null;
  int get lateMinutes => masuk?.lateMinutes ?? 0;
  int get earlyMinutes => pulang?.earlyMinutes ?? 0;
  int get overtimeMinutes => pulang?.overtimeMinutes ?? 0;
  bool hasSource(String s) => events.any((e) => e.source == s);
  DateTime get start => (masuk ?? events.first).time;
}

/// Kejadian satu karyawan -> shift per tanggal, terbaru dulu.
List<Shift> buildShifts(Iterable<AttendanceEvent> events) {
  final byDate = <String, List<AttendanceEvent>>{};
  for (final e in events) {
    byDate.putIfAbsent(e.date, () => []).add(e);
  }
  final out = byDate.values.map(Shift.fromEvents).toList()..sort((a, b) => b.date.compareTo(a.date));
  return out;
}

/// Shift yang masih berjalan (sudah masuk, belum pulang, belum lewat batas jam).
Shift? openShift(Iterable<AttendanceEvent> events, DateTime now) {
  for (final s in buildShifts(events)) {
    if (s.masuk == null) continue;
    if (!s.isOpen) return null;
    return now.difference(s.start).inHours < kMaxShiftHours ? s : null;
  }
  return null;
}

/// Shift terakhir yang dimulai hari ini (untuk kartu "Kehadiran hari ini"), terbuka atau sudah pulang.
Shift? shiftOn(Iterable<AttendanceEvent> events, String dateKey) {
  for (final s in buildShifts(events)) {
    if (s.date == dateKey) return s;
  }
  return null;
}
