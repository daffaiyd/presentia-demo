import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';

/// Rute Google Maps ke satu atau beberapa lokasi kerja lewat tautan Maps URLs
/// (https://developers.google.com/maps/documentation/urls). Tidak butuh API key atau billing:
/// tautan dibuka di aplikasi Google Maps bila terpasang, selain itu di browser.
/// Titik awal sengaja dikosongkan agar Google Maps memakai lokasi HP saat ini.
Uri directionsUri(List<Project> stops) {
  assert(stops.isNotEmpty);
  String ll(Project p) => '${p.lat},${p.lng}';
  final dest = stops.last;
  final via = stops.sublist(0, stops.length - 1);
  return Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': ll(dest),
    if (via.isNotEmpty) 'waypoints': via.map(ll).join('|'),
    'travelmode': 'driving',
  });
}

/// Membuka rute; mengembalikan false bila tidak ada aplikasi yang bisa membukanya.
Future<bool> openDirections(List<Project> stops) async {
  final uri = directionsUri(stops);
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}
