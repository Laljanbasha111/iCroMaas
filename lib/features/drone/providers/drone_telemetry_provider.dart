import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';
import '../services/drone_communication_manager.dart';
import '../services/drone_safety_manager.dart';

class DroneTelemetryProvider extends ChangeNotifier {
  static const int _maxPathPoints = 1000;
  static const int _maxStatusMessages = 50;

  final DroneCommunicationManager _commManager;
  final DroneSafetyManager _safetyManager;

  DroneTelemetry _telemetry = const DroneTelemetry();
  DroneLinkStatus _linkStatus = DroneLinkStatus.disconnected;
  DroneSafetyAssessment _safetyAssessment = const DroneSafetyAssessment(
    linkHealthy: false,
    gpsReady: false,
    batteryHealthy: true,
    withinAltitudeLimit: true,
    withinGeofence: true,
    distanceFromHomeMeters: null,
    blockingReasons: <String>['Not connected to drone.'],
    warnings: <String>[],
  );

  final List<DroneFlightLogPoint> _flightPath = <DroneFlightLogPoint>[];
  final ListQueue<DroneStatusMessage> _statusMessages =
      ListQueue<DroneStatusMessage>();

  double? _controllerLatitude;
  double? _controllerLongitude;

  StreamSubscription<DroneTelemetry>? _telemetrySub;
  StreamSubscription<DroneLinkStatus>? _linkSub;
  StreamSubscription<DroneStatusMessage>? _statusTextSub;
  StreamSubscription<Position>? _controllerPosSub;

  Timer? _uiThrottleTimer;
  bool _dirty = false;
  bool _disposed = false;

  DroneTelemetryProvider({
    required DroneCommunicationManager communicationManager,
    DroneSafetyManager safetyManager = const DroneSafetyManager(),
  })  : _commManager = communicationManager,
        _safetyManager = safetyManager {
    _telemetrySub = _commManager.mavlink.telemetryStream.listen(_onTelemetry);
    _linkSub = _commManager.linkStatusStream.listen(_onLinkStatus);
    _statusTextSub =
        _commManager.mavlink.statusTextStream.listen(_onStatusText);

    _uiThrottleTimer = Timer.periodic(
      const Duration(milliseconds: 100), // Max ~10 UI updates/sec
      (_) {
        if (_dirty && !_disposed) {
          _dirty = false;
          _recomputeSafety();
          notifyListeners();
        }
      },
    );
  }

  DroneTelemetry get telemetry => _telemetry;
  DroneLinkStatus get linkStatus => _linkStatus;
  DroneSafetyAssessment get safety => _safetyAssessment;
  List<DroneFlightLogPoint> get flightPath => List.unmodifiable(_flightPath);
  List<DroneStatusMessage> get statusMessages =>
      List.unmodifiable(_statusMessages);
  double? get controllerLatitude => _controllerLatitude;
  double? get controllerLongitude => _controllerLongitude;

  void _onTelemetry(DroneTelemetry next) {
    _telemetry = next;

    if (next.hasValidGpsFix) {
      final lat = next.latitude!;
      final lon = next.longitude!;
      final alt = next.relativeAltitudeMeters ?? next.gpsAltitudeMslMeters ?? 0.0;
      if (_flightPath.isEmpty ||
          DroneSafetyManager.haversineMeters(
                _flightPath.last.latitude,
                _flightPath.last.longitude,
                lat,
                lon,
              ) >=
              1.0) {
        if (_flightPath.length >= _maxPathPoints) {
          _flightPath.removeAt(0);
        }
        _flightPath.add(
          DroneFlightLogPoint(
            latitude: lat,
            longitude: lon,
            altitudeMeters: alt,
            timestamp: DateTime.now(),
          ),
        );
      }
    }

    _dirty = true;
  }

  void _onLinkStatus(DroneLinkStatus status) {
    _linkStatus = status;
    if (status == DroneLinkStatus.disconnected) {
      _telemetry = _commManager.mavlink.currentTelemetry;
    }
    _recomputeSafety();
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _onStatusText(DroneStatusMessage msg) {
    if (_statusMessages.length >= _maxStatusMessages) {
      _statusMessages.removeFirst();
    }
    _statusMessages.addLast(msg);
    if (!_disposed) {
      notifyListeners();
    }
  }

  void refreshSafetyEvaluation(DroneHardwareConfig config) {
    _safetyAssessment = _safetyManager.evaluate(
      linkStatus: _linkStatus,
      telemetry: _telemetry,
      config: config,
    );
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _recomputeSafety() {
    _safetyAssessment = _safetyManager.evaluate(
      linkStatus: _linkStatus,
      telemetry: _telemetry,
      config: _commManager.config,
    );
  }

  void clearFlightPath() {
    _flightPath.clear();
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> startControllerLocationTracking() async {
    if (_controllerPosSub != null) return;
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      final current = await Geolocator.getLastKnownPosition() ??
          await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              timeLimit: Duration(seconds: 8),
            ),
          );
      _controllerLatitude = current.latitude;
      _controllerLongitude = current.longitude;
      if (!_disposed) notifyListeners();

      _controllerPosSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 2,
        ),
      ).listen((pos) {
        _controllerLatitude = pos.latitude;
        _controllerLongitude = pos.longitude;
        _dirty = true;
      });
    } catch (e) {
      debugPrint('Controller GPS unavailable: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _uiThrottleTimer?.cancel();
    _telemetrySub?.cancel();
    _linkSub?.cancel();
    _statusTextSub?.cancel();
    _controllerPosSub?.cancel();
    super.dispose();
  }
}
