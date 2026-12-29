import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/drone_telemetry.dart';

class DroneMapService {
  const DroneMapService();

  static const LatLng fallbackWorldCenter = LatLng(20.5937, 78.9629);

  LatLng? dronePosition(DroneTelemetry telemetry) {
    if (!telemetry.hasValidGpsFix) return null;
    return LatLng(telemetry.latitude!, telemetry.longitude!);
  }

  LatLng? homePosition(DroneTelemetry telemetry) {
    if (!telemetry.hasHomePosition) return null;
    return LatLng(telemetry.homeLatitude!, telemetry.homeLongitude!);
  }

  LatLng? controllerPosition(double? lat, double? lon) {
    if (lat == null || lon == null) return null;
    return LatLng(lat, lon);
  }

  List<LatLng> buildFlightPath(List<DroneFlightLogPoint> points) {
    return points
        .map((p) => LatLng(p.latitude, p.longitude))
        .toList(growable: false);
  }

  CircleMarker? buildGeofenceCircle({
    required LatLng? home,
    required double radiusMeters,
    required bool breached,
  }) {
    if (home == null || radiusMeters <= 0) return null;
    return CircleMarker(
      point: home,
      radius: radiusMeters,
      useRadiusInMeter: true,
      color: breached
          ? const Color(0x26EF5350)
          : const Color(0x1826A69A),
      borderColor: breached
          ? const Color(0xCCEF5350)
          : const Color(0x9926A69A),
      borderStrokeWidth: 2,
    );
  }
}
