import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';
import '../services/drone_communication_manager.dart';
import '../services/drone_safety_manager.dart';
import 'drone_telemetry_provider.dart';

class DroneControlProvider extends ChangeNotifier {
  static const String _configPrefKey = 'icromaas_drone_hardware_config_v1';

  final DroneCommunicationManager _commManager;
  final DroneTelemetryProvider _telemetryProvider;
  final DroneSafetyManager _safetyManager;

  DroneHardwareConfig _config = const DroneHardwareConfig();
  List<DroneDiscoveredDevice> _discoveredDevices =
      const <DroneDiscoveredDevice>[];
  DroneDiscoveredDevice? _selectedDevice;

  bool _isScanning = false;
  bool _isBusy = false;
  bool _isRecordingVideo = false;
  double _gimbalPitchDeg = 0.0;
  String? _lastError;
  String? _lastActionStatus;

  // Current stick values [-1..1] for UI feedback
  double _leftStickX = 0.0; // Yaw
  double _leftStickY = 0.0; // Throttle / Alt
  double _rightStickX = 0.0; // Roll (Left/Right)
  double _rightStickY = 0.0; // Pitch (Forward/Backward)

  DroneControlProvider({
    required DroneCommunicationManager communicationManager,
    required DroneTelemetryProvider telemetryProvider,
    DroneSafetyManager safetyManager = const DroneSafetyManager(),
  })  : _commManager = communicationManager,
        _telemetryProvider = telemetryProvider,
        _safetyManager = safetyManager {
    _loadConfig();
  }

  DroneHardwareConfig get config => _config;
  List<DroneDiscoveredDevice> get discoveredDevices => _discoveredDevices;
  DroneDiscoveredDevice? get selectedDevice => _selectedDevice;
  bool get isScanning => _isScanning;
  bool get isBusy => _isBusy;
  bool get isRecordingVideo => _isRecordingVideo;
  bool get manualControlEnabled => _commManager.manualControlEnabled;
  double get gimbalPitchDeg => _gimbalPitchDeg;
  String? get lastError => _lastError;
  String? get lastActionStatus => _lastActionStatus;

  double get leftStickX => _leftStickX;
  double get leftStickY => _leftStickY;
  double get rightStickX => _rightStickX;
  double get rightStickY => _rightStickY;

  Future<void> _loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_configPrefKey);
      if (raw != null && raw.isNotEmpty) {
        _config = DroneHardwareConfig.fromJsonString(raw);
        _commManager.updateConfig(_config);
        _telemetryProvider.refreshSafetyEvaluation(_config);
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Failed to load drone config: $e');
    }
  }

  Future<void> updateConfig(DroneHardwareConfig newConfig) async {
    final transportChanged = newConfig.transportType != _config.transportType;
    _config = newConfig;
    _commManager.updateConfig(newConfig);
    _telemetryProvider.refreshSafetyEvaluation(newConfig);
    if (transportChanged) {
      _discoveredDevices = const <DroneDiscoveredDevice>[];
      _selectedDevice = null;
    }
    notifyListeners();

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_configPrefKey, newConfig.toJsonString());
    } catch (e) {
      debugPrint('Failed to save drone config: $e');
    }
  }

  void selectDevice(DroneDiscoveredDevice? device) {
    _selectedDevice = device;
    notifyListeners();
  }

  void clearError() {
    _lastError = null;
    notifyListeners();
  }

  Future<void> scanDevices() async {
    _isScanning = true;
    _lastError = null;
    notifyListeners();
    try {
      final list = await _commManager.scanDevices();
      _discoveredDevices = list;
      if (list.isNotEmpty &&
          (_selectedDevice == null ||
              !list.any((d) => d.id == _selectedDevice!.id))) {
        _selectedDevice = list.first;
      }
      _lastActionStatus = list.isEmpty
          ? 'No ${_config.transportType.label} devices found.'
          : 'Found ${list.length} device(s).';
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _isScanning = false;
      notifyListeners();
    }
  }

  Future<bool> connect({DroneDiscoveredDevice? device}) async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      final target = device ?? _selectedDevice;
      await _commManager.connect(device: target);
      _selectedDevice = target;
      _lastActionStatus = _config.transportType.isPhysical
          ? 'Connected to physical MAVLink aircraft.'
          : 'Connected to Development Simulator (Virtual).';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> disconnect() async {
    _isBusy = true;
    _lastError = null;
    notifyListeners();
    try {
      await _commManager.disconnect();
      _lastActionStatus = 'Disconnected safely.';
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> setManualControlEnabled(bool enabled) async {
    _lastError = null;
    if (enabled && !_telemetryProvider.safety.canControlManually) {
      _lastError =
          'Cannot enable manual sticks: no active link or altitude limit exceeded.';
      notifyListeners();
      return false;
    }
    try {
      await _commManager.setManualControlEnabled(enabled);
      if (!enabled) {
        _leftStickX = 0;
        _leftStickY = 0;
        _rightStickX = 0;
        _rightStickY = 0;
      }
      _lastActionStatus = enabled
          ? 'Manual stick override enabled (20 Hz).'
          : 'Manual stick override released.';
      notifyListeners();
      return true;
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
      return false;
    }
  }

  void updateLeftStick({required double x, required double y}) {
    _leftStickX = x.clamp(-1.0, 1.0);
    // flutter_joystick yields y < 0 when pushed up; invert so +1 is climb/up.
    _leftStickY = (-y).clamp(-1.0, 1.0);
    _commManager.updateStickInputs(
      yaw: _leftStickX,
      throttle: _leftStickY,
    );
  }

  void updateRightStick({required double x, required double y}) {
    _rightStickX = x.clamp(-1.0, 1.0);
    // Invert y so pushing forward yields +1.0 pitch.
    _rightStickY = (-y).clamp(-1.0, 1.0);
    _commManager.updateStickInputs(
      roll: _rightStickX,
      pitch: _rightStickY,
    );
  }

  Future<bool> arm({required bool arm}) async {
    _lastError = null;
    if (arm && !_telemetryProvider.safety.canArm) {
      _lastError = _telemetryProvider.safety.blockingReasons.join(' ');
      notifyListeners();
      return false;
    }
    _isBusy = true;
    notifyListeners();
    try {
      final ack = await _commManager.armMotors(arm: arm);
      if (!ack.isAccepted) {
        _lastError = '${arm ? "Arm" : "Disarm"} ${ack.resultLabel}.';
        return false;
      }
      _lastActionStatus = arm ? 'Aircraft armed.' : 'Aircraft disarmed.';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> takeoff({double targetAltitudeMeters = 5.0}) async {
    _lastError = null;
    final validationError = _safetyManager.validateTakeoff(
      assessment: _telemetryProvider.safety,
      telemetry: _telemetryProvider.telemetry,
      targetAltitudeMeters: targetAltitudeMeters,
      config: _config,
    );
    if (validationError != null) {
      _lastError = validationError;
      notifyListeners();
      return false;
    }

    _isBusy = true;
    notifyListeners();
    try {
      final ack = await _commManager.takeoff(
        targetAltitudeMeters: targetAltitudeMeters,
      );
      if (!ack.isAccepted) {
        _lastError = 'Takeoff ${ack.resultLabel}.';
        return false;
      }
      _lastActionStatus =
          'Takeoff command accepted (${targetAltitudeMeters.toStringAsFixed(1)}m).';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> land() async {
    _lastError = null;
    _isBusy = true;
    notifyListeners();
    try {
      final ack = await _commManager.land();
      if (!ack.isAccepted) {
        _lastError = 'Land ${ack.resultLabel}.';
        return false;
      }
      _lastActionStatus = 'Auto-land initiated.';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> returnToLaunch() async {
    _lastError = null;
    final validationError = _safetyManager.validateReturnToLaunch(
      assessment: _telemetryProvider.safety,
      telemetry: _telemetryProvider.telemetry,
    );
    if (validationError != null) {
      _lastError = validationError;
      notifyListeners();
      return false;
    }

    _isBusy = true;
    notifyListeners();
    try {
      final ack = await _commManager.returnToLaunch();
      if (!ack.isAccepted) {
        _lastError = 'RTL ${ack.resultLabel}.';
        return false;
      }
      _lastActionStatus = 'Return-To-Launch initiated.';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> emergencyStop() async {
    _lastError = null;
    _isBusy = true;
    notifyListeners();
    try {
      final ack = await _commManager.emergencyStop();
      if (!ack.isAccepted) {
        _lastError = 'Emergency termination ${ack.resultLabel}.';
        return false;
      }
      _lastActionStatus = 'Emergency flight termination sent.';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> setFlightMode(int copterModeId, String label) async {
    _lastError = null;
    _isBusy = true;
    notifyListeners();
    try {
      final ack = await _commManager.setCopterMode(copterModeId);
      if (!ack.isAccepted) {
        _lastError = 'Mode $label ${ack.resultLabel}.';
        return false;
      }
      _lastActionStatus = 'Flight mode set to $label.';
      return true;
    } catch (e) {
      _lastError = e.toString();
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> triggerCameraPhoto() async {
    try {
      await _commManager.triggerCameraPhoto();
      _lastActionStatus = 'MAVLink camera trigger sent.';
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> toggleVideoRecording() async {
    final next = !_isRecordingVideo;
    try {
      await _commManager.setVideoRecording(next);
      _isRecordingVideo = next;
      _lastActionStatus =
          next ? 'Video recording started.' : 'Video recording stopped.';
      notifyListeners();
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }

  Future<void> setGimbalPitch(double pitchDeg) async {
    _gimbalPitchDeg = pitchDeg.clamp(-90.0, 30.0);
    notifyListeners();
    try {
      await _commManager.setGimbalPitchDeg(_gimbalPitchDeg);
    } catch (e) {
      _lastError = e.toString();
      notifyListeners();
    }
  }
}
