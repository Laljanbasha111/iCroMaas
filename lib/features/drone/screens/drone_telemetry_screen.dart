import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/drone_telemetry.dart';
import '../providers/drone_telemetry_provider.dart';

class DroneTelemetryScreen extends StatelessWidget {
  const DroneTelemetryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111827),
        foregroundColor: Colors.white,
        title: const Text('Live Drone Telemetry'),
      ),
      body: Consumer<DroneTelemetryProvider>(
        builder: (context, provider, _) {
          final t = provider.telemetry;
          final s = provider.safety;
          final status = provider.linkStatus;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (t.isSimulated)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.science, color: Colors.amber),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'DEVELOPMENT SIMULATOR MODE — Values below are simulated, not from a physical drone.',
                          style: TextStyle(
                            color: Colors.amber,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              _SectionCard(
                title: 'System & Link',
                icon: Icons.hub,
                accent: status.isLinkActive ? Colors.greenAccent : Colors.orange,
                rows: [
                  _MetricRow('Connection Status', status.label),
                  _MetricRow('Flight Mode', t.flightMode),
                  _MetricRow('Arm State', t.isArmed ? 'ARMED' : 'DISARMED'),
                  _MetricRow(
                    'MAVLink Sys / Comp ID',
                    t.hasHeartbeat ? '${t.systemId} / ${t.componentId}' : 'Unavailable',
                  ),
                  _MetricRow('Flight Duration', _formatDuration(t.flightDuration)),
                  _MetricRow(
                    'Last Heartbeat',
                    t.lastHeartbeatAt != null
                        ? '${DateTime.now().difference(t.lastHeartbeatAt!).inMilliseconds} ms ago'
                        : 'Unavailable',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              _SectionCard(
                title: 'Power & Battery',
                icon: Icons.battery_charging_full,
                accent: s.batteryHealthy ? Colors.greenAccent : Colors.redAccent,
                rows: [
                  _MetricRow(
                    'Battery Percentage',
                    t.batteryPercent != null
                        ? '${t.batteryPercent!.toStringAsFixed(0)}%'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Battery Voltage',
                    t.batteryVoltage != null
                        ? '${t.batteryVoltage!.toStringAsFixed(2)} V'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Battery Current',
                    t.batteryCurrentAmps != null
                        ? '${t.batteryCurrentAmps!.toStringAsFixed(1)} A'
                        : 'Unavailable',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              _SectionCard(
                title: 'GPS & Positioning',
                icon: Icons.gps_fixed,
                accent: t.hasValidGpsFix ? Colors.cyanAccent : Colors.orangeAccent,
                rows: [
                  _MetricRow('GPS Status', t.gpsFixLabel),
                  _MetricRow(
                    'Satellites Visible',
                    t.gpsSatellites != null ? '${t.gpsSatellites}' : 'Unavailable',
                  ),
                  _MetricRow(
                    'HDOP',
                    t.hdop != null ? t.hdop!.toStringAsFixed(2) : 'Unavailable',
                  ),
                  _MetricRow(
                    'Coordinates',
                    t.latitude != null && t.longitude != null
                        ? '${t.latitude!.toStringAsFixed(6)}, ${t.longitude!.toStringAsFixed(6)}'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Relative Altitude',
                    t.relativeAltitudeMeters != null
                        ? '${t.relativeAltitudeMeters!.toStringAsFixed(2)} m'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'MSL Altitude',
                    t.gpsAltitudeMslMeters != null
                        ? '${t.gpsAltitudeMslMeters!.toStringAsFixed(2)} m'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Distance From Home',
                    s.distanceFromHomeMeters != null
                        ? '${s.distanceFromHomeMeters!.toStringAsFixed(1)} m'
                        : 'Unavailable',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              _SectionCard(
                title: 'Flight Dynamics & Attitude',
                icon: Icons.explore,
                accent: Colors.lightBlueAccent,
                rows: [
                  _MetricRow(
                    'Ground Speed',
                    t.groundSpeedMs != null
                        ? '${t.groundSpeedMs!.toStringAsFixed(2)} m/s'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Flight / Air Speed',
                    t.airSpeedMs != null
                        ? '${t.airSpeedMs!.toStringAsFixed(2)} m/s'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Climb Rate',
                    t.climbRateMs != null
                        ? '${t.climbRateMs!.toStringAsFixed(2)} m/s'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Heading',
                    t.headingDeg != null
                        ? '${t.headingDeg!.toStringAsFixed(1)}°'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Pitch / Roll / Yaw',
                    t.pitchDeg != null && t.rollDeg != null && t.yawDeg != null
                        ? '${t.pitchDeg!.toStringAsFixed(1)}° / ${t.rollDeg!.toStringAsFixed(1)}° / ${t.yawDeg!.toStringAsFixed(1)}°'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Throttle',
                    t.throttlePercent != null ? '${t.throttlePercent}%' : 'Unavailable',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              _SectionCard(
                title: 'Radio & Link Quality',
                icon: Icons.signal_cellular_alt,
                accent: Colors.purpleAccent,
                rows: [
                  _MetricRow(
                    'Link Quality',
                    t.linkQualityPercent != null
                        ? '${t.linkQualityPercent!.toStringAsFixed(0)}%'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Local / Remote RSSI',
                    t.rssi != null
                        ? '${t.rssi} / ${t.remoteRssi ?? 'N/A'}'
                        : 'Unavailable',
                  ),
                  _MetricRow(
                    'Packet Drop Rate',
                    t.packetDropPercent != null
                        ? '${t.packetDropPercent!.toStringAsFixed(2)}%'
                        : 'Unavailable',
                  ),
                ],
              ),
              const SizedBox(height: 12),

              _StatusLogCard(messages: provider.statusMessages),
            ],
          );
        },
      ),
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color accent;
  final List<_MetricRow> rows;

  const _SectionCard({
    required this.title,
    required this.icon,
    required this.accent,
    required this.rows,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 18),
              const SizedBox(width: 8),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const Divider(color: Colors.white10, height: 18),
          ...rows,
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  final String label;
  final String value;

  const _MetricRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final unavailable = value == 'Unavailable' || value == 'N/A';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white60, fontSize: 13),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                color: unavailable ? Colors.white38 : Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusLogCard extends StatelessWidget {
  final List<DroneStatusMessage> messages;

  const _StatusLogCard({required this.messages});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.terminal, color: Colors.greenAccent, size: 18),
              SizedBox(width: 8),
              Text(
                'Flight Controller Messages (STATUSTEXT)',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          const Divider(color: Colors.white10, height: 18),
          if (messages.isEmpty)
            const Text(
              'No flight controller messages received yet.',
              style: TextStyle(color: Colors.white38, fontSize: 12),
            )
          else
            ...messages.reversed.take(15).map(
                  (m) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(
                      '[${m.timestamp.hour.toString().padLeft(2, '0')}:'
                      '${m.timestamp.minute.toString().padLeft(2, '0')}:'
                      '${m.timestamp.second.toString().padLeft(2, '0')}] ${m.text}',
                      style: TextStyle(
                        color: m.isWarningOrError
                            ? Colors.orangeAccent
                            : Colors.white70,
                        fontSize: 12,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ),
        ],
      ),
    );
  }
}
