import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

import '../models/drone_telemetry.dart';
import '../services/drone_map_service.dart';

class DroneFlightMap extends StatefulWidget {
  final DroneTelemetry telemetry;
  final List<DroneFlightLogPoint> flightPath;
  final double? controllerLatitude;
  final double? controllerLongitude;
  final double geofenceRadiusMeters;
  final bool geofenceBreached;
  final VoidCallback? onClearPath;

  const DroneFlightMap({
    super.key,
    required this.telemetry,
    required this.flightPath,
    required this.controllerLatitude,
    required this.controllerLongitude,
    required this.geofenceRadiusMeters,
    required this.geofenceBreached,
    this.onClearPath,
  });

  @override
  State<DroneFlightMap> createState() => _DroneFlightMapState();
}

class _DroneFlightMapState extends State<DroneFlightMap> {
  final MapController _mapController = MapController();
  final DroneMapService _mapService = const DroneMapService();
  bool _followDrone = true;
  bool _hasCenteredOnce = false;

  @override
  void didUpdateWidget(covariant DroneFlightMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dronePos = _mapService.dronePosition(widget.telemetry);
    if (dronePos != null && (_followDrone || !_hasCenteredOnce)) {
      _hasCenteredOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(dronePos, _mapController.camera.zoom);
        } catch (_) {}
      });
    } else if (!_hasCenteredOnce) {
      final ctrlPos = _mapService.controllerPosition(
        widget.controllerLatitude,
        widget.controllerLongitude,
      );
      if (ctrlPos != null) {
        _hasCenteredOnce = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            _mapController.move(ctrlPos, 17.0);
          } catch (_) {}
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dronePos = _mapService.dronePosition(widget.telemetry);
    final homePos = _mapService.homePosition(widget.telemetry);
    final controllerPos = _mapService.controllerPosition(
      widget.controllerLatitude,
      widget.controllerLongitude,
    );
    final initialCenter = dronePos ??
        homePos ??
        controllerPos ??
        DroneMapService.fallbackWorldCenter;

    final pathLatLng = _mapService.buildFlightPath(widget.flightPath);
    final geofence = _mapService.buildGeofenceCircle(
      home: homePos,
      radiusMeters: widget.geofenceRadiusMeters,
      breached: widget.geofenceBreached,
    );

    final headingDeg = widget.telemetry.headingDeg ?? 0.0;
    final altText = widget.telemetry.relativeAltitudeMeters != null
        ? '${widget.telemetry.relativeAltitudeMeters!.toStringAsFixed(1)} m'
        : 'N/A';

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0E131D),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: initialCenter,
              initialZoom: dronePos != null || controllerPos != null ? 17.0 : 4.5,
              maxZoom: 20,
              minZoom: 3,
              onPositionChanged: (_, hasGesture) {
                if (hasGesture && _followDrone) {
                  setState(() => _followDrone = false);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.crop_analyzer',
              ),
              if (geofence != null) CircleLayer(circles: [geofence]),
              if (pathLatLng.length >= 2)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: pathLatLng,
                      color: const Color(0xFF00E676),
                      strokeWidth: 3.5,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (homePos != null)
                    Marker(
                      point: homePos,
                      width: 34,
                      height: 34,
                      child: const _MapPin(
                        icon: Icons.home,
                        color: Color(0xFFFFB300),
                        label: 'H',
                      ),
                    ),
                  if (controllerPos != null)
                    Marker(
                      point: controllerPos,
                      width: 30,
                      height: 30,
                      child: const _MapPin(
                        icon: Icons.person_pin_circle,
                        color: Color(0xFF42A5F5),
                      ),
                    ),
                  if (dronePos != null)
                    Marker(
                      point: dronePos,
                      width: 44,
                      height: 44,
                      child: Transform.rotate(
                        angle: headingDeg * math.pi / 180.0,
                        child: Container(
                          decoration: BoxDecoration(
                            color: const Color(0xCC0D1B2A),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: widget.telemetry.isSimulated
                                  ? Colors.amber
                                  : const Color(0xFF00E676),
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.navigation,
                            color: widget.telemetry.isSimulated
                                ? Colors.amber
                                : const Color(0xFF00E676),
                            size: 24,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),

          // Coordinate & Altitude HUD
          Positioned(
            top: 8,
            left: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dronePos != null
                        ? '${dronePos.latitude.toStringAsFixed(6)}, ${dronePos.longitude.toStringAsFixed(6)}'
                        : 'Drone GPS: ${widget.telemetry.gpsFixLabel}',
                    style: TextStyle(
                      color: dronePos != null ? Colors.white : Colors.orangeAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'ALT: $altText  •  HDG: ${widget.telemetry.headingDeg?.toStringAsFixed(0) ?? 'N/A'}°',
                    style: const TextStyle(color: Colors.white70, fontSize: 10),
                  ),
                ],
              ),
            ),
          ),

          // Map Controls
          Positioned(
            right: 8,
            bottom: 8,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dronePos != null)
                  FloatingActionButton.small(
                    heroTag: 'center_drone_btn',
                    backgroundColor: _followDrone
                        ? const Color(0xFF2E7D32)
                        : Colors.black87,
                    onPressed: () {
                      setState(() => _followDrone = true);
                      _mapController.move(dronePos, 18.0);
                    },
                    tooltip: 'Center on Drone',
                    child: const Icon(Icons.my_location, color: Colors.white),
                  ),
                if (homePos != null) ...[
                  const SizedBox(height: 6),
                  FloatingActionButton.small(
                    heroTag: 'center_home_btn',
                    backgroundColor: Colors.black87,
                    onPressed: () {
                      setState(() => _followDrone = false);
                      _mapController.move(homePos, 18.0);
                    },
                    tooltip: 'Center on Home',
                    child: const Icon(Icons.home, color: Color(0xFFFFB300)),
                  ),
                ],
                if (pathLatLng.isNotEmpty && widget.onClearPath != null) ...[
                  const SizedBox(height: 6),
                  FloatingActionButton.small(
                    heroTag: 'clear_path_btn',
                    backgroundColor: Colors.black87,
                    onPressed: widget.onClearPath,
                    tooltip: 'Clear Flight Path',
                    child: const Icon(Icons.clear_all, color: Colors.white70),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MapPin extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String? label;

  const _MapPin({
    required this.icon,
    required this.color,
    this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.black87,
        shape: BoxShape.circle,
        border: Border.all(color: color, width: 2),
      ),
      child: Center(
        child: label != null
            ? Text(
                label!,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              )
            : Icon(icon, color: color, size: 18),
      ),
    );
  }
}
