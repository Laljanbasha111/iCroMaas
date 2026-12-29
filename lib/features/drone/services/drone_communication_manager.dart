import 'dart:async';

import 'package:dart_mavlink/dialects/ardupilotmega.dart';
import 'package:flutter/foundation.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';
import 'dev_simulator_transport.dart';
import 'drone_connection_service.dart';
import 'mavlink_service.dart';

class DroneCommunicationManager {
  final MavlinkService _mavlinkService;

  final Map<DroneTransportType, DroneTransport> _transports =
      <DroneTransportType, DroneTransport>{
    DroneTransportType.usbSerial: UsbSerialDroneTransport(),
    DroneTransportType.udp: UdpMavlinkTransport(),
    DroneTransportType.tcp: TcpMavlinkTransport(),
    DroneTransportType.bluetoothBle: BleDroneTransport(),
    DroneTransportType.devSimulator: DevSimulatorTransport(),
  };

  final StreamController<DroneLinkStatus> _linkStatusController =
      StreamController<DroneLinkStatus>.broadcast();

  DroneHardwareConfig _config = const DroneHardwareConfig();
  DroneTransport? _activeTransport;
  DroneDiscoveredDevice? _lastDevice;
  DroneLinkStatus _linkStatus = DroneLinkStatus.disconnected;
  String? _lastLinkError;

  StreamSubscription<Uint8List>? _rxBytesSub;
  StreamSubscription<String>? _disconnectSub;
  StreamSubscription<void>? _heartbeatSub;

  Timer? _gcsHeartbeatTimer;
  Timer? _watchdogTimer;
  Timer? _manualControlTimer;
  Timer? _reconnectTimer;

  bool _manualControlEnabled = false;
  bool _dataStreamRequested = false;
  bool _isReconnecting = false;
  bool _disposed = false;

  // Normalized joystick targets [-1.0 .. 1.0]
  double _stickRoll = 0.0;
  double _stickPitch = 0.0;
  double _stickThrottle = 0.0;
  double _stickYaw = 0.0;

  DroneCommunicationManager({MavlinkService? mavlinkService})
      : _mavlinkService = mavlinkService ?? MavlinkService();

  MavlinkService get mavlink => _mavlinkService;
  DroneHardwareConfig get config => _config;
  DroneLinkStatus get linkStatus => _linkStatus;
  String? get lastLinkError => _lastLinkError;
  bool get manualControlEnabled => _manualControlEnabled;
  Stream<DroneLinkStatus> get linkStatusStream => _linkStatusController.stream;

  void updateConfig(DroneHardwareConfig newConfig) {
    _config = newConfig;
  }

  Future<List<DroneDiscoveredDevice>> scanDevices() async {
    final transport = _transports[_config.transportType]!;
    _setLinkStatus(DroneLinkStatus.scanning);
    try {
      final devices = await transport.scanDevices(_config);
      if (_activeTransport?.isConnected != true) {
        _setLinkStatus(DroneLinkStatus.disconnected);
      }
      return devices;
    } catch (e) {
      _lastLinkError = e.toString();
      if (_activeTransport?.isConnected != true) {
        _setLinkStatus(DroneLinkStatus.disconnected);
      }
      rethrow;
    }
  }

  Future<void> connect({DroneDiscoveredDevice? device}) async {
    await disconnect(releaseOverrides: false);

    _lastLinkError = null;
    _lastDevice = device;
    _dataStreamRequested = false;
    _setLinkStatus(DroneLinkStatus.connecting);

    final transport = _transports[_config.transportType]!;
    _mavlinkService.resetTelemetry(isSimulated: transport.isSimulated);

    try {
      await transport.connect(device, _config);
      _activeTransport = transport;

      _rxBytesSub = transport.incomingBytes.listen(
        _mavlinkService.feedBytes,
        onError: (Object err) {
          _handleLinkInterruption('Receive error: $err');
        },
      );

      _disconnectSub = transport.disconnectEvents.listen((reason) {
        _handleLinkInterruption(reason);
      });

      _heartbeatSub = _mavlinkService.aircraftHeartbeatStream.listen((_) {
        if (_disposed) return;
        if (_linkStatus != DroneLinkStatus.connected) {
          _setLinkStatus(DroneLinkStatus.connected);
        }
        if (!_dataStreamRequested) {
          _dataStreamRequested = true;
          _requestStreams();
        }
      });

      // Start sending 1 Hz GCS heartbeats so ArduPilot knows a GCS is present.
      _startGcsHeartbeatLoop();
      _startHeartbeatWatchdog();

      // Wait briefly for first real MAVLink HEARTBEAT from the flight controller,
      // instead of assuming the aircraft is connected just because a port opened.
      await _mavlinkService.aircraftHeartbeatStream.first.timeout(
        Duration(milliseconds: _config.heartbeatTimeoutMs.clamp(2000, 8000)),
        onTimeout: () {
          throw TimeoutException(
            'Port opened, but no MAVLink HEARTBEAT was received from the flight controller. '
            'Check baud rate (${_config.baudRate}), RX/TX wiring, and ArduPilot SERIAL/TELEM MAVLink settings.',
          );
        },
      );

      _setLinkStatus(DroneLinkStatus.connected);
    } catch (e) {
      _lastLinkError = e.toString();
      await disconnect(releaseOverrides: false);
      rethrow;
    }
  }

  Future<void> disconnect({bool releaseOverrides = true}) async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _isReconnecting = false;

    if (releaseOverrides &&
        _manualControlEnabled &&
        _activeTransport?.isConnected == true) {
      await setManualControlEnabled(false);
    } else {
      _stopManualControlLoop();
    }

    _gcsHeartbeatTimer?.cancel();
    _gcsHeartbeatTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;

    await _rxBytesSub?.cancel();
    _rxBytesSub = null;
    await _disconnectSub?.cancel();
    _disconnectSub = null;
    await _heartbeatSub?.cancel();
    _heartbeatSub = null;

    final transport = _activeTransport;
    _activeTransport = null;
    if (transport != null) {
      await transport.disconnect();
    }

    _mavlinkService.resetTelemetry(
      isSimulated: _config.transportType == DroneTransportType.devSimulator,
    );
    _setLinkStatus(DroneLinkStatus.disconnected);
  }

  void _startGcsHeartbeatLoop() {
    _gcsHeartbeatTimer?.cancel();
    _sendBytesSafe(_mavlinkService.buildGcsHeartbeat(_config));
    _gcsHeartbeatTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (_activeTransport?.isConnected == true) {
          _sendBytesSafe(_mavlinkService.buildGcsHeartbeat(_config));
        }
      },
    );
  }

  void _requestStreams() {
    _sendBytesSafe(_mavlinkService.buildRequestDataStream(_config));
  }

  void _startHeartbeatWatchdog() {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) {
        if (_disposed || _activeTransport == null) return;
        final lastHb = _mavlinkService.currentTelemetry.lastHeartbeatAt;
        if (lastHb == null) return;
        final elapsedMs = DateTime.now().difference(lastHb).inMilliseconds;
        if (elapsedMs > _config.heartbeatTimeoutMs &&
            _linkStatus == DroneLinkStatus.connected) {
          _handleLinkInterruption(
            'MAVLink heartbeat timeout (${(elapsedMs / 1000).toStringAsFixed(1)}s)',
          );
        }
      },
    );
  }

  void _handleLinkInterruption(String reason) {
    if (_disposed) return;
    _lastLinkError = reason;

    // SAFETY: Immediately stop transmitting manual joystick overrides when
    // telemetry link is lost so the flight controller's onboard GCS/RC
    // failsafe can engage without receiving stale stick packets.
    _stopManualControlLoop();

    if (_linkStatus == DroneLinkStatus.disconnected) return;
    _setLinkStatus(DroneLinkStatus.connectionLost);

    if (_config.autoReconnect &&
        !_isReconnecting &&
        _config.transportType != DroneTransportType.devSimulator) {
      _scheduleSafeReconnect();
    }
  }

  void _scheduleSafeReconnect() {
    _reconnectTimer?.cancel();
    _isReconnecting = true;
    _reconnectTimer = Timer(const Duration(seconds: 3), () async {
      if (_disposed || !_isReconnecting) return;
      _setLinkStatus(DroneLinkStatus.reconnecting);
      try {
        await connect(device: _lastDevice);
        _isReconnecting = false;
      } catch (e) {
        _isReconnecting = false;
        _lastLinkError = e.toString();
        _setLinkStatus(DroneLinkStatus.connectionLost);
      }
    });
  }

  /// Enables/disables real-time 20 Hz joystick transmission.
  Future<void> setManualControlEnabled(bool enabled) async {
    if (enabled == _manualControlEnabled) return;

    if (!enabled) {
      _stopManualControlLoop();
      // Release RC override channels back to any physical RC transmitter.
      if (_activeTransport?.isConnected == true &&
          _config.manualControlMethod ==
              ManualControlMethod.rcChannelsOverride) {
        await _sendBytesSafe(
          _mavlinkService.buildRcChannelsOverride(
            _config,
            roll: 0,
            pitch: 0,
            throttle: 0,
            yaw: 0,
            release: true,
          ),
        );
      }
      return;
    }

    if (_linkStatus != DroneLinkStatus.connected) {
      throw StateError('Cannot enable manual control without an active link.');
    }

    _manualControlEnabled = true;
    _manualControlTimer?.cancel();
    _manualControlTimer = Timer.periodic(
      const Duration(milliseconds: 50), // 20 Hz control loop
      (_) => _transmitManualSticks(),
    );
  }

  void updateStickInputs({
    double? roll,
    double? pitch,
    double? throttle,
    double? yaw,
  }) {
    if (roll != null) _stickRoll = roll.clamp(-1.0, 1.0);
    if (pitch != null) _stickPitch = pitch.clamp(-1.0, 1.0);
    if (throttle != null) _stickThrottle = throttle.clamp(-1.0, 1.0);
    if (yaw != null) _stickYaw = yaw.clamp(-1.0, 1.0);
  }

  void _transmitManualSticks() {
    if (!_manualControlEnabled || _linkStatus != DroneLinkStatus.connected) {
      return;
    }
    final bytes =
        _config.manualControlMethod == ManualControlMethod.rcChannelsOverride
            ? _mavlinkService.buildRcChannelsOverride(
                _config,
                roll: _stickRoll,
                pitch: _stickPitch,
                throttle: _stickThrottle,
                yaw: _stickYaw,
              )
            : _mavlinkService.buildManualControl(
                _config,
                roll: _stickRoll,
                pitch: _stickPitch,
                throttle: _stickThrottle,
                yaw: _stickYaw,
              );
    _sendBytesSafe(bytes);
  }

  void _stopManualControlLoop() {
    _manualControlEnabled = false;
    _manualControlTimer?.cancel();
    _manualControlTimer = null;
    _stickRoll = 0.0;
    _stickPitch = 0.0;
    _stickThrottle = 0.0;
    _stickYaw = 0.0;
  }

  Future<MavlinkCommandAckResult> sendCommandLong({
    required int command,
    double param1 = 0,
    double param2 = 0,
    double param3 = 0,
    double param4 = 0,
    double param5 = 0,
    double param6 = 0,
    double param7 = 0,
    int confirmation = 0,
  }) async {
    if (_linkStatus != DroneLinkStatus.connected ||
        _activeTransport?.isConnected != true) {
      throw StateError('Drone link is not active.');
    }

    final ackFuture = _mavlinkService.waitForCommandAck(command);
    final bytes = _mavlinkService.buildCommandLong(
      _config,
      command: command,
      param1: param1,
      param2: param2,
      param3: param3,
      param4: param4,
      param5: param5,
      param6: param6,
      param7: param7,
      confirmation: confirmation,
    );
    await _sendBytesSafe(bytes);
    return ackFuture;
  }

  Future<MavlinkCommandAckResult> armMotors({required bool arm}) {
    return sendCommandLong(
      command: mavCmdComponentArmDisarm,
      param1: arm ? 1.0 : 0.0,
      param2: 0.0,
    );
  }

  Future<MavlinkCommandAckResult> setCopterMode(int copterMode) {
    return sendCommandLong(
      command: mavCmdDoSetMode,
      param1: mavModeFlagCustomModeEnabled.toDouble(),
      param2: copterMode.toDouble(),
    );
  }

  Future<MavlinkCommandAckResult> takeoff({required double targetAltitudeMeters}) async {
    // ArduCopter requires GUIDED mode for MAV_CMD_NAV_TAKEOFF.
    if (_mavlinkService.currentTelemetry.customModeId != copterModeGuided) {
      final modeAck = await setCopterMode(copterModeGuided);
      if (!modeAck.isAccepted) {
        return modeAck;
      }
    }
    return sendCommandLong(
      command: mavCmdNavTakeoff,
      param7: targetAltitudeMeters,
    );
  }

  Future<MavlinkCommandAckResult> land() {
    return sendCommandLong(command: mavCmdNavLand);
  }

  Future<MavlinkCommandAckResult> returnToLaunch() {
    return sendCommandLong(command: mavCmdNavReturnToLaunch);
  }

  /// Hardware-supported emergency stop via MAVLink `MAV_CMD_DO_FLIGHTTERMINATION`
  /// (and force disarm `21196` only when explicit confirmation is supplied).
  Future<MavlinkCommandAckResult> emergencyStop() {
    _stopManualControlLoop();
    return sendCommandLong(
      command: mavCmdDoFlighttermination,
      param1: 1.0,
      confirmation: 1,
    );
  }

  Future<void> triggerCameraPhoto() async {
    // Send standard MAVLink camera capture command (no ACK required on some cameras).
    final bytes = _mavlinkService.buildCommandLong(
      _config,
      command: mavCmdDoDigicamControl,
      param5: 1.0, // Shoot
    );
    await _sendBytesSafe(bytes);
  }

  Future<void> setVideoRecording(bool start) async {
    final bytes = _mavlinkService.buildCommandLong(
      _config,
      command: start ? mavCmdVideoStartCapture : mavCmdVideoStopCapture,
    );
    await _sendBytesSafe(bytes);
  }

  Future<void> setGimbalPitchDeg(double pitchDeg) async {
    final bytes = _mavlinkService.buildCommandLong(
      _config,
      command: mavCmdDoMountControl,
      param1: pitchDeg.clamp(-90.0, 30.0),
      param2: 0.0,
      param3: 0.0,
      param7: 2.0, // MAV_MOUNT_MODE_MAVLINK_TARGETING
    );
    await _sendBytesSafe(bytes);
  }

  Future<void> _sendBytesSafe(Uint8List bytes) async {
    final transport = _activeTransport;
    if (transport == null || !transport.isConnected) return;
    try {
      await transport.sendBytes(bytes);
    } catch (e) {
      debugPrint('MAVLink send error: $e');
    }
  }

  void _setLinkStatus(DroneLinkStatus status) {
    if (_disposed || _linkStatus == status) return;
    _linkStatus = status;
    _linkStatusController.add(status);
  }

  Future<void> dispose() async {
    _disposed = true;
    await disconnect(releaseOverrides: true);
    for (final t in _transports.values) {
      await t.dispose();
    }
    await _linkStatusController.close();
    await _mavlinkService.dispose();
  }
}
