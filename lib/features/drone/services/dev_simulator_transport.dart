import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dart_mavlink/dialects/ardupilotmega.dart';
import 'package:dart_mavlink/mavlink.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';
import 'drone_connection_service.dart';

/// Clearly isolated Development / Simulator Mode transport.
///
/// Generates real MAVLink v2 packets locally for UI/bench testing when a
/// physical ArduPilot drone is unavailable. Every telemetry snapshot emitted
/// from this transport is flagged with `isSimulated = true`, and it is ONLY
/// active when the user explicitly selects `DroneTransportType.devSimulator`.
class DevSimulatorTransport implements DroneTransport {
  final StreamController<Uint8List> _bytesController =
      StreamController<Uint8List>.broadcast();
  final StreamController<String> _disconnectController =
      StreamController<String>.broadcast();

  final MavlinkParser _rxParser = MavlinkParser(MavlinkDialectArdupilotmega());
  StreamSubscription<MavlinkFrame>? _rxSub;
  Timer? _telemetryTimer;

  bool _connected = false;
  int _seq = 0;

  // Simulated vehicle physics state
  bool _armed = false;
  int _customMode = copterModeStabilize;
  double _lat = 15.8281;
  double _lon = 78.0373;
  final double _homeLat = 15.8281;
  final double _homeLon = 78.0373;
  double _relAlt = 0.0;
  double _targetAlt = 0.0;
  double _headingDeg = 0.0;
  double _pitchDeg = 0.0;
  double _rollDeg = 0.0;
  double _groundSpeed = 0.0;
  double _climbRate = 0.0;
  double _batteryPct = 94.0;
  double _batteryVoltage = 16.4;

  // Incoming manual control normalized [-1, 1]
  double _stickThrottle = 0.0;
  double _stickYaw = 0.0;
  double _stickPitch = 0.0;
  double _stickRoll = 0.0;

  @override
  DroneTransportType get transportType => DroneTransportType.devSimulator;

  @override
  bool get isSimulated => true;

  @override
  bool get isConnected => _connected;

  @override
  Stream<Uint8List> get incomingBytes => _bytesController.stream;

  @override
  Stream<String> get disconnectEvents => _disconnectController.stream;

  @override
  Future<List<DroneDiscoveredDevice>> scanDevices(
    DroneHardwareConfig config,
  ) async {
    return const <DroneDiscoveredDevice>[
      DroneDiscoveredDevice(
        id: 'dev_simulator:1',
        name: 'DEV SIMULATOR (Virtual ArduCopter)',
        transportType: DroneTransportType.devSimulator,
        subtitle: 'Simulated MAVLink v2 aircraft — NOT physical hardware',
      ),
    ];
  }

  @override
  Future<void> connect(
    DroneDiscoveredDevice? device,
    DroneHardwareConfig config,
  ) async {
    await disconnect();
    _rxSub = _rxParser.stream.listen(_handleIncomingGcsFrame);
    _connected = true;

    _telemetryTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _tickAndEmitTelemetry(),
    );
    _emitStatusText(mavSeverityNotice, '[SIM] Virtual ArduCopter ready');
  }

  void _handleIncomingGcsFrame(MavlinkFrame frame) {
    final msg = frame.message;
    if (msg is CommandLong) {
      _handleCommandLong(msg);
    } else if (msg is RcChannelsOverride) {
      // Map PWM [1000..2000] -> [-1..1]
      if (msg.chan1Raw >= 1000 && msg.chan1Raw <= 2000) {
        _stickRoll = (msg.chan1Raw - 1500) / 500.0;
      }
      if (msg.chan2Raw >= 1000 && msg.chan2Raw <= 2000) {
        _stickPitch = (1500 - msg.chan2Raw) / 500.0;
      }
      if (msg.chan3Raw >= 1000 && msg.chan3Raw <= 2000) {
        _stickThrottle = (msg.chan3Raw - 1500) / 500.0;
      }
      if (msg.chan4Raw >= 1000 && msg.chan4Raw <= 2000) {
        _stickYaw = (msg.chan4Raw - 1500) / 500.0;
      }
      if (msg.chan1Raw == 0 &&
          msg.chan2Raw == 0 &&
          msg.chan3Raw == 0 &&
          msg.chan4Raw == 0) {
        _stickRoll = 0;
        _stickPitch = 0;
        _stickThrottle = 0;
        _stickYaw = 0;
      }
    } else if (msg is ManualControl) {
      _stickPitch = msg.x / 1000.0;
      _stickRoll = msg.y / 1000.0;
      _stickThrottle = (msg.z - 500) / 500.0;
      _stickYaw = msg.r / 1000.0;
    }
  }

  void _handleCommandLong(CommandLong cmd) {
    int result = mavResultAccepted;
    if (cmd.command == mavCmdComponentArmDisarm) {
      final arm = cmd.param1 >= 0.5;
      if (!arm && _relAlt > 0.3 && cmd.param2 != 21196.0) {
        result = mavResultTemporarilyRejected;
        _emitStatusText(mavSeverityWarning, '[SIM] Land before disarming');
      } else {
        _armed = arm;
        if (!arm) {
          _relAlt = 0;
          _targetAlt = 0;
          _groundSpeed = 0;
        }
        _emitStatusText(
          mavSeverityNotice,
          _armed ? '[SIM] Armed' : '[SIM] Disarmed',
        );
      }
    } else if (cmd.command == mavCmdDoSetMode) {
      _customMode = cmd.param2.round();
      _emitStatusText(mavSeverityInfo, '[SIM] Flight mode changed');
    } else if (cmd.command == mavCmdNavTakeoff) {
      if (!_armed) {
        result = mavResultTemporarilyRejected;
      } else {
        _customMode = copterModeGuided;
        _targetAlt = cmd.param7 > 0 ? cmd.param7 : 5.0;
        _emitStatusText(
          mavSeverityNotice,
          '[SIM] Takeoff to ${_targetAlt.toStringAsFixed(1)}m',
        );
      }
    } else if (cmd.command == mavCmdNavLand) {
      _customMode = copterModeLand;
      _targetAlt = 0.0;
      _emitStatusText(mavSeverityNotice, '[SIM] Auto landing');
    } else if (cmd.command == mavCmdNavReturnToLaunch) {
      _customMode = copterModeRtl;
      _emitStatusText(mavSeverityNotice, '[SIM] Returning to Launch');
    } else if (cmd.command == mavCmdDoFlighttermination) {
      _armed = false;
      _relAlt = 0;
      _targetAlt = 0;
      _emitStatusText(mavSeverityCritical, '[SIM] Emergency termination');
    }

    _emitMavlink(
      CommandAck(
        command: cmd.command,
        result: result,
        progress: 100,
        resultParam2: 0,
        targetSystem: 255,
        targetComponent: 190,
      ),
    );
  }

  void _tickAndEmitTelemetry() {
    if (!_connected) return;
    const dt = 0.2;

    if (_armed) {
      if (_customMode == copterModeRtl) {
        final dLat = _homeLat - _lat;
        final dLon = _homeLon - _lon;
        final dist = math.sqrt(dLat * dLat + dLon * dLon);
        if (dist > 0.00002) {
          _lat += dLat * 0.12;
          _lon += dLon * 0.12;
          _groundSpeed = 4.2;
        } else {
          _targetAlt = 0.0;
          _groundSpeed = 0.0;
          if (_relAlt <= 0.15) {
            _relAlt = 0.0;
            _armed = false;
          }
        }
      } else if (_customMode == copterModeLand) {
        _targetAlt = 0.0;
        _groundSpeed = 0.0;
        if (_relAlt <= 0.15) {
          _relAlt = 0.0;
          _armed = false;
        }
      } else {
        // Apply stick velocities
        if (_stickThrottle.abs() > 0.08) {
          _targetAlt = (_targetAlt + _stickThrottle * 2.5 * dt).clamp(0.0, 120.0);
        }
        _headingDeg = (_headingDeg + _stickYaw * 60.0 * dt) % 360.0;
        if (_headingDeg < 0) _headingDeg += 360.0;

        final headingRad = _headingDeg * math.pi / 180.0;
        final fwd = _stickPitch * 5.0; // m/s
        final right = _stickRoll * 5.0; // m/s
        final vx = fwd * math.cos(headingRad) - right * math.sin(headingRad);
        final vy = fwd * math.sin(headingRad) + right * math.cos(headingRad);
        _lat += (vx * dt) / 111111.0;
        _lon += (vy * dt) / (111111.0 * math.cos(_lat * math.pi / 180.0));
        _groundSpeed = math.sqrt(vx * vx + vy * vy);
        _pitchDeg = -_stickPitch * 15.0;
        _rollDeg = _stickRoll * 15.0;
      }

      final altDiff = _targetAlt - _relAlt;
      _climbRate = (altDiff * 1.4).clamp(-3.0, 3.0);
      _relAlt = (_relAlt + _climbRate * dt).clamp(0.0, 150.0);
      _batteryPct = (_batteryPct - 0.015).clamp(0.0, 100.0);
      _batteryVoltage = 12.8 + (_batteryPct / 100.0) * 4.0;
    } else {
      _climbRate = 0.0;
      _groundSpeed = 0.0;
      _pitchDeg = 0.0;
      _rollDeg = 0.0;
    }

    final baseMode = mavModeFlagCustomModeEnabled |
        (_armed ? mavModeFlagSafetyArmed : 0);

    _emitMavlink(
      Heartbeat(
        customMode: _customMode,
        type: 2, // MAV_TYPE_QUADROTOR
        autopilot: 3, // MAV_AUTOPILOT_ARDUPILOTMEGA
        baseMode: baseMode,
        systemStatus: _armed ? 4 : 3,
        mavlinkVersion: 3,
      ),
    );

    _emitMavlink(
      SysStatus(
        onboardControlSensorsPresent: 0,
        onboardControlSensorsEnabled: 0,
        onboardControlSensorsHealth: 0,
        load: 210,
        voltageBattery: (_batteryVoltage * 1000).round(),
        currentBattery: _armed ? 1450 : 120,
        dropRateComm: 0,
        errorsComm: 0,
        errorsCount1: 0,
        errorsCount2: 0,
        errorsCount3: 0,
        errorsCount4: 0,
        batteryRemaining: _batteryPct.round(),
        onboardControlSensorsPresentExtended: 0,
        onboardControlSensorsEnabledExtended: 0,
        onboardControlSensorsHealthExtended: 0,
      ),
    );

    _emitMavlink(
      GpsRawInt(
        timeUsec: DateTime.now().microsecondsSinceEpoch,
        lat: (_lat * 1e7).round(),
        lon: (_lon * 1e7).round(),
        alt: ((50.0 + _relAlt) * 1000).round(),
        eph: 95,
        epv: 130,
        vel: (_groundSpeed * 100).round(),
        cog: (_headingDeg * 100).round(),
        fixType: 3,
        satellitesVisible: 14,
        altEllipsoid: ((50.0 + _relAlt) * 1000).round(),
        hAcc: 0,
        vAcc: 0,
        velAcc: 0,
        hdgAcc: 0,
        yaw: 0,
      ),
    );

    _emitMavlink(
      GlobalPositionInt(
        timeBootMs: DateTime.now().millisecondsSinceEpoch & 0xFFFFFFFF,
        lat: (_lat * 1e7).round(),
        lon: (_lon * 1e7).round(),
        alt: ((50.0 + _relAlt) * 1000).round(),
        relativeAlt: (_relAlt * 1000).round(),
        vx: 0,
        vy: 0,
        vz: (-_climbRate * 100).round(),
        hdg: (_headingDeg * 100).round(),
      ),
    );

    _emitMavlink(
      Attitude(
        timeBootMs: DateTime.now().millisecondsSinceEpoch & 0xFFFFFFFF,
        roll: _rollDeg * math.pi / 180.0,
        pitch: _pitchDeg * math.pi / 180.0,
        yaw: _headingDeg * math.pi / 180.0,
        rollspeed: 0,
        pitchspeed: 0,
        yawspeed: 0,
      ),
    );

    _emitMavlink(
      VfrHud(
        airspeed: _groundSpeed,
        groundspeed: _groundSpeed,
        alt: _relAlt,
        climb: _climbRate,
        heading: _headingDeg.round(),
        throttle: _armed ? 48 : 0,
      ),
    );

    _emitMavlink(
      HomePosition(
        latitude: (_homeLat * 1e7).round(),
        longitude: (_homeLon * 1e7).round(),
        altitude: 50000,
        x: 0,
        y: 0,
        z: 0,
        q: const <double>[1, 0, 0, 0],
        approachX: 0,
        approachY: 0,
        approachZ: 0,
        timeUsec: DateTime.now().microsecondsSinceEpoch,
      ),
    );
  }

  void _emitStatusText(int severity, String text) {
    final codeUnits = List<int>.filled(50, 0);
    final raw = text.codeUnits;
    for (int i = 0; i < raw.length && i < 50; i++) {
      codeUnits[i] = raw[i];
    }
    _emitMavlink(
      Statustext(
        severity: severity,
        text: codeUnits,
        id: 0,
        chunkSeq: 0,
      ),
    );
  }

  void _emitMavlink(MavlinkMessage msg) {
    if (!_connected) return;
    final frame = MavlinkFrame.v2(_seq & 0xFF, 1, 1, msg);
    _seq = (_seq + 1) & 0xFF;
    _bytesController.add(frame.serialize());
  }

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (!_connected) return;
    _rxParser.parse(bytes);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    await _rxSub?.cancel();
    _rxSub = null;
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _bytesController.close();
    await _disconnectController.close();
  }
}
