import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_mavlink/dialects/ardupilotmega.dart';
import 'package:dart_mavlink/mavlink.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';

class MavlinkCommandAckResult {
  final int command;
  final int result;

  const MavlinkCommandAckResult({
    required this.command,
    required this.result,
  });

  bool get isAccepted => result == mavResultAccepted;

  String get resultLabel {
    switch (result) {
      case mavResultAccepted:
        return 'Accepted';
      case mavResultTemporarilyRejected:
        return 'Temporarily Rejected';
      case mavResultDenied:
        return 'Denied';
      case mavResultUnsupported:
        return 'Unsupported';
      case mavResultFailed:
        return 'Failed';
      case mavResultInProgress:
        return 'In Progress';
      case mavResultCancelled:
        return 'Cancelled';
      default:
        return 'Code $result';
    }
  }
}

class MavlinkService {
  static const int gcsSystemId = 255;
  static const int gcsComponentId = 190;

  final MavlinkParser _parser = MavlinkParser(MavlinkDialectArdupilotmega());
  final StreamController<DroneTelemetry> _telemetryController =
      StreamController<DroneTelemetry>.broadcast();
  final StreamController<DroneStatusMessage> _statusTextController =
      StreamController<DroneStatusMessage>.broadcast();
  final StreamController<MavlinkCommandAckResult> _ackController =
      StreamController<MavlinkCommandAckResult>.broadcast();
  final StreamController<void> _heartbeatController =
      StreamController<void>.broadcast();

  final Map<int, Completer<MavlinkCommandAckResult>> _pendingAcks =
      <int, Completer<MavlinkCommandAckResult>>{};

  StreamSubscription<MavlinkFrame>? _parserSub;
  DroneTelemetry _telemetry = const DroneTelemetry();
  int _txSequence = 0;

  Stream<DroneTelemetry> get telemetryStream => _telemetryController.stream;
  Stream<DroneStatusMessage> get statusTextStream =>
      _statusTextController.stream;
  Stream<MavlinkCommandAckResult> get ackStream => _ackController.stream;
  Stream<void> get aircraftHeartbeatStream => _heartbeatController.stream;
  DroneTelemetry get currentTelemetry => _telemetry;

  MavlinkService() {
    _parserSub = _parser.stream.listen(_handleFrame);
  }

  void resetTelemetry({required bool isSimulated}) {
    _telemetry = DroneTelemetry(isSimulated: isSimulated);
    for (final c in _pendingAcks.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('MAVLink connection reset'));
      }
    }
    _pendingAcks.clear();
    _telemetryController.add(_telemetry);
  }

  void feedBytes(Uint8List data) {
    if (data.isEmpty) return;
    _parser.parse(data);
  }

  void _handleFrame(MavlinkFrame frame) {
    final msg = frame.message;
    final now = DateTime.now();

    if (msg is Heartbeat) {
      // Ignore our own / other GCS heartbeats.
      if (msg.type == mavTypeGcs) return;

      final armed = (msg.baseMode & mavModeFlagSafetyArmed) != 0;
      final modeName = arducopterModeName(msg.customMode);
      DateTime? armedSince = _telemetry.armedSince;
      Duration flightDuration = _telemetry.flightDuration;
      if (armed && armedSince == null) {
        armedSince = now;
        flightDuration = Duration.zero;
      } else if (armed && armedSince != null) {
        flightDuration = now.difference(armedSince);
      } else if (!armed) {
        armedSince = null;
      }

      _telemetry = _telemetry.copyWith(
        systemId: frame.systemId,
        componentId: frame.componentId,
        vehicleType: msg.type,
        autopilotType: msg.autopilot,
        isArmed: armed,
        flightMode: modeName,
        customModeId: msg.customMode,
        systemStatus: msg.systemStatus,
        lastHeartbeatAt: now,
        lastTelemetryAt: now,
        armedSince: armedSince,
        clearArmedSince: !armed,
        flightDuration: flightDuration,
      );
      _heartbeatController.add(null);
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is SysStatus) {
      final voltage =
          msg.voltageBattery == 0xFFFF ? null : msg.voltageBattery / 1000.0;
      final current =
          msg.currentBattery < 0 ? null : msg.currentBattery / 100.0;
      final batteryPct =
          msg.batteryRemaining < 0 ? null : msg.batteryRemaining.toDouble();
      final dropPct = msg.dropRateComm / 100.0;

      _telemetry = _telemetry.copyWith(
        batteryVoltage: voltage ?? _telemetry.batteryVoltage,
        batteryCurrentAmps: current ?? _telemetry.batteryCurrentAmps,
        batteryPercent: batteryPct ?? _telemetry.batteryPercent,
        packetDropPercent: dropPct,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is BatteryStatus) {
      double? voltage;
      double totalMv = 0;
      int validCells = 0;
      for (final cellMv in msg.voltages) {
        if (cellMv > 0 && cellMv != 0xFFFF && cellMv != -1) {
          totalMv += cellMv;
          validCells++;
        }
      }
      if (validCells > 0) {
        voltage = totalMv / 1000.0;
      }
      final batteryPct =
          msg.batteryRemaining < 0 ? null : msg.batteryRemaining.toDouble();
      final current =
          msg.currentBattery < 0 ? null : msg.currentBattery / 100.0;

      _telemetry = _telemetry.copyWith(
        batteryVoltage: voltage ?? _telemetry.batteryVoltage,
        batteryPercent: batteryPct ?? _telemetry.batteryPercent,
        batteryCurrentAmps: current ?? _telemetry.batteryCurrentAmps,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is GpsRawInt) {
      final hasCoords = msg.lat != 0 || msg.lon != 0;
      final sats = msg.satellitesVisible == 255 ? null : msg.satellitesVisible;
      final hdop = msg.eph == 0xFFFF ? null : msg.eph / 100.0;
      final groundSpeed = msg.vel == 0xFFFF ? null : msg.vel / 100.0;

      _telemetry = _telemetry.copyWith(
        gpsFixType: msg.fixType,
        gpsSatellites: sats,
        hdop: hdop ?? _telemetry.hdop,
        latitude: (msg.fixType >= 2 && hasCoords)
            ? msg.lat / 1e7
            : _telemetry.latitude,
        longitude: (msg.fixType >= 2 && hasCoords)
            ? msg.lon / 1e7
            : _telemetry.longitude,
        gpsAltitudeMslMeters:
            msg.fixType >= 3 ? msg.alt / 1000.0 : _telemetry.gpsAltitudeMslMeters,
        groundSpeedMs: groundSpeed ?? _telemetry.groundSpeedMs,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is GlobalPositionInt) {
      final hasCoords = msg.lat != 0 || msg.lon != 0;
      final heading = msg.hdg == 0xFFFF ? null : msg.hdg / 100.0;
      final vx = msg.vx / 100.0;
      final vy = msg.vy / 100.0;
      final computedGroundSpeed = math.sqrt(vx * vx + vy * vy);

      _telemetry = _telemetry.copyWith(
        latitude: hasCoords ? msg.lat / 1e7 : _telemetry.latitude,
        longitude: hasCoords ? msg.lon / 1e7 : _telemetry.longitude,
        gpsAltitudeMslMeters: msg.alt / 1000.0,
        relativeAltitudeMeters: msg.relativeAlt / 1000.0,
        headingDeg: heading ?? _telemetry.headingDeg,
        groundSpeedMs:
            computedGroundSpeed > 0 ? computedGroundSpeed : _telemetry.groundSpeedMs,
        climbRateMs: -msg.vz / 100.0,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is VfrHud) {
      _telemetry = _telemetry.copyWith(
        airSpeedMs: msg.airspeed,
        groundSpeedMs: msg.groundspeed,
        climbRateMs: msg.climb,
        headingDeg: msg.heading.toDouble(),
        throttlePercent: msg.throttle,
        relativeAltitudeMeters: _telemetry.relativeAltitudeMeters ?? msg.alt,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is Attitude) {
      const radToDeg = 180.0 / math.pi;
      var yawDeg = msg.yaw * radToDeg;
      if (yawDeg < 0) yawDeg += 360.0;
      _telemetry = _telemetry.copyWith(
        rollDeg: msg.roll * radToDeg,
        pitchDeg: msg.pitch * radToDeg,
        yawDeg: yawDeg,
        headingDeg: _telemetry.headingDeg ?? yawDeg,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is RadioStatus) {
      final rssi = msg.rssi == 255 ? null : msg.rssi;
      final remRssi = msg.remrssi == 255 ? null : msg.remrssi;
      double? quality;
      if (rssi != null) {
        // SiK radios report RSSI in [0..254]; map conservatively to 0..100%.
        quality = ((rssi / 254.0) * 100.0).clamp(0.0, 100.0);
      }
      _telemetry = _telemetry.copyWith(
        rssi: rssi,
        remoteRssi: remRssi,
        linkQualityPercent: quality ?? _telemetry.linkQualityPercent,
        lastTelemetryAt: now,
      );
      _telemetryController.add(_telemetry);
      return;
    }

    if (msg is HomePosition) {
      if (msg.latitude != 0 || msg.longitude != 0) {
        _telemetry = _telemetry.copyWith(
          homeLatitude: msg.latitude / 1e7,
          homeLongitude: msg.longitude / 1e7,
          homeAltitudeMeters: msg.altitude / 1000.0,
          lastTelemetryAt: now,
        );
        _telemetryController.add(_telemetry);
      }
      return;
    }

    if (msg is Statustext) {
      final end = msg.text.indexOf(0);
      final rawCodes = end == -1 ? msg.text : msg.text.sublist(0, end);
      final text = String.fromCharCodes(
        rawCodes.where((c) => c >= 32 && c <= 126),
      ).trim();
      if (text.isNotEmpty) {
        _statusTextController.add(
          DroneStatusMessage(
            severity: msg.severity,
            text: text,
            timestamp: now,
          ),
        );
      }
      return;
    }

    if (msg is CommandAck) {
      final ack = MavlinkCommandAckResult(
        command: msg.command,
        result: msg.result,
      );
      _ackController.add(ack);
      final pending = _pendingAcks.remove(msg.command);
      if (pending != null && !pending.isCompleted) {
        pending.complete(ack);
      }
    }
  }

  Uint8List packMessage(
    MavlinkMessage message,
    DroneHardwareConfig config,
  ) {
    final seq = _txSequence;
    _txSequence = (_txSequence + 1) & 0xFF;
    final frame = config.protocol == DroneProtocolType.mavlinkV1
        ? MavlinkFrame.v1(seq, gcsSystemId, gcsComponentId, message)
        : MavlinkFrame.v2(seq, gcsSystemId, gcsComponentId, message);
    return frame.serialize();
  }

  Uint8List buildGcsHeartbeat(DroneHardwareConfig config) {
    return packMessage(
      Heartbeat(
        customMode: 0,
        type: mavTypeGcs,
        autopilot: mavAutopilotInvalid,
        baseMode: 0,
        systemStatus: 0,
        mavlinkVersion: 3,
      ),
      config,
    );
  }

  Uint8List buildRequestDataStream(DroneHardwareConfig config) {
    return packMessage(
      RequestDataStream(
        reqMessageRate: config.telemetryRateHz.clamp(1, 20),
        targetSystem: _telemetry.systemId,
        targetComponent: _telemetry.componentId,
        reqStreamId: mavDataStreamAll,
        startStop: 1,
      ),
      config,
    );
  }

  Uint8List buildCommandLong(
    DroneHardwareConfig config, {
    required int command,
    double param1 = 0,
    double param2 = 0,
    double param3 = 0,
    double param4 = 0,
    double param5 = 0,
    double param6 = 0,
    double param7 = 0,
    int confirmation = 0,
  }) {
    return packMessage(
      CommandLong(
        param1: param1,
        param2: param2,
        param3: param3,
        param4: param4,
        param5: param5,
        param6: param6,
        param7: param7,
        command: command,
        targetSystem: _telemetry.systemId,
        targetComponent: _telemetry.componentId,
        confirmation: confirmation,
      ),
      config,
    );
  }

  /// Registers a command ack waiter before sending [command].
  Future<MavlinkCommandAckResult> waitForCommandAck(
    int command, {
    Duration timeout = const Duration(seconds: 4),
  }) {
    final prev = _pendingAcks.remove(command);
    if (prev != null && !prev.isCompleted) {
      prev.completeError(StateError('Superseded by newer command $command'));
    }
    final completer = Completer<MavlinkCommandAckResult>();
    _pendingAcks[command] = completer;
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pendingAcks.remove(command);
        throw TimeoutException(
          'No MAVLink COMMAND_ACK received for command $command',
          timeout,
        );
      },
    );
  }

  /// Builds `RC_CHANNELS_OVERRIDE` (ArduPilot channels 1..4: Roll, Pitch, Throttle, Yaw).
  /// Normalized inputs are in `[-1.0, 1.0]`.
  /// When [release] is true, sends `0` on channels 1..4 to hand control back to RC radio.
  Uint8List buildRcChannelsOverride(
    DroneHardwareConfig config, {
    required double roll,
    required double pitch,
    required double throttle,
    required double yaw,
    bool release = false,
  }) {
    int toPwm(double v, {bool invert = false}) {
      final clamped = (invert ? -v : v).clamp(-1.0, 1.0);
      return (1500 + clamped * 500).round().clamp(1000, 2000);
    }

    final c1 = release ? 0 : toPwm(roll);
    // Standard Mode 2 RC pitch: forward stick -> lower PWM (~1000), backward -> ~2000.
    final c2 = release ? 0 : toPwm(pitch, invert: true);
    final c3 = release ? 0 : toPwm(throttle);
    final c4 = release ? 0 : toPwm(yaw);
    const ignore = 0xFFFF;

    return packMessage(
      RcChannelsOverride(
        chan1Raw: c1,
        chan2Raw: c2,
        chan3Raw: c3,
        chan4Raw: c4,
        chan5Raw: ignore,
        chan6Raw: ignore,
        chan7Raw: ignore,
        chan8Raw: ignore,
        targetSystem: _telemetry.systemId,
        targetComponent: _telemetry.componentId,
        chan9Raw: ignore,
        chan10Raw: ignore,
        chan11Raw: ignore,
        chan12Raw: ignore,
        chan13Raw: ignore,
        chan14Raw: ignore,
        chan15Raw: ignore,
        chan16Raw: ignore,
        chan17Raw: ignore,
        chan18Raw: ignore,
      ),
      config,
    );
  }

  /// Builds `MANUAL_CONTROL` with standard MAVLink axis range `[-1000..1000]`
  /// and `z` thrust in `[0..1000]` (`500` = neutral hover).
  Uint8List buildManualControl(
    DroneHardwareConfig config, {
    required double roll,
    required double pitch,
    required double throttle,
    required double yaw,
  }) {
    int scaleSigned(double v) => (v.clamp(-1.0, 1.0) * 1000).round();
    final zThrust = ((throttle.clamp(-1.0, 1.0) + 1.0) * 500).round().clamp(0, 1000);

    return packMessage(
      ManualControl(
        x: scaleSigned(pitch),
        y: scaleSigned(roll),
        z: zThrust,
        r: scaleSigned(yaw),
        buttons: 0,
        target: _telemetry.systemId,
        buttons2: 0,
        enabledExtensions: 0,
        s: 0,
        t: 0,
        aux1: 0,
        aux2: 0,
        aux3: 0,
        aux4: 0,
        aux5: 0,
        aux6: 0,
      ),
      config,
    );
  }

  static String arducopterModeName(int customMode) {
    switch (customMode) {
      case copterModeStabilize:
        return 'STABILIZE';
      case copterModeAcro:
        return 'ACRO';
      case copterModeAltHold:
        return 'ALT_HOLD';
      case copterModeAuto:
        return 'AUTO';
      case copterModeGuided:
        return 'GUIDED';
      case copterModeLoiter:
        return 'LOITER';
      case copterModeRtl:
        return 'RTL';
      case copterModeCircle:
        return 'CIRCLE';
      case copterModeLand:
        return 'LAND';
      case copterModeDrift:
        return 'DRIFT';
      case copterModeSport:
        return 'SPORT';
      case copterModeFlip:
        return 'FLIP';
      case copterModeAutotune:
        return 'AUTOTUNE';
      case copterModePoshold:
        return 'POSHOLD';
      case copterModeBrake:
        return 'BRAKE';
      case copterModeThrow:
        return 'THROW';
      case copterModeSmartRtl:
        return 'SMART_RTL';
      case copterModeGuidedNogps:
        return 'GUIDED_NOGPS';
      case copterModeFlowhold:
        return 'FLOWHOLD';
      default:
        return 'MODE_$customMode';
    }
  }

  Future<void> dispose() async {
    await _parserSub?.cancel();
    await _telemetryController.close();
    await _statusTextController.close();
    await _ackController.close();
    await _heartbeatController.close();
  }
}
