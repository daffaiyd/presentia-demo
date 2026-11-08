import 'package:flutter_test/flutter_test.dart';
import 'package:presentia/models/models.dart';
import 'package:presentia/services/navigation.dart';

void main() {
  const a = Project(id: 'a', name: 'Proyek Prambanan', address: '', lat: -7.731389, lng: 110.576222, radius: 100);
  const b = Project(id: 'b', name: 'Gudang Kalasan', address: '', lat: -7.7612, lng: 110.4721, radius: 100);
  const c = Project(id: 'c', name: 'Kantor Sleman', address: '', lat: -7.7166, lng: 110.3550, radius: 80);

  test('one site: a driving route straight to it, starting from the phone', () {
    final u = directionsUri([a]);
    expect(u.host, 'www.google.com');
    expect(u.path, '/maps/dir/');
    expect(u.queryParameters['api'], '1');
    expect(u.queryParameters['destination'], '-7.731389,110.576222');
    expect(u.queryParameters.containsKey('origin'), isFalse);
    expect(u.queryParameters.containsKey('waypoints'), isFalse);
    expect(u.queryParameters['travelmode'], 'driving');
  });

  test('several sites: earlier stops become waypoints, the last is the destination', () {
    final u = directionsUri([a, b, c]);
    expect(u.queryParameters['waypoints'], '-7.731389,110.576222|-7.7612,110.4721');
    expect(u.queryParameters['destination'], '-7.7166,110.355');
  });
}
