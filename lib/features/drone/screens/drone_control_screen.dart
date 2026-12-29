import 'package:dart_mavlink/dialects/ardupilotmega.dart';
import 'package:flutter/material.dart';
import 'package:flutter_joystick/flutter_joystick.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';
import '../providers/drone_control_provider.dart';
import '../providers/drone_telemetry_provider.dart';
import '../services/drone_safety_manager.dart';
import '../services/drone_video_service.dart';
import '../widgets/drone_flight_map.dart';
import '../widgets/drone_video_panel.dart';
import 'drone_settings_screen.dart';
import 'drone_telemetry_screen.dart';

enum _ViewportMode { split, videoOnly, mapOnly }

class DroneControlScreen extends StatefulWidget {
  const DroneControlScreen({super.key});

  @override
  State<DroneControlScreen> createState() => _DroneControlScreenState();
}

class _DroneControlScreenState extends State<DroneControlScreen> {
  _ViewportMode _viewportMode = _ViewportMode.split;
  bool _isFullScreenVideo = false;
  bool _showGimbalControl = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<DroneTelemetryProvider>().startControllerLocationTracking();
    });
  }

  void _showMessage(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor:
            isError ? const Color(0xFFC62828) : const Color(0xFF1F2937),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<bool> _confirmCriticalAction({
    required String title,
    required String message,
    required String confirmLabel,
    Color confirmColor = const Color(0xFFC62828),
  }) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF111827),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(message, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _openConnectionSheet() async {
    final ctrl = context.read<DroneControlProvider>();
    await ctrl.scanDevices();
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF111827),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return Consumer2<DroneControlProvider, DroneTelemetryProvider>(
          builder: (_, control, telemetry, __) {
            final devices = control.discoveredDevices;
            final link = telemetry.linkStatus;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.usb, color: Colors.greenAccent),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Connect to Drone',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                'Transport: ${control.config.transportType.label}',
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Rescan',
                          onPressed: control.isScanning
                              ? null
                              : () => control.scanDevices(),
                          icon: control.isScanning
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.greenAccent,
                                  ),
                                )
                              : const Icon(Icons.refresh, color: Colors.white),
                        ),
                      ],
                    ),
                    const Divider(color: Colors.white12, height: 20),
                    if (devices.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          control.config.transportType ==
                                  DroneTransportType.usbSerial
                              ? 'No USB OTG serial device detected.\nPlug in your 433/915MHz SiK telemetry radio or Pixhawk USB cable, then tap Rescan.'
                              : 'No devices found. Verify settings and tap Rescan.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 13,
                          ),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: devices.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final d = devices[idx];
                            final selected = control.selectedDevice?.id == d.id;
                            return ListTile(
                              tileColor: selected
                                  ? const Color(0xFF1B3A2A)
                                  : const Color(0xFF1F2937),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: selected
                                      ? Colors.greenAccent
                                      : Colors.white10,
                                ),
                              ),
                              leading: Icon(
                                d.transportType ==
                                        DroneTransportType.devSimulator
                                    ? Icons.science
                                    : Icons.router,
                                color: d.transportType ==
                                        DroneTransportType.devSimulator
                                    ? Colors.amber
                                    : Colors.greenAccent,
                              ),
                              title: Text(
                                d.name,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                              subtitle: Text(
                                d.subtitle,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                              onTap: () => control.selectDevice(d),
                            );
                          },
                        ),
                      ),
                    const SizedBox(height: 14),
                    if (control.lastError != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          control.lastError!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.of(sheetCtx).pop();
                              _openSettings();
                            },
                            icon: const Icon(Icons.tune, size: 18),
                            label: const Text('Settings'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white24),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: control.isBusy
                                ? null
                                : () async {
                                    if (link.isLinkActive ||
                                        link == DroneLinkStatus.connectionLost) {
                                      await control.disconnect();
                                      if (sheetCtx.mounted) {
                                        Navigator.of(sheetCtx).pop();
                                      }
                                    } else {
                                      final ok = await control.connect();
                                      if (ok && sheetCtx.mounted) {
                                        Navigator.of(sheetCtx).pop();
                                        _connectVideoIfConfigured();
                                      }
                                    }
                                  },
                            icon: Icon(
                              link.isLinkActive ? Icons.link_off : Icons.link,
                            ),
                            label: Text(
                              control.isBusy
                                  ? 'Working...'
                                  : (link.isLinkActive
                                      ? 'Disconnect'
                                      : 'Connect'),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: link.isLinkActive
                                  ? const Color(0xFFC62828)
                                  : const Color(0xFF2E7D32),
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _connectVideoIfConfigured() async {
    final cfg = context.read<DroneControlProvider>().config;
    if (cfg.videoProtocol == VideoStreamProtocol.none ||
        cfg.videoStreamUrl.trim().isEmpty) {
      return;
    }
    await context.read<DroneVideoService>().connect(
          protocol: cfg.videoProtocol,
          url: cfg.videoStreamUrl,
        );
  }

  Future<void> _openSettings() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const DroneSettingsScreen()),
    );
    if (changed == true && mounted) {
      _connectVideoIfConfigured();
    }
  }

  Future<void> _handleArmToggle(
    DroneControlProvider control,
    DroneTelemetry telemetry,
  ) async {
    final willArm = !telemetry.isArmed;
    final confirmed = await _confirmCriticalAction(
      title: willArm ? 'Confirm ARM Aircraft' : 'Confirm DISARM Aircraft',
      message: willArm
          ? 'Ensure propellers are clear, area is safe, and pre-arm checks pass before arming motors.'
          : 'Disarming shuts down motors immediately. Confirm aircraft is safely on the ground.',
      confirmLabel: willArm ? 'ARM' : 'DISARM',
      confirmColor:
          willArm ? const Color(0xFFE65100) : const Color(0xFF2E7D32),
    );
    if (!confirmed) return;

    final ok = await control.arm(arm: willArm);
    if (!ok && control.lastError != null) {
      _showMessage(control.lastError!, isError: true);
    } else if (control.lastActionStatus != null) {
      _showMessage(control.lastActionStatus!);
    }
  }

  Future<void> _handleTakeoff(DroneControlProvider control) async {
    double targetAlt = 5.0;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF111827),
          title: const Text(
            'Confirm Auto Takeoff',
            style: TextStyle(color: Colors.white),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Aircraft will switch to GUIDED mode and climb to the selected altitude.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 16),
              Text(
                'Target Altitude: ${targetAlt.toStringAsFixed(0)} m',
                style: const TextStyle(
                  color: Colors.greenAccent,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Slider(
                value: targetAlt,
                min: 2,
                max: control.config.maxAltitudeMeters.clamp(5, 50),
                divisions: 15,
                onChanged: (v) => setDialogState(() => targetAlt = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Takeoff'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;

    final ok = await control.takeoff(targetAltitudeMeters: targetAlt);
    if (!ok && control.lastError != null) {
      _showMessage(control.lastError!, isError: true);
    }
  }

  Future<void> _handleLand(DroneControlProvider control) async {
    final confirmed = await _confirmCriticalAction(
      title: 'Confirm Auto Land',
      message: 'Command the aircraft to descend and land at its current GPS position?',
      confirmLabel: 'LAND NOW',
      confirmColor: const Color(0xFFE65100),
    );
    if (!confirmed) return;

    final ok = await control.land();
    if (!ok && control.lastError != null) {
      _showMessage(control.lastError!, isError: true);
    }
  }

  Future<void> _handleRtl(DroneControlProvider control) async {
    final confirmed = await _confirmCriticalAction(
      title: 'Confirm Return To Launch (RTL)',
      message: 'Aircraft will climb to RTL altitude and return to Home position.',
      confirmLabel: 'RETURN HOME',
      confirmColor: const Color(0xFF1565C0),
    );
    if (!confirmed) return;

    final ok = await control.returnToLaunch();
    if (!ok && control.lastError != null) {
      _showMessage(control.lastError!, isError: true);
    }
  }

  Future<void> _handleEmergencyStop(DroneControlProvider control) async {
    final confirmed = await _confirmCriticalAction(
      title: 'EMERGENCY FLIGHT TERMINATION',
      message:
          'WARNING: This sends MAV_CMD_DO_FLIGHTTERMINATION to cut motors immediately. Only use in an emergency where crash/damage prevention is critical.',
      confirmLabel: 'TERMINATE FLIGHT',
      confirmColor: const Color(0xFFB71C1C),
    );
    if (!confirmed) return;

    final ok = await control.emergencyStop();
    if (!ok && control.lastError != null) {
      _showMessage(control.lastError!, isError: true);
    } else {
      _showMessage('Emergency termination command sent.', isError: true);
    }
  }

  Future<void> _openModePicker(DroneControlProvider control) async {
    const modes = <MapEntry<int, String>>[
      MapEntry(copterModeStabilize, 'STABILIZE'),
      MapEntry(copterModeAltHold, 'ALT_HOLD'),
      MapEntry(copterModeLoiter, 'LOITER'),
      MapEntry(copterModePoshold, 'POSHOLD'),
      MapEntry(copterModeGuided, 'GUIDED'),
      MapEntry(copterModeBrake, 'BRAKE'),
      MapEntry(copterModeRtl, 'RTL'),
      MapEntry(copterModeLand, 'LAND'),
    ];

    final chosen = await showDialog<MapEntry<int, String>>(
      context: context,
      builder: (ctx) => SimpleDialog(
        backgroundColor: const Color(0xFF111827),
        title: const Text(
          'Select ArduCopter Flight Mode',
          style: TextStyle(color: Colors.white),
        ),
        children: modes
            .map(
              (m) => SimpleDialogOption(
                onPressed: () => Navigator.of(ctx).pop(m),
                child: Text(
                  m.value,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            )
            .toList(growable: false),
      ),
    );
    if (chosen == null) return;
    final ok = await control.setFlightMode(chosen.key, chosen.value);
    if (!ok && control.lastError != null) {
      _showMessage(control.lastError!, isError: true);
    }
  }

  Future<void> _captureAndAnalyzeFrame() async {
    final video = context.read<DroneVideoService>();
    final control = context.read<DroneControlProvider>();
    await control.triggerCameraPhoto();

    final path = await video.captureSnapshotToFile();
    if (path == null) {
      _showMessage(
        'MAVLink camera trigger sent (no local RTSP/MJPEG frame available to analyze).',
      );
      return;
    }
    if (!mounted) return;
    context.push('/drone-crop', extra: path);
  }

  @override
  Widget build(BuildContext context) {
    final telemetryProvider = context.watch<DroneTelemetryProvider>();
    final controlProvider = context.watch<DroneControlProvider>();
    final videoService = context.watch<DroneVideoService>();

    final telemetry = telemetryProvider.telemetry;
    final safety = telemetryProvider.safety;
    final linkStatus = telemetryProvider.linkStatus;
    final config = controlProvider.config;
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    if (_isFullScreenVideo) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: DroneVideoPanel(
            videoService: videoService,
            configuredProtocol: config.videoProtocol,
            configuredUrl: config.videoStreamUrl,
            isFullScreen: true,
            onToggleFullScreen: () =>
                setState(() => _isFullScreenVideo = false),
            onConnectOrReconnect: _connectVideoIfConfigured,
            onOpenSettings: _openSettings,
            onCaptureAnalyze: _captureAndAnalyzeFrame,
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopHud(
              context: context,
              linkStatus: linkStatus,
              telemetry: telemetry,
              safety: safety,
              control: controlProvider,
            ),
            if (config.transportType == DroneTransportType.devSimulator ||
                telemetry.isSimulated)
              _buildSimulatorBanner(),
            if (safety.hasWarnings || telemetryProvider.statusMessages.isNotEmpty)
              _buildAlertStrip(
                safety: safety,
                latestStatus: telemetryProvider.statusMessages.isNotEmpty
                    ? telemetryProvider.statusMessages.last
                    : null,
              ),
            Expanded(
              child: isLandscape
                  ? _buildLandscapeBody(
                      control: controlProvider,
                      telemetryProvider: telemetryProvider,
                      videoService: videoService,
                    )
                  : _buildPortraitBody(
                      control: controlProvider,
                      telemetryProvider: telemetryProvider,
                      videoService: videoService,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHud({
    required BuildContext context,
    required DroneLinkStatus linkStatus,
    required DroneTelemetry telemetry,
    required DroneSafetyAssessment safety,
    required DroneControlProvider control,
  }) {
    final linkColor = switch (linkStatus) {
      DroneLinkStatus.connected => const Color(0xFF2E7D32),
      DroneLinkStatus.connectionLost ||
      DroneLinkStatus.reconnecting =>
        const Color(0xFFC62828),
      DroneLinkStatus.connecting ||
      DroneLinkStatus.scanning =>
        const Color(0xFFEF6C00),
      DroneLinkStatus.disconnected => const Color(0xFF374151),
    };

    final battPct = telemetry.batteryPercent != null
        ? '${telemetry.batteryPercent!.toStringAsFixed(0)}%'
        : 'N/A';
    final battV = telemetry.batteryVoltage != null
        ? '${telemetry.batteryVoltage!.toStringAsFixed(1)}V'
        : '';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFF111827),
        border: Border(bottom: BorderSide(color: Colors.white10)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
              onPressed: () => Navigator.of(context).pop(),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: _openConnectionSheet,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: linkColor,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      linkStatus.isLinkActive ? Icons.usb : Icons.link_off,
                      color: Colors.white,
                      size: 14,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      linkStatus.label.toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: linkStatus.isLinkActive
                  ? () => _openModePicker(control)
                  : null,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: telemetry.isArmed
                      ? const Color(0x33FF5252)
                      : const Color(0xFF1F2937),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: telemetry.isArmed
                        ? Colors.redAccent
                        : Colors.white12,
                  ),
                ),
                child: Text(
                  '${telemetry.isArmed ? 'ARMED' : 'DISARMED'} • ${telemetry.flightMode}',
                  style: TextStyle(
                    color:
                        telemetry.isArmed ? Colors.redAccent : Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            _HudPill(
              icon: Icons.battery_std,
              value: '$battPct $battV'.trim(),
              color: safety.batteryHealthy
                  ? Colors.greenAccent
                  : Colors.redAccent,
            ),
            _HudPill(
              icon: Icons.gps_fixed,
              value: telemetry.gpsSatellites != null
                  ? '${telemetry.gpsFixLabel} (${telemetry.gpsSatellites})'
                  : telemetry.gpsFixLabel,
              color: telemetry.hasValidGpsFix
                  ? Colors.cyanAccent
                  : Colors.orangeAccent,
            ),
            _HudPill(
              icon: Icons.height,
              value: telemetry.relativeAltitudeMeters != null
                  ? '${telemetry.relativeAltitudeMeters!.toStringAsFixed(1)}m'
                  : 'N/A',
              color: Colors.lightBlueAccent,
            ),
            _HudPill(
              icon: Icons.speed,
              value: telemetry.groundSpeedMs != null
                  ? '${telemetry.groundSpeedMs!.toStringAsFixed(1)}m/s'
                  : 'N/A',
              color: Colors.amberAccent,
            ),
            _HudPill(
              icon: Icons.signal_cellular_alt,
              value: telemetry.linkQualityPercent != null
                  ? '${telemetry.linkQualityPercent!.toStringAsFixed(0)}%'
                  : 'N/A',
              color: Colors.purpleAccent,
            ),
            _HudPill(
              icon: Icons.timer,
              value:
                  '${telemetry.flightDuration.inMinutes.remainder(60).toString().padLeft(2, '0')}:${telemetry.flightDuration.inSeconds.remainder(60).toString().padLeft(2, '0')}',
              color: Colors.white70,
            ),
            IconButton(
              tooltip: 'Full Telemetry',
              icon: const Icon(Icons.analytics_outlined,
                  color: Colors.white70, size: 20),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const DroneTelemetryScreen(),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Hardware & Safety Settings',
              icon: const Icon(Icons.settings_outlined,
                  color: Colors.white70, size: 20),
              onPressed: _openSettings,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSimulatorBanner() {
    return Container(
      width: double.infinity,
      color: const Color(0xFF422D00),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: const Text(
        'DEV SIMULATOR MODE ACTIVE — Virtual MAVLink aircraft only (NOT controlling physical hardware)',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: Colors.amberAccent,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildAlertStrip({
    required DroneSafetyAssessment safety,
    required DroneStatusMessage? latestStatus,
  }) {
    final text = safety.blockingReasons.isNotEmpty
        ? safety.blockingReasons.first
        : (safety.warnings.isNotEmpty
            ? safety.warnings.first
            : latestStatus?.text ?? '');
    if (text.isEmpty) return const SizedBox.shrink();

    final isBlocker = safety.blockingReasons.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      color: isBlocker ? const Color(0xFF3B1219) : const Color(0xFF1F2937),
      child: Row(
        children: [
          Icon(
            isBlocker ? Icons.warning_amber_rounded : Icons.info_outline,
            color: isBlocker ? Colors.redAccent : Colors.amberAccent,
            size: 15,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isBlocker ? Colors.redAccent : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPortraitBody({
    required DroneControlProvider control,
    required DroneTelemetryProvider telemetryProvider,
    required DroneVideoService videoService,
  }) {
    return Column(
      children: [
        _buildViewportSwitcher(),
        Expanded(
          flex: 5,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _buildViewportContent(
              control: control,
              telemetryProvider: telemetryProvider,
              videoService: videoService,
              isLandscape: false,
            ),
          ),
        ),
        const SizedBox(height: 6),
        _buildControlDeck(
          control: control,
          telemetryProvider: telemetryProvider,
          compact: false,
        ),
      ],
    );
  }

  Widget _buildLandscapeBody({
    required DroneControlProvider control,
    required DroneTelemetryProvider telemetryProvider,
    required DroneVideoService videoService,
  }) {
    return Column(
      children: [
        _buildViewportSwitcher(),
        Expanded(
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: _buildLeftJoystick(control, telemetryProvider),
              ),
              Expanded(
                child: Column(
                  children: [
                    Expanded(
                      child: _buildViewportContent(
                        control: control,
                        telemetryProvider: telemetryProvider,
                        videoService: videoService,
                        isLandscape: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _buildActionButtonsBar(control, telemetryProvider),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: _buildRightJoystick(control, telemetryProvider),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildViewportSwitcher() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        children: [
          SegmentedButton<_ViewportMode>(
            style: SegmentedButton.styleFrom(
              backgroundColor: const Color(0xFF111827),
              selectedBackgroundColor: const Color(0xFF2E7D32),
              foregroundColor: Colors.white70,
              selectedForegroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
            ),
            segments: const [
              ButtonSegment(
                value: _ViewportMode.split,
                label: Text('Split', style: TextStyle(fontSize: 11)),
                icon: Icon(Icons.splitscreen, size: 15),
              ),
              ButtonSegment(
                value: _ViewportMode.videoOnly,
                label: Text('Camera', style: TextStyle(fontSize: 11)),
                icon: Icon(Icons.videocam, size: 15),
              ),
              ButtonSegment(
                value: _ViewportMode.mapOnly,
                label: Text('Map', style: TextStyle(fontSize: 11)),
                icon: Icon(Icons.map, size: 15),
              ),
            ],
            selected: <_ViewportMode>{_viewportMode},
            onSelectionChanged: (set) =>
                setState(() => _viewportMode = set.first),
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Gimbal Pitch',
            onPressed: () =>
                setState(() => _showGimbalControl = !_showGimbalControl),
            icon: Icon(
              Icons.control_camera,
              color: _showGimbalControl ? Colors.greenAccent : Colors.white60,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewportContent({
    required DroneControlProvider control,
    required DroneTelemetryProvider telemetryProvider,
    required DroneVideoService videoService,
    required bool isLandscape,
  }) {
    final video = DroneVideoPanel(
      videoService: videoService,
      configuredProtocol: control.config.videoProtocol,
      configuredUrl: control.config.videoStreamUrl,
      isFullScreen: false,
      onToggleFullScreen: () => setState(() => _isFullScreenVideo = true),
      onConnectOrReconnect: _connectVideoIfConfigured,
      onOpenSettings: _openSettings,
      onCaptureAnalyze: _captureAndAnalyzeFrame,
    );

    final map = DroneFlightMap(
      telemetry: telemetryProvider.telemetry,
      flightPath: telemetryProvider.flightPath,
      controllerLatitude: telemetryProvider.controllerLatitude,
      controllerLongitude: telemetryProvider.controllerLongitude,
      geofenceRadiusMeters: control.config.geofenceRadiusMeters,
      geofenceBreached: !telemetryProvider.safety.withinGeofence,
      onClearPath: telemetryProvider.clearFlightPath,
    );

    if (_viewportMode == _ViewportMode.videoOnly) return video;
    if (_viewportMode == _ViewportMode.mapOnly) return map;

    return isLandscape
        ? Row(
            children: [
              Expanded(child: video),
              const SizedBox(width: 8),
              Expanded(child: map),
            ],
          )
        : Column(
            children: [
              Expanded(child: video),
              const SizedBox(height: 6),
              Expanded(child: map),
            ],
          );
  }

  Widget _buildControlDeck({
    required DroneControlProvider control,
    required DroneTelemetryProvider telemetryProvider,
    required bool compact,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
      decoration: const BoxDecoration(
        color: Color(0xFF111827),
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
        border: Border(top: BorderSide(color: Colors.white10)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_showGimbalControl) _buildGimbalSlider(control),
          _buildActionButtonsBar(control, telemetryProvider),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildLeftJoystick(control, telemetryProvider),
              _buildStickCenterControls(control, telemetryProvider),
              _buildRightJoystick(control, telemetryProvider),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildGimbalSlider(DroneControlProvider control) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Text(
            'Gimbal Pitch',
            style: TextStyle(color: Colors.white70, fontSize: 11),
          ),
          Expanded(
            child: Slider(
              value: control.gimbalPitchDeg,
              min: -90,
              max: 30,
              divisions: 24,
              label: '${control.gimbalPitchDeg.toStringAsFixed(0)}°',
              onChanged: (v) => control.setGimbalPitch(v),
            ),
          ),
          Text(
            '${control.gimbalPitchDeg.toStringAsFixed(0)}°',
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButtonsBar(
    DroneControlProvider control,
    DroneTelemetryProvider telemetryProvider,
  ) {
    final t = telemetryProvider.telemetry;
    final s = telemetryProvider.safety;
    final linkActive = telemetryProvider.linkStatus.isLinkActive;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _ActionPill(
            label: t.isArmed ? 'Disarm' : 'Arm',
            icon: t.isArmed ? Icons.lock_open : Icons.lock_outline,
            color: t.isArmed
                ? const Color(0xFFE65100)
                : const Color(0xFF2E7D32),
            enabled: linkActive && (t.isArmed || s.canArm),
            onTap: () => _handleArmToggle(control, t),
          ),
          _ActionPill(
            label: 'Takeoff',
            icon: Icons.flight_takeoff,
            color: const Color(0xFF2E7D32),
            enabled: s.canTakeoff && t.isArmed,
            onTap: () => _handleTakeoff(control),
          ),
          _ActionPill(
            label: 'Land',
            icon: Icons.flight_land,
            color: const Color(0xFFEF6C00),
            enabled: linkActive,
            onTap: () => _handleLand(control),
          ),
          _ActionPill(
            label: 'RTH',
            icon: Icons.home,
            color: const Color(0xFF1565C0),
            enabled: linkActive && t.hasValidGpsFix,
            onTap: () => _handleRtl(control),
          ),
          _ActionPill(
            label: 'Photo',
            icon: Icons.camera_alt,
            color: const Color(0xFF6A1B9A),
            enabled: linkActive ||
                context.read<DroneVideoService>().state ==
                    DroneVideoState.streaming,
            onTap: _captureAndAnalyzeFrame,
          ),
          _ActionPill(
            label: control.isRecordingVideo ? 'Stop Rec' : 'Record',
            icon: control.isRecordingVideo
                ? Icons.stop_circle
                : Icons.fiber_manual_record,
            color: control.isRecordingVideo
                ? Colors.red
                : const Color(0xFF374151),
            enabled: linkActive,
            onTap: () => control.toggleVideoRecording(),
          ),
          _ActionPill(
            label: 'STOP',
            icon: Icons.emergency,
            color: const Color(0xFFB71C1C),
            enabled: linkActive,
            onTap: () => _handleEmergencyStop(control),
          ),
        ],
      ),
    );
  }

  Widget _buildStickCenterControls(
    DroneControlProvider control,
    DroneTelemetryProvider telemetryProvider,
  ) {
    final enabled = control.manualControlEnabled;
    final canEnable = telemetryProvider.safety.canControlManually;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          onPressed: (canEnable || enabled)
              ? () async {
                  final ok = await control.setManualControlEnabled(!enabled);
                  if (!ok && control.lastError != null) {
                    _showMessage(control.lastError!, isError: true);
                  }
                }
              : null,
          icon: Icon(
            enabled ? Icons.sports_esports : Icons.sports_esports_outlined,
            size: 16,
          ),
          label: Text(
            enabled ? 'Sticks ON' : 'Sticks OFF',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: enabled ? Colors.greenAccent : Colors.white60,
            side: BorderSide(
              color: enabled ? Colors.greenAccent : Colors.white24,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          enabled ? '20 Hz Override' : 'RC Radio Active',
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildLeftJoystick(
    DroneControlProvider control,
    DroneTelemetryProvider telemetryProvider,
  ) {
    final active =
        control.manualControlEnabled && telemetryProvider.linkStatus.isLinkActive;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'ALT / YAW',
          style: TextStyle(
            color: Colors.white60,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Opacity(
          opacity: active ? 1.0 : 0.45,
          child: AbsorbPointer(
            absorbing: !active,
            child: SizedBox(
              width: 112,
              height: 112,
              child: Joystick(
                period: const Duration(milliseconds: 50),
                includeInitialAnimation: false,
                base: _JoystickBaseRing(active: active),
                listener: (details) {
                  control.updateLeftStick(x: details.x, y: details.y);
                },
                onStickDragEnd: () {
                  control.updateLeftStick(x: 0, y: 0);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildRightJoystick(
    DroneControlProvider control,
    DroneTelemetryProvider telemetryProvider,
  ) {
    final active =
        control.manualControlEnabled && telemetryProvider.linkStatus.isLinkActive;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Text(
          'PITCH / ROLL',
          style: TextStyle(
            color: Colors.white60,
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Opacity(
          opacity: active ? 1.0 : 0.45,
          child: AbsorbPointer(
            absorbing: !active,
            child: SizedBox(
              width: 112,
              height: 112,
              child: Joystick(
                period: const Duration(milliseconds: 50),
                includeInitialAnimation: false,
                base: _JoystickBaseRing(active: active),
                listener: (details) {
                  control.updateRightStick(x: details.x, y: details.y);
                },
                onStickDragEnd: () {
                  control.updateRightStick(x: 0, y: 0);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _JoystickBaseRing extends StatelessWidget {
  final bool active;

  const _JoystickBaseRing({required this.active});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 112,
      height: 112,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF090D16),
        border: Border.all(
          color: active ? Colors.greenAccent : Colors.white24,
          width: 2,
        ),
      ),
    );
  }
}

class _HudPill extends StatelessWidget {
  final IconData icon;
  final String value;
  final Color color;

  const _HudPill({
    required this.icon,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 6),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 14),
          const SizedBox(width: 4),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  const _ActionPill({
    required this.label,
    required this.icon,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ElevatedButton.icon(
        onPressed: enabled ? onTap : null,
        icon: Icon(icon, size: 15),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFF1F2937),
          disabledForegroundColor: Colors.white30,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          minimumSize: const Size(0, 34),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
    );
  }
}
