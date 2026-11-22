import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:presentia/facetest/face_test_data.dart';
import 'package:presentia/services/face_engine.dart';

List<double> _randomFace(math.Random r) => FaceEngine.normalize(List.generate(192, (_) => r.nextDouble() * 2 - 1));

/// Wajah "orang yang sama": vektor dasar ditambah sedikit derau.
List<double> _near(List<double> base, math.Random r, double noise) =>
    FaceEngine.normalize([for (final x in base) x + (r.nextDouble() * 2 - 1) * noise]);

void main() {
  final r = math.Random(42);
  final base = _randomFace(r);
  final person = TestPerson(
    id: 'x',
    name: 'Budi Santoso',
    device: 'Samsung SM-A155F',
    createdAt: DateTime(2026, 11, 22, 9, 30),
    imported: false,
    vectors: [base, _near(base, r, 0.05), _near(base, r, 0.05), _near(base, r, 0.05)],
  );

  test('face code fits in one QR code', () {
    final code = FaceCode.encode(person);
    expect(code.startsWith(FaceCode.prefix), isTrue);
    // Kapasitas QR versi 40, koreksi L, mode byte: 2953 byte.
    expect(code.length, lessThan(1400));
  });

  test('face code round trip keeps name, device and scores', () {
    final back = FaceCode.decode(FaceCode.encode(person))!;
    expect(back.name, person.name);
    expect(back.device, person.device);
    expect(back.createdAt, person.createdAt);
    expect(back.imported, isTrue);
    expect(back.vectors.length, 4);
    expect(back.id, TestPerson.makeId(person.name, person.device, person.createdAt));
    // Pembulatan 8 bit tidak boleh menggeser skor secara berarti.
    for (var k = 0; k < 20; k++) {
      final probe = k.isEven ? _near(base, r, 0.08) : _randomFace(r);
      final before = FaceEngine.matchScore(probe, person.vectors);
      final after = FaceEngine.matchScore(probe, back.vectors);
      expect((before - after).abs(), lessThan(0.01));
    }
  });

  test('unknown codes are rejected', () {
    expect(FaceCode.decode('hello'), isNull);
    expect(FaceCode.decode('${FaceCode.prefix}!!!'), isNull);
    expect(FaceCode.decode('${FaceCode.prefix}AAAA'), isNull);
  });

  TestScan scan(String reg, bool genuine, double score) => TestScan(
        time: DateTime(2026, 11, 22),
        scanDevice: 'Tablet A',
        personId: 'p',
        personName: 'Budi',
        registerDevice: reg,
        actualName: genuine ? 'Budi' : 'Sari',
        genuine: genuine,
        lighting: Lighting.terang,
        score: score,
      );

  test('pair statistics follow the threshold', () {
    final scans = [
      scan('Tablet A', true, 0.80),
      scan('Tablet A', true, 0.70),
      scan('Phone B', true, 0.66),
      scan('Phone B', true, 0.58),
      scan('Phone B', false, 0.41),
      scan('Phone B', false, 0.63),
    ];
    final pairs = pairStats(scans);
    expect(pairs.first.sameDevice, isTrue, reason: 'same-phone baseline comes first');
    final cross = pairs.last;
    expect(cross.registerDevice, 'Phone B');
    expect(cross.falseRejects(0.62), 1);
    expect(cross.falseAccepts(0.62), 1);
    expect(cross.falseRejects(0.55), 0);
    expect(cross.falseAccepts(0.65), 0);
    expect(cross.minGenuine, 0.58);
    expect(cross.maxImpostor, 0.63);
    expect(cross.separable, isFalse);
    expect(pairs.first.separable, isNull, reason: 'no impostor scans yet');
  });

  test('csv has a header and one row per scan', () {
    final csv = toCsv([scan('Phone B', true, 0.7), scan('Phone B', false, 0.3)], 0.62);
    final lines = csv.trim().split('\n');
    expect(lines.length, 3);
    expect(lines.first, startsWith('waktu,ponsel_scan'));
    expect(lines[1], contains('"Phone B"'));
    expect(lines[1], contains('asli'));
    expect(lines[2], contains('penyamar'));
    expect(lines[2], endsWith('tidak cocok,ya'));
  });
}
