/// Format tanggal & waktu Bahasa Indonesia tanpa ketergantungan locale.
class Fmt {
  static const months = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
    'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
  ];
  static const monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  static const days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
  static const daysShort = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min']; // index 0 = Senin (weekday 1)

  static String two(int v) => v.toString().padLeft(2, '0');

  /// 28 Oktober 2026
  static String date(DateTime d) => '${d.day} ${months[d.month - 1]} ${d.year}';

  /// 28 Okt 2026
  static String dateShort(DateTime d) => '${d.day} ${monthsShort[d.month - 1]} ${d.year}';

  /// 28 Okt
  static String dayMonthShort(DateTime d) => '${d.day} ${monthsShort[d.month - 1]}';

  /// Rabu, 28 Oktober 2026
  static String dateLong(DateTime d) => '${days[d.weekday - 1]}, ${date(d)}';

  /// 07.24
  static String time(DateTime d) => '${two(d.hour)}.${two(d.minute)}';

  /// 07.24 WIB
  static String timeWib(DateTime d) => '${time(d)} WIB';

  /// Oktober 2026
  static String monthYear(DateTime d) => '${months[d.month - 1]} ${d.year}';

  /// 2026-10-28
  static String dateKey(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

  /// 2026-10
  static String monthKey(DateTime d) => '${d.year}-${two(d.month)}';

  static DateTime parseDateKey(String k) {
    final p = k.split('-').map(int.parse).toList();
    return DateTime(p[0], p[1], p[2]);
  }

  /// "07:30" -> menit sejak tengah malam
  static int minutesOf(String hhmm) {
    final p = hhmm.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  /// "07:30" -> "07.30"
  static String hhmm(String v) => v.replaceAll(':', '.');

  /// 125 -> "2 jam 5 menit"
  static String duration(int minutes) {
    final h = minutes ~/ 60, m = minutes % 60;
    if (h == 0) return '$m menit';
    return m == 0 ? '$h jam' : '$h jam $m menit';
  }

  static String meters(double m) {
    if (m >= 1000) return '${(m / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';
    return '${m.round()} m';
  }

  static String coord(double v) => v.toStringAsFixed(4);

  static String initials(String name) {
    final parts = name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }

  static String firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

  static String greeting(DateTime now) {
    final h = now.hour;
    if (h < 11) return 'Pagi';
    if (h < 15) return 'Siang';
    if (h < 18) return 'Sore';
    return 'Malam';
  }

  static bool sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  static DateTime dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
}
