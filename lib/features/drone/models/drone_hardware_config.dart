import 'dart:convert';

enum DroneTransportType {
  usbSerial('USB OTG Serial (SiK / FC)'),
  udp('Wi-Fi UDP (MAVLink)'),
  tcp('Wi-Fi TCP (MAVLink)'),
  bluetoothBle('Bluetooth Low Energy'),
  devSimulator('Development Simulator (No Hardware)');

  const DroneTransportType(this.label);
  final String label;

  bool get isPhysical => this != DroneTransportType.devSimulator;
}

enum DroneProtocolType {
  mavlinkV2('MAVLink v2'),
  mavlinkV1('MAVLink v1');

  const DroneProtocolType(this.label);
  final String label;
}

enum ManualControlMethod {
  rcChannelsOverride('RC Channels Override (ArduPilot Ch1-Ch4)'),
  manualControl('MAVLink MANUAL_CONTROL');

  const ManualControlMethod(this.label);
  final String label;
}

enum VideoStreamProtocol {
  none('Disabled / No Camera'),
  rtsp('RTSP Stream (Companion / IP Cam)'),
  httpMjpeg('HTTP MJPEG Stream');

  const VideoStreamProtocol(this.label);
  final String label;
}

class DroneHardwareConfig {
  final String manufacturer;
  final String modelName;
  final String flightController;
  final DroneProtocolType protocol;
  final DroneTransportType transportType;

  // Network settings (UDP / TCP)
  final String host;
  final int port;
  final int localListenPort;

  // Serial settings (USB OTG)
  final int baudRate;

  // BLE settings
  final String bleServiceUuid;
  final String bleTxCharacteristicUuid;
  final String bleRxCharacteristicUuid;

  // MAVLink & telemetry settings
  final int targetSystemId;
  final int targetComponentId;
  final int telemetryRateHz;
  final ManualControlMethod manualControlMethod;
  final bool autoReconnect;

  // Camera stream settings
  final VideoStreamProtocol videoProtocol;
  final String videoStreamUrl;

  // Safety limits
  final double maxAltitudeMeters;
  final double geofenceRadiusMeters;
  final double minBatteryPercent;
  final double minBatteryVoltage;
  final int minGpsSatellites;
  final bool requireGpsForFlight;
  final int heartbeatTimeoutMs;

  const DroneHardwareConfig({
    this.manufacturer = 'Custom DIY',
    this.modelName = 'ArduCopter Quad',
    this.flightController = 'Pixhawk / ArduPilot',
    this.protocol = DroneProtocolType.mavlinkV2,
    this.transportType = DroneTransportType.usbSerial,
    this.host = '192.168.4.1',
    this.port = 14550,
    this.localListenPort = 14550,
    this.baudRate = 57600,
    this.bleServiceUuid = '6e400001-b5a3-f393-e0a9-e50e24dcca9e',
    this.bleTxCharacteristicUuid = '6e400002-b5a3-f393-e0a9-e50e24dcca9e',
    this.bleRxCharacteristicUuid = '6e400003-b5a3-f393-e0a9-e50e24dcca9e',
    this.targetSystemId = 1,
    this.targetComponentId = 1,
    this.telemetryRateHz = 4,
    this.manualControlMethod = ManualControlMethod.rcChannelsOverride,
    this.autoReconnect = true,
    this.videoProtocol = VideoStreamProtocol.rtsp,
    this.videoStreamUrl = '',
    this.maxAltitudeMeters = 60.0,
    this.geofenceRadiusMeters = 150.0,
    this.minBatteryPercent = 20.0,
    this.minBatteryVoltage = 10.5,
    this.minGpsSatellites = 6,
    this.requireGpsForFlight = true,
    this.heartbeatTimeoutMs = 3500,
  });

  DroneHardwareConfig copyWith({
    String? manufacturer,
    String? modelName,
    String? flightController,
    DroneProtocolType? protocol,
    DroneTransportType? transportType,
    String? host,
    int? port,
    int? localListenPort,
    int? baudRate,
    String? bleServiceUuid,
    String? bleTxCharacteristicUuid,
    String? bleRxCharacteristicUuid,
    int? targetSystemId,
    int? targetComponentId,
    int? telemetryRateHz,
    ManualControlMethod? manualControlMethod,
    bool? autoReconnect,
    VideoStreamProtocol? videoProtocol,
    String? videoStreamUrl,
    double? maxAltitudeMeters,
    double? geofenceRadiusMeters,
    double? minBatteryPercent,
    double? minBatteryVoltage,
    int? minGpsSatellites,
    bool? requireGpsForFlight,
    int? heartbeatTimeoutMs,
  }) {
    return DroneHardwareConfig(
      manufacturer: manufacturer ?? this.manufacturer,
      modelName: modelName ?? this.modelName,
      flightController: flightController ?? this.flightController,
      protocol: protocol ?? this.protocol,
      transportType: transportType ?? this.transportType,
      host: host ?? this.host,
      port: port ?? this.port,
      localListenPort: localListenPort ?? this.localListenPort,
      baudRate: baudRate ?? this.baudRate,
      bleServiceUuid: bleServiceUuid ?? this.bleServiceUuid,
      bleTxCharacteristicUuid:
          bleTxCharacteristicUuid ?? this.bleTxCharacteristicUuid,
      bleRxCharacteristicUuid:
          bleRxCharacteristicUuid ?? this.bleRxCharacteristicUuid,
      targetSystemId: targetSystemId ?? this.targetSystemId,
      targetComponentId: targetComponentId ?? this.targetComponentId,
      telemetryRateHz: telemetryRateHz ?? this.telemetryRateHz,
      manualControlMethod: manualControlMethod ?? this.manualControlMethod,
      autoReconnect: autoReconnect ?? this.autoReconnect,
      videoProtocol: videoProtocol ?? this.videoProtocol,
      videoStreamUrl: videoStreamUrl ?? this.videoStreamUrl,
      maxAltitudeMeters: maxAltitudeMeters ?? this.maxAltitudeMeters,
      geofenceRadiusMeters: geofenceRadiusMeters ?? this.geofenceRadiusMeters,
      minBatteryPercent: minBatteryPercent ?? this.minBatteryPercent,
      minBatteryVoltage: minBatteryVoltage ?? this.minBatteryVoltage,
      minGpsSatellites: minGpsSatellites ?? this.minGpsSatellites,
      requireGpsForFlight: requireGpsForFlight ?? this.requireGpsForFlight,
      heartbeatTimeoutMs: heartbeatTimeoutMs ?? this.heartbeatTimeoutMs,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'manufacturer': manufacturer,
        'modelName': modelName,
        'flightController': flightController,
        'protocol': protocol.name,
        'transportType': transportType.name,
        'host': host,
        'port': port,
        'localListenPort': localListenPort,
        'baudRate': baudRate,
        'bleServiceUuid': bleServiceUuid,
        'bleTxCharacteristicUuid': bleTxCharacteristicUuid,
        'bleRxCharacteristicUuid': bleRxCharacteristicUuid,
        'targetSystemId': targetSystemId,
        'targetComponentId': targetComponentId,
        'telemetryRateHz': telemetryRateHz,
        'manualControlMethod': manualControlMethod.name,
        'autoReconnect': autoReconnect,
        'videoProtocol': videoProtocol.name,
        'videoStreamUrl': videoStreamUrl,
        'maxAltitudeMeters': maxAltitudeMeters,
        'geofenceRadiusMeters': geofenceRadiusMeters,
        'minBatteryPercent': minBatteryPercent,
        'minBatteryVoltage': minBatteryVoltage,
        'minGpsSatellites': minGpsSatellites,
        'requireGpsForFlight': requireGpsForFlight,
        'heartbeatTimeoutMs': heartbeatTimeoutMs,
      };

  String toJsonString() => jsonEncode(toJson());

  factory DroneHardwareConfig.fromJson(Map<String, dynamic> json) {
    return DroneHardwareConfig(
      manufacturer: json['manufacturer'] as String? ?? 'Custom DIY',
      modelName: json['modelName'] as String? ?? 'ArduCopter Quad',
      flightController:
          json['flightController'] as String? ?? 'Pixhawk / ArduPilot',
      protocol: DroneProtocolType.values.firstWhere(
        (e) => e.name == json['protocol'],
        orElse: () => DroneProtocolType.mavlinkV2,
      ),
      transportType: DroneTransportType.values.firstWhere(
        (e) => e.name == json['transportType'],
        orElse: () => DroneTransportType.usbSerial,
      ),
      host: json['host'] as String? ?? '192.168.4.1',
      port: (json['port'] as num?)?.toInt() ?? 14550,
      localListenPort: (json['localListenPort'] as num?)?.toInt() ?? 14550,
      baudRate: (json['baudRate'] as num?)?.toInt() ?? 57600,
      bleServiceUuid: json['bleServiceUuid'] as String? ??
          '6e400001-b5a3-f393-e0a9-e50e24dcca9e',
      bleTxCharacteristicUuid: json['bleTxCharacteristicUuid'] as String? ??
          '6e400002-b5a3-f393-e0a9-e50e24dcca9e',
      bleRxCharacteristicUuid: json['bleRxCharacteristicUuid'] as String? ??
          '6e400003-b5a3-f393-e0a9-e50e24dcca9e',
      targetSystemId: (json['targetSystemId'] as num?)?.toInt() ?? 1,
      targetComponentId: (json['targetComponentId'] as num?)?.toInt() ?? 1,
      telemetryRateHz: (json['telemetryRateHz'] as num?)?.toInt() ?? 4,
      manualControlMethod: ManualControlMethod.values.firstWhere(
        (e) => e.name == json['manualControlMethod'],
        orElse: () => ManualControlMethod.rcChannelsOverride,
      ),
      autoReconnect: json['autoReconnect'] as bool? ?? true,
      videoProtocol: VideoStreamProtocol.values.firstWhere(
        (e) => e.name == json['videoProtocol'],
        orElse: () => VideoStreamProtocol.rtsp,
      ),
      videoStreamUrl: json['videoStreamUrl'] as String? ?? '',
      maxAltitudeMeters:
          (json['maxAltitudeMeters'] as num?)?.toDouble() ?? 60.0,
      geofenceRadiusMeters:
          (json['geofenceRadiusMeters'] as num?)?.toDouble() ?? 150.0,
      minBatteryPercent:
          (json['minBatteryPercent'] as num?)?.toDouble() ?? 20.0,
      minBatteryVoltage:
          (json['minBatteryVoltage'] as num?)?.toDouble() ?? 10.5,
      minGpsSatellites: (json['minGpsSatellites'] as num?)?.toInt() ?? 6,
      requireGpsForFlight: json['requireGpsForFlight'] as bool? ?? true,
      heartbeatTimeoutMs:
          (json['heartbeatTimeoutMs'] as num?)?.toInt() ?? 3500,
    );
  }

  factory DroneHardwareConfig.fromJsonString(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return DroneHardwareConfig.fromJson(decoded);
  }
}
