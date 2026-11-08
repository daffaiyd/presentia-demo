import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/theme.dart';

const _cartoKey = 'cb1_4x10_1_82f16f8f8fc1adac18ed0aba';
const _tileUrl = 'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png?key=$_cartoKey';
const _userAgent = 'id.presentia.app';

TileLayer mapTiles() => TileLayer(urlTemplate: _tileUrl, userAgentPackageName: _userAgent, maxZoom: 20);

Widget mapAttribution() => RichAttributionWidget(
      alignment: AttributionAlignment.bottomLeft,
      attributions: [
        TextSourceAttribution('OpenStreetMap contributors'),
        TextSourceAttribution('CARTO'),
      ],
    );

List<LatLng> circleBounds(LatLng c, double radius) {
  final dLat = radius / 111320.0;
  final dLng = radius / (111320.0 * math.cos(c.latitude * math.pi / 180).abs().clamp(0.01, 1.0));
  return [LatLng(c.latitude + dLat, c.longitude + dLng), LatLng(c.latitude - dLat, c.longitude - dLng)];
}

class ProjectCenterMarker extends StatelessWidget {
  final int radius;
  const ProjectCenterMarker({super.key, required this.radius});

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      const SizedBox(height: 28),
      Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
        ),
        child: const Icon(Icons.apartment_rounded, color: Colors.white, size: 18),
      ),
      const SizedBox(height: 5),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6), border: Border.all(color: AppColors.primaryLine)),
        child: Text('Radius $radius m', style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: AppColors.primary)),
      ),
    ]);
  }
}

class UserDot extends StatelessWidget {
  const UserDot({super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: 18,
        height: 18,
        decoration: BoxDecoration(
          color: AppColors.blue,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 5)],
        ),
      );
}

class MapIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const MapIconButton({super.key, required this.icon, required this.onTap});
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        elevation: 1.5,
        shadowColor: const Color(0x33000000),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: SizedBox(width: 32, height: 32, child: Icon(icon, size: 17, color: AppColors.primary)),
        ),
      );
}

/// Peta geofence proyek (OpenStreetMap) dengan lingkaran radius dan posisi pekerja.
class ProjectMap extends StatefulWidget {
  final LatLng? center;
  final int radius;
  final LatLng? user;
  final double? userAccuracy;
  final double height;
  final bool interactive;
  final Widget? topLeft;

  const ProjectMap({
    super.key,
    required this.center,
    required this.radius,
    this.user,
    this.userAccuracy,
    this.height = 150,
    this.interactive = true,
    this.topLeft,
  });

  @override
  State<ProjectMap> createState() => _ProjectMapState();
}

class _ProjectMapState extends State<ProjectMap> {
  final _controller = MapController();
  bool _ready = false;
  bool _fittedUser = false;

  CameraFit _fit() {
    final pts = <LatLng>[...circleBounds(widget.center!, widget.radius.toDouble())];
    if (widget.user != null) pts.add(widget.user!);
    return CameraFit.bounds(bounds: LatLngBounds.fromPoints(pts), padding: const EdgeInsets.fromLTRB(28, 28, 28, 40), maxZoom: 18);
  }

  @override
  void didUpdateWidget(covariant ProjectMap old) {
    super.didUpdateWidget(old);
    if (_ready && !_fittedUser && widget.user != null && widget.center != null) {
      _fittedUser = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.fitCamera(_fit());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.center;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: widget.height,
        child: c == null
            ? Container(
                color: AppColors.divider,
                alignment: Alignment.center,
                child: const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
              )
            : Stack(children: [
                FlutterMap(
                  mapController: _controller,
                  options: MapOptions(
                    initialCameraFit: _fit(),
                    minZoom: 3,
                    maxZoom: 19,
                    backgroundColor: const Color(0xFFF2F3F1),
                    interactionOptions: InteractionOptions(
                      flags: widget.interactive ? (InteractiveFlag.pinchZoom | InteractiveFlag.drag | InteractiveFlag.doubleTapZoom) : InteractiveFlag.none,
                    ),
                    onMapReady: () {
                      _ready = true;
                      _fittedUser = widget.user != null;
                    },
                  ),
                  children: [
                    mapTiles(),
                    CircleLayer(circles: [
                      CircleMarker(
                        point: c,
                        radius: widget.radius.toDouble(),
                        useRadiusInMeter: true,
                        color: const Color(0x260E6B63),
                        borderColor: const Color(0xAA0E6B63),
                        borderStrokeWidth: 1.6,
                      ),
                      if (widget.user != null && (widget.userAccuracy ?? 0) > 0)
                        CircleMarker(
                          point: widget.user!,
                          radius: widget.userAccuracy!,
                          useRadiusInMeter: true,
                          color: const Color(0x1A2F6BE0),
                          borderColor: const Color(0x002F6BE0),
                          borderStrokeWidth: 0,
                        ),
                    ]),
                    MarkerLayer(markers: [
                      Marker(point: c, width: 110, height: 90, child: ProjectCenterMarker(radius: widget.radius)),
                      if (widget.user != null) Marker(point: widget.user!, width: 22, height: 22, child: const UserDot()),
                    ]),
                    mapAttribution(),
                  ],
                ),
                if (widget.topLeft != null) Positioned(left: 8, top: 8, child: widget.topLeft!),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: MapIconButton(
                    icon: Icons.my_location_rounded,
                    onTap: () {
                      if (_ready) _controller.fitCamera(_fit());
                    },
                  ),
                ),
              ]),
      ),
    );
  }
}
