import 'package:flutter_test/flutter_test.dart';
import 'package:presentia/models/crew.dart';

void main() {
  const slamet = CrewWorker(id: 'w1', name: 'Slamet', role: 'Tukang');
  const wahyu = CrewWorker(id: 'w2', name: 'Wahyu', role: 'Kenek');
  const agus = CrewWorker(id: 'w3', name: 'Agus', role: 'Laden', active: false);

  CrewDay day(String date, Map<String, CrewEntry> entries) => CrewDay(date: date, entries: entries);
  CrewEntry e(String name, CrewStatus s, [double ot = 0]) => CrewEntry(name: name, role: '', status: s, overtimeHours: ot);

  test('weekDates runs Monday to Sunday around the given day', () {
    final w = weekDates(DateTime(2026, 11, 5)); // Kamis
    expect(w.first, '2026-11-02');
    expect(w.last, '2026-11-08');
    expect(weekDates(DateTime(2026, 11, 8)).first, '2026-11-02'); // Minggu masih minggu yang sama
  });

  test('recap adds full and half days and overtime per worker', () {
    final dates = weekDates(DateTime(2026, 11, 5));
    final rows = crewWeekRecap([
      day('2026-11-02', {'w1': e('Slamet', CrewStatus.hadir, 2), 'w2': e('Wahyu', CrewStatus.setengah)}),
      day('2026-11-03', {'w1': e('Slamet', CrewStatus.hadir), 'w2': e('Wahyu', CrewStatus.absen)}),
      day('2026-11-10', {'w1': e('Slamet', CrewStatus.hadir)}), // minggu berikutnya: tidak dihitung
    ], [slamet, wahyu, agus], dates);
    final s = rows.firstWhere((r) => r.workerId == 'w1');
    final w = rows.firstWhere((r) => r.workerId == 'w2');
    expect(s.days, 2);
    expect(s.overtimeHours, 2);
    expect(w.days, 0.5);
    expect(rows.any((r) => r.workerId == 'w3'), isFalse); // tidak aktif dan tidak tercatat
  });

  test('inactive or deleted workers still appear when they were recorded that week', () {
    final rows = crewWeekRecap([
      day('2026-11-04', {'w3': e('Agus', CrewStatus.hadir), 'gone': e('Budi Lama', CrewStatus.hadir)}),
    ], [slamet, agus], weekDates(DateTime(2026, 11, 4)));
    expect(rows.map((r) => r.name), containsAll(['Agus', 'Budi Lama', 'Slamet']));
  });

  test('recap text for WhatsApp', () {
    final dates = weekDates(DateTime(2026, 11, 5));
    final rows = crewWeekRecap([
      day('2026-11-02', {'w1': e('Slamet', CrewStatus.hadir, 1.5), 'w2': e('Wahyu', CrewStatus.setengah)}),
    ], [slamet, wahyu], dates);
    final text = crewRecapText('Pak Budi', dates, rows);
    expect(text, contains('Slamet (Tukang): 1 hari, lembur 1,5 jam'));
    expect(text, contains('Wahyu (Kenek): 0,5 hari'));
    expect(text, contains('Total: 1,5 hari kerja, lembur 1,5 jam'));
  });

  test('crew day map round trip keeps entries', () {
    final d = const CrewDay(date: '2026-11-05', projectName: 'Proyek Uji')
        .withEntry('w1', const CrewEntry(name: 'Slamet', role: 'Tukang', status: CrewStatus.setengah, overtimeHours: 1, note: 'pulang siang'));
    final back = CrewDay.fromMap('2026-11-05', d.toMap());
    expect(back.entries['w1']!.status, CrewStatus.setengah);
    expect(back.entries['w1']!.note, 'pulang siang');
    expect(back.withEntry('w1', null).entries, isEmpty);
  });
}
