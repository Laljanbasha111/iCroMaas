import 'drone_hardware_config.dart';

enum DroneLinkStatus {
  disconnected('Disconnected'),
  scanning('Scanning'),
  connecting('Connecting'),
  connected('Connected'),
  connectionLost('Link Lost'),
  reconnecting('Reconnecting');

  const DroneLinkStatus(this.label);
  final String label;

  bool get isLinkActive => this == DroneLinkStatus.connected;
}

class DroneDiscoveredDevice {
  final String id;
  final String name;
  final DroneTransportType transportType;
  final String subtitle;

  // USB Serial fields
  final int? usbDeviceId;
  final int? vendorId;
  final int? productId;
  final String? driverName;

  // Network fields
  final String? host;
  final int? port;

  // BLE fields
  final String? bleRemoteId;

  const DroneDiscoveredDevice({
    required this.id,
    required this.name,
    required this.transportType,
    required this.subtitle,
    this.usbDeviceId,
    this.vendorId,
    this.productId,
    this.driverName,
    this.host,
    this.port,
    this.bleRemoteId,
  });
}

class DroneFlightLogPoint {
  final double latitude;
  final double longitude;
  final double altitudeMeters;
  final DateTime timestamp;

  const DroneFlightLogPoint({
    required this.latitude,
    required this.longitude,
    required this.altitudeMeters,
    required this.timestamp,
  });
}

class DroneStatusMessage {
  final int severity;
  final String text;
  final DateTime timestamp;

  const DroneStatusMessage({
    required this.severity,
    required this.text,
    required this.timestamp,
  });

  bool get isWarningOrError => severity <= 4;
}

class DroneTelemetry {
  final bool isArmed;
  final String flightMode;
  final int? customModeId;
  final int? systemStatus;
  final int systemId;
  final int componentId;
  final int? vehicleType;
  final int? autopilotType;

  // Power
  final double? batteryPercent;
  final double? batteryVoltage;
  final double? batteryCurrentAmps;

  // Position & GPS
  final double? latitude;
  final double? longitude;
  final double? gpsAltitudeMslMeters;
  final double? relativeAltitudeMeters;
  final int? gpsFixType;
  final int? gpsSatellites;
  final double? hdop;

  // Home position
  final double? homeLatitude;
  final double? homeLongitude;
  final double? homeAltitudeMeters;

  // Velocity & Attitude
  final double? groundSpeedMs;
  final double? airSpeedMs;
  final double? climbRateMs;
  final double? headingDeg;
  final double? pitchDeg;
  final double? rollDeg;
  final double? yawDeg;
  final int? throttlePercent;

  // Radio / Link quality
  final int? rssi;
  final int? remoteRssi;
  final double? packetDropPercent;
  final double? linkQualityPercent;

  // Timing
  final DateTime? lastHeartbeatAt;
  final DateTime? lastTelemetryAt;
  final DateTime? armedSince;
  final Duration flightDuration;

  // Source marker (strictly separates Dev Simulator from physical aircraft)
  final bool isSimulated;

  const DroneTelemetry({
    this.isArmed = false,
    this.flightMode = 'UNKNOWN',
    this.customModeId,
    this.systemStatus,
    this.systemId = 1,
    this.componentId = 1,
    this.vehicleType,
    this.autopilotType,
    this.batteryPercent,
    this.batteryVoltage,
    this.batteryCurrentAmps,
    this.latitude,
    this.longitude,
    this.gpsAltitudeMslMeters,
    this.relativeAltitudeMeters,
    this.gpsFixType,
    this.gpsSatellites,
    this.hdop,
    this.homeLatitude,
    this.homeLongitude,
    this.homeAltitudeMeters,
    this.groundSpeedMs,
    this.airSpeedMs,
    this.climbRateMs,
    this.headingDeg,
    this.pitchDeg,
    this.rollDeg,
    this.yawDeg,
    this.throttlePercent,
    this.rssi,
    this.remoteRssi,
    this.packetDropPercent,
    this.linkQualityPercent,
    this.lastHeartbeatAt,
    this.lastTelemetryAt,
    this.armedSince,
    this.flightDuration = Duration.zero,
    this.isSimulated = false,
  });

  bool get hasHeartbeat => lastHeartbeatAt != null;

  bool get hasValidGpsFix =>
      gpsFixType != null &&
      gpsFixType! >= 3 &&
      latitude != null &&
      longitude != null &&
      !(latitude == 0.0 && longitude == 0.0);

  bool get hasHomePosition =>
      homeLatitude != null &&
      homeLongitude != null &&
      !(homeLatitude == 0.0 && homeLongitude == 0.0);

  String get gpsFixLabel {
    switch (gpsFixType) {
      case null:
        return 'Unavailable';
      case 0:
      case 1:
        return 'No Fix';
      case 2:
        return '2D Fix';
      case 3:
        return '3D Fix';
      case 4:
        return 'DGPS';
      case 5:
        return 'RTK Float';
      case 6:
        return 'RTK Fixed';
      default:
        return 'Fix ($gpsFixType)';
    }
  }

  DroneTelemetry copyWith({
    bool? isArmed,
    String? flightMode,
    int? customModeId,
    int? systemStatus,
    int? systemId,
    int? componentId,
    int? vehicleType,
    int? autopilotType,
    double? batteryPercent,
    double? batteryVoltage,
    double? batteryCurrentAmps,
    double? latitude,
    double? longitude,
    double? gpsAltitudeMslMeters,
    double? relativeAltitudeMeters,
    int? gpsFixType,
    int? gpsSatellites,
    double? hdop,
    double? homeLatitude,
    double? homeLongitude,
    double? homeAltitudeMeters,
    double? groundSpeedMs,
    double? airSpeedMs,
    double? climbRateMs,
    double? headingDeg,
    double? pitchDeg,
    double? rollDeg,
    double? yawDeg,
    int? throttlePercent,
    int? rssi,
    int? remoteRssi,
    double? packetDropPercent,
    double? linkQualityPercent,
    DateTime? lastHeartbeatAt,
    DateTime? lastTelemetryAt,
    DateTime? armedSince,
    bool clearArmedSince = false,
    Duration? flightDuration,
    bool? isSimulated,
  }) {
    return DroneTelemetry(
      isArmed: isArmed ?? this.isArmed,
      flightMode: flightMode ?? this.flightMode,
      customModeId: customModeId ?? this.customModeId,
      systemStatus: systemStatus ?? this.systemStatus,
      systemId: systemId ?? this.systemId,
      componentId: componentId ?? this.componentId,
      vehicleType: vehicleType ?? this.vehicleType,
      autopilotType: autopilotType ?? this.autopilotType,
      batteryPercent: batteryPercent ?? this.batteryPercent,
      batteryVoltage: batteryVoltage ?? this.batteryVoltage,
      batteryCurrentAmps: batteryCurrentAmps ?? this.batteryCurrentAmps,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      gpsAltitudeMslMeters: gpsAltitudeMslMeters ?? this.gpsAltitudeMslMeters,
      relativeAltitudeMeters:
          relativeAltitudeMeters ?? this.relativeAltitudeMeters,
      gpsFixType: gpsFixType ?? this.gpsFixType,
      gpsSatellites: gpsSatellites ?? this.gpsSatellites,
      hdop: hdop ?? this.hdop,
      homeLatitude: homeLatitude ?? this.homeLatitude,
      homeLongitude: homeLongitude ?? this.homeLongitude,
      homeAltitudeMeters: homeAltitudeMeters ?? this.homeAltitudeMeters,
      groundSpeedMs: groundSpeedMs ?? this.groundSpeedMs,
      airSpeedMs: airSpeedMs ?? this.airSpeedMs,
      climbRateMs: climbRateMs ?? this.climbRateMs,
      headingDeg: headingDeg ?? this.headingDeg,
      pitchDeg: pitchDeg ?? this.pitchDeg,
      rollDeg: rollDeg ?? this.rollDeg,
      yawDeg: yawDeg ?? this.yawDeg,
      throttlePercent: throttlePercent ?? this.throttlePercent,
      rssi: rssi ?? this.rssi,
      remoteRssi: remoteRssi ?? this.remoteRssi,
      packetDropPercent: packetDropPercent ?? this.packetDropPercent,
      linkQualityPercent: linkQualityPercent ?? this.linkQualityPercent,
      lastHeartbeatAt: lastHeartbeatAt ?? this.lastHeartbeatAt,
      lastTelemetryAt: lastTelemetryAt ?? this.lastTelemetryAt,
      armedSince: clearArmedSince ? null : (armedSince ?? this.armedSince),
      flightDuration: flightDuration ?? this.flightDuration,
      isSimulated: isSimulated ?? this.isSimulated,
    );
  }
}
