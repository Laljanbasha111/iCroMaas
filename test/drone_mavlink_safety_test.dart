import 'dart:typed_data';

import 'package:dart_mavlink/dialects/ardupilotmega.dart';
import 'package:dart_mavlink/mavlink.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iCroMas/features/drone/models/drone_hardware_config.dart';
import 'package:iCroMas/features/drone/models/drone_telemetry.dart';
import 'package:iCroMas/features/drone/services/drone_safety_manager.dart';
import 'package:iCroMas/features/drone/services/mavlink_service.dart';

void main() {
  group('MavlinkService', () {
    test('parses incoming ArduPilot heartbeat, battery, GPS, attitude, and ack', () async {
      final service = MavlinkService();
      const config = DroneHardwareConfig();
      final events = <DroneTelemetry>[];
      final sub = service.telemetryStream.listen(events.add);

      // 1. Heartbeat (ArduCopter GUIDED + ARMED)
      final hbBytes = MavlinkFrame.v2(
        0,
        1,
        1,
        Heartbeat(
          customMode: copterModeGuided,
          type: 2,
          autopilot: 3,
          baseMode: mavModeFlagCustomModeEnabled | mavModeFlagSafetyArmed,
          systemStatus: 4,
          mavlinkVersion: 3,
        ),
      ).serialize();
      service.feedBytes(hbBytes);

      // 2. SysStatus (16.2V, 88% battery)
      final sysBytes = MavlinkFrame.v2(
        1,
        1,
        1,
        SysStatus(
          onboardControlSensorsPresent: 0,
          onboardControlSensorsEnabled: 0,
          onboardControlSensorsHealth: 0,
          load: 120,
          voltageBattery: 16200,
          currentBattery: 1250,
          dropRateComm: 25,
          errorsComm: 0,
          errorsCount1: 0,
          errorsCount2: 0,
          errorsCount3: 0,
          errorsCount4: 0,
          batteryRemaining: 88,
          onboardControlSensorsPresentExtended: 0,
          onboardControlSensorsEnabledExtended: 0,
          onboardControlSensorsHealthExtended: 0,
        ),
      ).serialize();
      service.feedBytes(sysBytes);

      // 3. GpsRawInt (3D Fix, 12 sats)
      final gpsBytes = MavlinkFrame.v2(
        2,
        1,
        1,
        GpsRawInt(
          timeUsec: 1000,
          lat: 158281000,
          lon: 780373000,
          alt: 120000,
          eph: 90,
          epv: 110,
          vel: 350,
          cog: 18000,
          fixType: 3,
          satellitesVisible: 12,
          altEllipsoid: 120000,
          hAcc: 0,
          vAcc: 0,
          velAcc: 0,
          hdgAcc: 0,
          yaw: 0,
        ),
      ).serialize();
      service.feedBytes(gpsBytes);

      // 4. CommandAck waiter completion
      final ackFuture = service.waitForCommandAck(mavCmdNavTakeoff);
      final ackBytes = MavlinkFrame.v2(
        3,
        1,
        1,
        CommandAck(
          command: mavCmdNavTakeoff,
          result: mavResultAccepted,
          progress: 100,
          resultParam2: 0,
          targetSystem: 255,
          targetComponent: 190,
        ),
      ).serialize();
      service.feedBytes(ackBytes);

      final ack = await ackFuture;
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(ack.isAccepted, isTrue);
      expect(service.currentTelemetry.isArmed, isTrue);
      expect(service.currentTelemetry.flightMode, 'GUIDED');
      expect(service.currentTelemetry.batteryVoltage, closeTo(16.2, 0.01));
      expect(service.currentTelemetry.batteryPercent, 88);
      expect(service.currentTelemetry.gpsFixType, 3);
      expect(service.currentTelemetry.gpsSatellites, 12);
      expect(service.currentTelemetry.latitude, closeTo(15.8281, 0.0001));
      expect(service.currentTelemetry.longitude, closeTo(78.0373, 0.0001));
      expect(service.currentTelemetry.isSimulated, isFalse);

      // 5. Verify RcChannelsOverride release zeros channels 1-4
      final releaseBytes = service.buildRcChannelsOverride(
        config,
        roll: 0.5,
        pitch: 0.5,
        throttle: 0.5,
        yaw: 0.5,
        release: true,
      );
      final parser = MavlinkParser(MavlinkDialectArdupilotmega());
      final parsedFrames = <MavlinkFrame>[];
      final pSub = parser.stream.listen(parsedFrames.add);
      parser.parse(Uint8List.fromList(releaseBytes));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(parsedFrames.length, 1);
      final rc = parsedFrames.first.message as RcChannelsOverride;
      expect(rc.chan1Raw, 0);
      expect(rc.chan2Raw, 0);
      expect(rc.chan3Raw, 0);
      expect(rc.chan4Raw, 0);

      await pSub.cancel();
      await sub.cancel();
      await service.dispose();
    });
  });

  group('DroneSafetyManager', () {
    const safety = DroneSafetyManager();
    const config = DroneHardwareConfig(
      maxAltitudeMeters: 50,
      geofenceRadiusMeters: 100,
      minBatteryPercent: 20,
      minBatteryVoltage: 10.5,
      minGpsSatellites: 6,
      requireGpsForFlight: true,
    );

    test('blocks arming when link is disconnected or GPS/battery invalid', () {
      const telemetry = DroneTelemetry();
      final res = safety.evaluate(
        linkStatus: DroneLinkStatus.disconnected,
        telemetry: telemetry,
        config: config,
      );
      expect(res.canArm, isFalse);
      expect(res.blockingReasons, isNotEmpty);
    });

    test('allows arming when heartbeat, battery, and 3D GPS satisfy thresholds', () {
      final telemetry = DroneTelemetry(
        lastHeartbeatAt: DateTime.now(),
        batteryPercent: 80,
        batteryVoltage: 15.8,
        gpsFixType: 3,
        gpsSatellites: 11,
        latitude: 15.8281,
        longitude: 78.0373,
        homeLatitude: 15.8281,
        homeLongitude: 78.0373,
        relativeAltitudeMeters: 10.0,
      );
      final res = safety.evaluate(
        linkStatus: DroneLinkStatus.connected,
        telemetry: telemetry,
        config: config,
      );
      expect(res.canArm, isTrue);
      expect(res.withinAltitudeLimit, isTrue);
      expect(res.withinGeofence, isTrue);
    });

    test('detects geofence breach and altitude limit warning', () {
      final telemetry = DroneTelemetry(
        lastHeartbeatAt: DateTime.now(),
        batteryPercent: 75,
        batteryVoltage: 15.4,
        gpsFixType: 3,
        gpsSatellites: 10,
        // ~222m north of home
        latitude: 15.8301,
        longitude: 78.0373,
        homeLatitude: 15.8281,
        homeLongitude: 78.0373,
        relativeAltitudeMeters: 52.0,
      );
      final res = safety.evaluate(
        linkStatus: DroneLinkStatus.connected,
        telemetry: telemetry,
        config: config,
      );
      expect(res.withinGeofence, isFalse);
      expect(res.withinAltitudeLimit, isFalse);
      expect(res.distanceFromHomeMeters, greaterThan(150.0));
      expect(res.warnings.length, greaterThanOrEqualTo(2));
    });
  });
}
