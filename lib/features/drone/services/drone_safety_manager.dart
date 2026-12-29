import 'dart:math' as math;

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';

class DroneSafetyAssessment {
  final bool linkHealthy;
  final bool gpsReady;
  final bool batteryHealthy;
  final bool withinAltitudeLimit;
  final bool withinGeofence;
  final double? distanceFromHomeMeters;
  final List<String> blockingReasons;
  final List<String> warnings;

  const DroneSafetyAssessment({
    required this.linkHealthy,
    required this.gpsReady,
    required this.batteryHealthy,
    required this.withinAltitudeLimit,
    required this.withinGeofence,
    required this.distanceFromHomeMeters,
    required this.blockingReasons,
    required this.warnings,
  });

  bool get canArm =>
      linkHealthy &&
      batteryHealthy &&
      gpsReady &&
      blockingReasons.isEmpty;

  bool get canTakeoff => canArm;

  bool get canControlManually => linkHealthy && withinAltitudeLimit;

  bool get hasWarnings => warnings.isNotEmpty || blockingReasons.isNotEmpty;
}

class DroneSafetyManager {
  const DroneSafetyManager();

  DroneSafetyAssessment evaluate({
    required DroneLinkStatus linkStatus,
    required DroneTelemetry telemetry,
    required DroneHardwareConfig config,
  }) {
    final blockers = <String>[];
    final warnings = <String>[];

    // 1. Link & Heartbeat check
    final now = DateTime.now();
    final hb = telemetry.lastHeartbeatAt;
    final hbFresh = hb != null &&
        now.difference(hb).inMilliseconds <= config.heartbeatTimeoutMs;
    final linkHealthy = linkStatus == DroneLinkStatus.connected && hbFresh;

    if (!linkHealthy) {
      blockers.add(
        linkStatus == DroneLinkStatus.connectionLost
            ? 'Telemetry link lost — manual controls halted for FC failsafe.'
            : 'No active MAVLink heartbeat from flight controller.',
      );
    }

    // 2. Battery check
    bool batteryHealthy = true;
    final pct = telemetry.batteryPercent;
    final volts = telemetry.batteryVoltage;

    if (pct == null && volts == null) {
      if (linkHealthy) {
        warnings.add('Battery telemetry unavailable from flight controller.');
      }
    } else {
      if (pct != null && pct <= config.minBatteryPercent) {
        batteryHealthy = false;
        blockers.add(
          'Low battery (${pct.toStringAsFixed(0)}% <= ${config.minBatteryPercent.toStringAsFixed(0)}% minimum).',
        );
      } else if (pct != null && pct <= config.minBatteryPercent + 10.0) {
        warnings.add('Battery getting low (${pct.toStringAsFixed(0)}%).');
      }

      if (volts != null && volts > 0 && volts <= config.minBatteryVoltage) {
        batteryHealthy = false;
        blockers.add(
          'Low battery voltage (${volts.toStringAsFixed(2)}V <= ${config.minBatteryVoltage.toStringAsFixed(2)}V).',
        );
      }
    }

    // 3. GPS check
    bool gpsReady = true;
    if (config.requireGpsForFlight) {
      if (!telemetry.hasValidGpsFix) {
        gpsReady = false;
        blockers.add(
          'GPS 3D fix required (${telemetry.gpsFixLabel}).',
        );
      } else if ((telemetry.gpsSatellites ?? 0) < config.minGpsSatellites) {
        gpsReady = false;
        blockers.add(
          'Insufficient GPS satellites (${telemetry.gpsSatellites ?? 0}/${config.minGpsSatellites}).',
        );
      }
    } else if (!telemetry.hasValidGpsFix && linkHealthy) {
      warnings.add('GPS fix unavailable — RTL and position hold unavailable.');
    }

    // 4. Altitude limit check
    final alt = telemetry.relativeAltitudeMeters;
    bool withinAltitudeLimit = true;
    if (alt != null) {
      if (alt >= config.maxAltitudeMeters) {
        withinAltitudeLimit = false;
        warnings.add(
          'Max altitude reached (${alt.toStringAsFixed(1)}m / ${config.maxAltitudeMeters.toStringAsFixed(0)}m).',
        );
      } else if (alt >= config.maxAltitudeMeters * 0.9) {
        warnings.add(
          'Approaching altitude limit (${alt.toStringAsFixed(1)}m / ${config.maxAltitudeMeters.toStringAsFixed(0)}m).',
        );
      }
    }

    // 5. Geofence check
    double? distanceFromHome;
    bool withinGeofence = true;
    if (telemetry.hasValidGpsFix && telemetry.hasHomePosition) {
      distanceFromHome = haversineMeters(
        telemetry.homeLatitude!,
        telemetry.homeLongitude!,
        telemetry.latitude!,
        telemetry.longitude!,
      );
      if (distanceFromHome >= config.geofenceRadiusMeters) {
        withinGeofence = false;
        warnings.add(
          'Geofence boundary exceeded (${distanceFromHome.toStringAsFixed(0)}m / ${config.geofenceRadiusMeters.toStringAsFixed(0)}m).',
        );
      } else if (distanceFromHome >= config.geofenceRadiusMeters * 0.85) {
        warnings.add(
          'Approaching geofence limit (${distanceFromHome.toStringAsFixed(0)}m / ${config.geofenceRadiusMeters.toStringAsFixed(0)}m).',
        );
      }
    }

    // 6. Radio signal warning
    if (telemetry.linkQualityPercent != null &&
        telemetry.linkQualityPercent! < 30.0) {
      warnings.add(
        'Weak telemetry link (${telemetry.linkQualityPercent!.toStringAsFixed(0)}%).',
      );
    }

    return DroneSafetyAssessment(
      linkHealthy: linkHealthy,
      gpsReady: gpsReady,
      batteryHealthy: batteryHealthy,
      withinAltitudeLimit: withinAltitudeLimit,
      withinGeofence: withinGeofence,
      distanceFromHomeMeters: distanceFromHome,
      blockingReasons: blockers,
      warnings: warnings,
    );
  }

  String? validateTakeoff({
    required DroneSafetyAssessment assessment,
    required DroneTelemetry telemetry,
    required double targetAltitudeMeters,
    required DroneHardwareConfig config,
  }) {
    if (!assessment.linkHealthy) {
      return 'Cannot take off: no active drone telemetry link.';
    }
    if (!assessment.batteryHealthy) {
      return 'Cannot take off: battery below safe flight threshold.';
    }
    if (!assessment.gpsReady) {
      return 'Cannot take off: GPS 3D fix with ${config.minGpsSatellites}+ satellites is required.';
    }
    if (targetAltitudeMeters <= 0 ||
        targetAltitudeMeters > config.maxAltitudeMeters) {
      return 'Takeoff altitude must be between 1m and ${config.maxAltitudeMeters.toStringAsFixed(0)}m.';
    }
    if (!telemetry.isArmed) {
      return 'Arm the aircraft before initiating takeoff.';
    }
    return null;
  }

  String? validateReturnToLaunch({
    required DroneSafetyAssessment assessment,
    required DroneTelemetry telemetry,
  }) {
    if (!assessment.linkHealthy) {
      return 'Cannot trigger RTL: no active drone telemetry link.';
    }
    if (!telemetry.hasValidGpsFix) {
      return 'Cannot trigger RTL: drone does not have a valid 3D GPS fix.';
    }
    return null;
  }

  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusM = 6371000.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_degToRad(lat1)) *
            math.cos(_degToRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusM * c;
  }

  static double _degToRad(double deg) => deg * math.pi / 180.0;
}
