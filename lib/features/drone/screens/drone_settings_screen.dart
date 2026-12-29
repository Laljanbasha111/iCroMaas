import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/drone_hardware_config.dart';
import '../providers/drone_control_provider.dart';

class DroneSettingsScreen extends StatefulWidget {
  const DroneSettingsScreen({super.key});

  @override
  State<DroneSettingsScreen> createState() => _DroneSettingsScreenState();
}

class _DroneSettingsScreenState extends State<DroneSettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _manufacturerCtrl;
  late TextEditingController _modelCtrl;
  late TextEditingController _fcCtrl;
  late TextEditingController _hostCtrl;
  late TextEditingController _portCtrl;
  late TextEditingController _localPortCtrl;
  late TextEditingController _videoUrlCtrl;
  late TextEditingController _maxAltCtrl;
  late TextEditingController _geofenceCtrl;
  late TextEditingController _minBattPctCtrl;
  late TextEditingController _minBattVoltCtrl;
  late TextEditingController _minGpsSatsCtrl;

  late DroneProtocolType _protocol;
  late DroneTransportType _transportType;
  late int _baudRate;
  late int _telemetryRateHz;
  late ManualControlMethod _manualMethod;
  late VideoStreamProtocol _videoProtocol;
  late bool _autoReconnect;
  late bool _requireGps;

  @override
  void initState() {
    super.initState();
    final cfg = context.read<DroneControlProvider>().config;
    _manufacturerCtrl = TextEditingController(text: cfg.manufacturer);
    _modelCtrl = TextEditingController(text: cfg.modelName);
    _fcCtrl = TextEditingController(text: cfg.flightController);
    _hostCtrl = TextEditingController(text: cfg.host);
    _portCtrl = TextEditingController(text: cfg.port.toString());
    _localPortCtrl =
        TextEditingController(text: cfg.localListenPort.toString());
    _videoUrlCtrl = TextEditingController(text: cfg.videoStreamUrl);
    _maxAltCtrl =
        TextEditingController(text: cfg.maxAltitudeMeters.toStringAsFixed(0));
    _geofenceCtrl = TextEditingController(
      text: cfg.geofenceRadiusMeters.toStringAsFixed(0),
    );
    _minBattPctCtrl =
        TextEditingController(text: cfg.minBatteryPercent.toStringAsFixed(0));
    _minBattVoltCtrl =
        TextEditingController(text: cfg.minBatteryVoltage.toStringAsFixed(1));
    _minGpsSatsCtrl =
        TextEditingController(text: cfg.minGpsSatellites.toString());

    _protocol = cfg.protocol;
    _transportType = cfg.transportType;
    _baudRate = cfg.baudRate;
    _telemetryRateHz = cfg.telemetryRateHz;
    _manualMethod = cfg.manualControlMethod;
    _videoProtocol = cfg.videoProtocol;
    _autoReconnect = cfg.autoReconnect;
    _requireGps = cfg.requireGpsForFlight;
  }

  @override
  void dispose() {
    _manufacturerCtrl.dispose();
    _modelCtrl.dispose();
    _fcCtrl.dispose();
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _localPortCtrl.dispose();
    _videoUrlCtrl.dispose();
    _maxAltCtrl.dispose();
    _geofenceCtrl.dispose();
    _minBattPctCtrl.dispose();
    _minBattVoltCtrl.dispose();
    _minGpsSatsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final provider = context.read<DroneControlProvider>();
    final current = provider.config;

    final updated = current.copyWith(
      manufacturer: _manufacturerCtrl.text.trim(),
      modelName: _modelCtrl.text.trim(),
      flightController: _fcCtrl.text.trim(),
      protocol: _protocol,
      transportType: _transportType,
      baudRate: _baudRate,
      host: _hostCtrl.text.trim(),
      port: int.tryParse(_portCtrl.text.trim()) ?? current.port,
      localListenPort:
          int.tryParse(_localPortCtrl.text.trim()) ?? current.localListenPort,
      telemetryRateHz: _telemetryRateHz,
      manualControlMethod: _manualMethod,
      autoReconnect: _autoReconnect,
      videoProtocol: _videoProtocol,
      videoStreamUrl: _videoUrlCtrl.text.trim(),
      maxAltitudeMeters:
          double.tryParse(_maxAltCtrl.text.trim()) ?? current.maxAltitudeMeters,
      geofenceRadiusMeters: double.tryParse(_geofenceCtrl.text.trim()) ??
          current.geofenceRadiusMeters,
      minBatteryPercent: double.tryParse(_minBattPctCtrl.text.trim()) ??
          current.minBatteryPercent,
      minBatteryVoltage: double.tryParse(_minBattVoltCtrl.text.trim()) ??
          current.minBatteryVoltage,
      minGpsSatellites:
          int.tryParse(_minGpsSatsCtrl.text.trim()) ?? current.minGpsSatellites,
      requireGpsForFlight: _requireGps,
    );

    await provider.updateConfig(updated);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Drone hardware & safety configuration saved.'),
        backgroundColor: Color(0xFF2E7D32),
      ),
    );
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090D16),
      appBar: AppBar(
        backgroundColor: const Color(0xFF111827),
        foregroundColor: Colors.white,
        title: const Text('Drone Hardware & Safety'),
        actions: [
          TextButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save, color: Colors.greenAccent),
            label: const Text(
              'Save',
              style: TextStyle(
                color: Colors.greenAccent,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildSectionHeader('Aircraft Profile'),
            _buildTextField(_manufacturerCtrl, 'Manufacturer'),
            _buildTextField(_modelCtrl, 'Drone Model'),
            _buildTextField(_fcCtrl, 'Flight Controller / Firmware'),

            const SizedBox(height: 16),
            _buildSectionHeader('Communication & Link'),
            _buildDropdown<DroneTransportType>(
              label: 'Connection Type',
              value: _transportType,
              items: DroneTransportType.values,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _transportType = v),
            ),
            if (_transportType == DroneTransportType.devSimulator)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber),
                ),
                child: const Text(
                  'Development Simulator Mode is strictly for UI/bench testing. It never connects to or controls a physical drone.',
                  style: TextStyle(color: Colors.amber, fontSize: 12),
                ),
              ),
            _buildDropdown<DroneProtocolType>(
              label: 'MAVLink Protocol Version',
              value: _protocol,
              items: DroneProtocolType.values,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _protocol = v),
            ),
            if (_transportType == DroneTransportType.usbSerial)
              _buildDropdown<int>(
                label: 'Serial Baud Rate (SiK=57600, USB=115200)',
                value: _baudRate,
                items: const <int>[9600, 38400, 57600, 115200, 230400, 921600],
                labelOf: (v) => '$v bps',
                onChanged: (v) => setState(() => _baudRate = v),
              ),
            if (_transportType == DroneTransportType.udp ||
                _transportType == DroneTransportType.tcp) ...[
              _buildTextField(_hostCtrl, 'Drone / Bridge IP Address'),
              _buildTextField(_portCtrl, 'Remote Port (e.g. 14550)', isNumber: true),
              if (_transportType == DroneTransportType.udp)
                _buildTextField(
                  _localPortCtrl,
                  'Local UDP Listen Port',
                  isNumber: true,
                ),
            ],
            _buildDropdown<ManualControlMethod>(
              label: 'Joystick Control Method',
              value: _manualMethod,
              items: ManualControlMethod.values,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _manualMethod = v),
            ),
            _buildDropdown<int>(
              label: 'Telemetry Request Rate',
              value: _telemetryRateHz,
              items: const <int>[2, 4, 8, 10],
              labelOf: (v) => '$v Hz',
              onChanged: (v) => setState(() => _telemetryRateHz = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Safe Auto-Reconnect on Link Loss',
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
              subtitle: const Text(
                'Reconnects telemetry only; never auto-arms or auto-launches.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              value: _autoReconnect,
              onChanged: (v) => setState(() => _autoReconnect = v),
            ),

            const SizedBox(height: 16),
            _buildSectionHeader('Companion / Wi-Fi Camera Stream'),
            _buildDropdown<VideoStreamProtocol>(
              label: 'Video Stream Protocol',
              value: _videoProtocol,
              items: VideoStreamProtocol.values,
              labelOf: (v) => v.label,
              onChanged: (v) => setState(() => _videoProtocol = v),
            ),
            if (_videoProtocol != VideoStreamProtocol.none)
              _buildTextField(
                _videoUrlCtrl,
                _videoProtocol == VideoStreamProtocol.rtsp
                    ? 'RTSP URL (e.g. rtsp://192.168.4.1:8554/cam)'
                    : 'HTTP MJPEG URL (e.g. http://192.168.4.1:8080/stream.mjpg)',
                required: false,
              ),

            const SizedBox(height: 16),
            _buildSectionHeader('Flight Safety & Geofence Limits'),
            _buildTextField(_maxAltCtrl, 'Max Altitude Limit (meters)', isNumber: true),
            _buildTextField(_geofenceCtrl, 'Geofence Radius (meters)', isNumber: true),
            _buildTextField(_minBattPctCtrl, 'Low Battery Threshold (%)', isNumber: true),
            _buildTextField(_minBattVoltCtrl, 'Low Battery Voltage (V)', isNumber: true),
            _buildTextField(_minGpsSatsCtrl, 'Minimum GPS Satellites', isNumber: true),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Require GPS 3D Fix Before Arm / Takeoff',
                style: TextStyle(color: Colors.white, fontSize: 14),
              ),
              subtitle: const Text(
                'Disable only for indoor bench/stabilize testing without props.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
              value: _requireGps,
              onChanged: (v) => setState(() => _requireGps = v),
            ),

            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: ElevatedButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check),
                label: const Text('Save Configuration'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2E7D32),
                  foregroundColor: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          color: Colors.greenAccent,
          fontSize: 12,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _buildTextField(
    TextEditingController controller,
    String label, {
    bool isNumber = false,
    bool required = true,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: controller,
        keyboardType: isNumber
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white60),
          filled: true,
          fillColor: const Color(0xFF111827),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white12),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white12),
          ),
        ),
        validator: (value) {
          if (!required) return null;
          if (value == null || value.trim().isEmpty) {
            return 'Required';
          }
          if (isNumber && double.tryParse(value.trim()) == null) {
            return 'Enter a valid number';
          }
          return null;
        },
      ),
    );
  }

  Widget _buildDropdown<T>({
    required String label,
    required T value,
    required List<T> items,
    required String Function(T) labelOf,
    required ValueChanged<T> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<T>(
        value: value,
        dropdownColor: const Color(0xFF1F2937),
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white60),
          filled: true,
          fillColor: const Color(0xFF111827),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white12),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: const BorderSide(color: Colors.white12),
          ),
        ),
        items: items
            .map(
              (item) => DropdownMenuItem<T>(
                value: item,
                child: Text(labelOf(item), overflow: TextOverflow.ellipsis),
              ),
            )
            .toList(growable: false),
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}
