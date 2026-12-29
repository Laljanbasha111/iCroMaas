import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../models/drone_hardware_config.dart';
import '../models/drone_telemetry.dart';

abstract class DroneTransport {
  DroneTransportType get transportType;
  bool get isSimulated => false;
  bool get isConnected;

  Stream<Uint8List> get incomingBytes;
  Stream<String> get disconnectEvents;

  Future<List<DroneDiscoveredDevice>> scanDevices(DroneHardwareConfig config);
  Future<void> connect(
    DroneDiscoveredDevice? device,
    DroneHardwareConfig config,
  );
  Future<void> sendBytes(Uint8List bytes);
  Future<void> disconnect();
  Future<void> dispose();
}

/// Real Android USB OTG Serial transport (SiK 433/915MHz radios, FTDI/RFD900,
/// CP210x, CH340, and direct Pixhawk/Cube/SpeedyBee CDC ACM).
class UsbSerialDroneTransport implements DroneTransport {
  static const MethodChannel _methodChannel =
      MethodChannel('com.icromaas.drone/usb_serial');
  static const EventChannel _eventChannel =
      EventChannel('com.icromaas.drone/usb_serial_events');

  final StreamController<Uint8List> _bytesController =
      StreamController<Uint8List>.broadcast();
  final StreamController<String> _disconnectController =
      StreamController<String>.broadcast();

  StreamSubscription<dynamic>? _eventSubscription;
  bool _connected = false;

  @override
  DroneTransportType get transportType => DroneTransportType.usbSerial;

  @override
  bool get isSimulated => false;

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
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'USB OTG Serial telemetry is currently supported on Android only.',
      );
    }

    final rawList =
        await _methodChannel.invokeListMethod<dynamic>('listDevices') ??
            const <dynamic>[];

    return rawList.whereType<Map<dynamic, dynamic>>().map((raw) {
      final deviceId = (raw['deviceId'] as num?)?.toInt() ?? 0;
      final vendorId = (raw['vendorId'] as num?)?.toInt();
      final productId = (raw['productId'] as num?)?.toInt();
      final driver = raw['driver']?.toString() ?? 'USB Serial';
      final productName = raw['productName']?.toString().trim();
      final manufacturer = raw['manufacturerName']?.toString().trim();
      final deviceName = raw['deviceName']?.toString() ?? 'USB Device';
      final displayName = (productName != null && productName.isNotEmpty)
          ? productName
          : (manufacturer != null && manufacturer.isNotEmpty)
              ? '$manufacturer Telemetry'
              : 'USB Telemetry ($driver)';

      final vidHex = vendorId != null
          ? '0x${vendorId.toRadixString(16).padLeft(4, '0')}'
          : '?';
      final pidHex = productId != null
          ? '0x${productId.toRadixString(16).padLeft(4, '0')}'
          : '?';

      return DroneDiscoveredDevice(
        id: 'usb:$deviceId',
        name: displayName,
        transportType: DroneTransportType.usbSerial,
        subtitle: '$driver • VID:$vidHex PID:$pidHex • $deviceName',
        usbDeviceId: deviceId,
        vendorId: vendorId,
        productId: productId,
        driverName: driver,
      );
    }).toList(growable: false);
  }

  @override
  Future<void> connect(
    DroneDiscoveredDevice? device,
    DroneHardwareConfig config,
  ) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError(
        'USB OTG Serial telemetry is supported on Android devices.',
      );
    }

    var targetDevice = device;
    if (targetDevice == null) {
      final devices = await scanDevices(config);
      if (devices.isEmpty) {
        throw StateError(
          'No USB OTG serial telemetry radio or flight controller detected. '
          'Check OTG adapter and cable.',
        );
      }
      targetDevice = devices.first;
    }

    final usbDeviceId = targetDevice.usbDeviceId;
    if (usbDeviceId == null) {
      throw ArgumentError('Missing USB deviceId for selected device.');
    }

    await _ensureEventSubscription();

    final opened = await _methodChannel.invokeMethod<bool>(
          'connect',
          <String, dynamic>{
            'deviceId': usbDeviceId,
            'portIndex': 0,
            'baudRate': config.baudRate,
          },
        ) ??
        false;

    if (!opened) {
      throw StateError('Unable to open USB serial port.');
    }
    _connected = true;
  }

  Future<void> _ensureEventSubscription() async {
    await _eventSubscription?.cancel();
    _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
      (dynamic event) {
        if (event is! Map) return;
        final type = event['type']?.toString();
        if (type == 'data') {
          final bytes = event['bytes'];
          if (bytes is Uint8List && bytes.isNotEmpty) {
            _bytesController.add(bytes);
          }
        } else if (type == 'disconnected') {
          _connected = false;
          final reason =
              event['reason']?.toString() ?? 'USB serial disconnected';
          _disconnectController.add(reason);
        } else if (type == 'error') {
          final message = event['message']?.toString() ?? 'USB serial error';
          debugPrint('USB serial event error: $message');
        }
      },
      onError: (Object error) {
        _connected = false;
        _disconnectController.add('USB stream error: $error');
      },
    );
  }

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    if (!_connected) return;
    try {
      await _methodChannel.invokeMethod<bool>(
        'write',
        <String, dynamic>{'bytes': bytes},
      );
    } on PlatformException catch (e) {
      if (e.code == 'NOT_CONNECTED' || e.code == 'USB_WRITE_FAILED') {
        _connected = false;
        _disconnectController.add(e.message ?? 'USB write failed');
      }
      rethrow;
    }
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _eventSubscription?.cancel();
    _eventSubscription = null;
    if (Platform.isAndroid) {
      try {
        await _methodChannel.invokeMethod<bool>('disconnect');
      } catch (_) {}
    }
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _bytesController.close();
    await _disconnectController.close();
  }
}

/// Real MAVLink over UDP (Wi-Fi telemetry bridges like ESP8266/ESP32/Pi/MAVProxy).
class UdpMavlinkTransport implements DroneTransport {
  final StreamController<Uint8List> _bytesController =
      StreamController<Uint8List>.broadcast();
  final StreamController<String> _disconnectController =
      StreamController<String>.broadcast();

  RawDatagramSocket? _socket;
  StreamSubscription<RawSocketEvent>? _subscription;
  InternetAddress? _remoteAddress;
  int? _remotePort;
  bool _connected = false;

  @override
  DroneTransportType get transportType => DroneTransportType.udp;

  @override
  bool get isSimulated => false;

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
    return <DroneDiscoveredDevice>[
      DroneDiscoveredDevice(
        id: 'udp:${config.host}:${config.port}',
        name: 'MAVLink UDP (${config.host}:${config.port})',
        transportType: DroneTransportType.udp,
        subtitle: 'Listen local :${config.localListenPort} -> ${config.host}:${config.port}',
        host: config.host,
        port: config.port,
      ),
    ];
  }

  @override
  Future<void> connect(
    DroneDiscoveredDevice? device,
    DroneHardwareConfig config,
  ) async {
    await disconnect();

    final host = device?.host ?? config.host;
    final port = device?.port ?? config.port;
    _remotePort = port;
    if (host.trim().isNotEmpty) {
      final resolved = await InternetAddress.lookup(host.trim());
      if (resolved.isNotEmpty) {
        _remoteAddress = resolved.first;
      }
    }

    _socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      config.localListenPort,
      reuseAddress: true,
    );
    _connected = true;

    _subscription = _socket!.listen(
      (RawSocketEvent event) {
        if (event == RawSocketEvent.read) {
          Datagram? dg;
          while ((dg = _socket?.receive()) != null) {
            _remoteAddress = dg!.address;
            _remotePort = dg.port;
            if (dg.data.isNotEmpty) {
              _bytesController.add(dg.data);
            }
          }
        } else if (event == RawSocketEvent.closed) {
          if (_connected) {
            _connected = false;
            _disconnectController.add('UDP socket closed');
          }
        }
      },
      onError: (Object error) {
        _connected = false;
        _disconnectController.add('UDP error: $error');
      },
    );
  }

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    final socket = _socket;
    final addr = _remoteAddress;
    final port = _remotePort;
    if (!_connected || socket == null || addr == null || port == null) {
      return;
    }
    socket.send(bytes, addr, port);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _subscription?.cancel();
    _subscription = null;
    _socket?.close();
    _socket = null;
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _bytesController.close();
    await _disconnectController.close();
  }
}

/// Real MAVLink over TCP (e.g. Wi-Fi serial server or companion proxy).
class TcpMavlinkTransport implements DroneTransport {
  final StreamController<Uint8List> _bytesController =
      StreamController<Uint8List>.broadcast();
  final StreamController<String> _disconnectController =
      StreamController<String>.broadcast();

  Socket? _socket;
  StreamSubscription<Uint8List>? _subscription;
  bool _connected = false;

  @override
  DroneTransportType get transportType => DroneTransportType.tcp;

  @override
  bool get isSimulated => false;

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
    return <DroneDiscoveredDevice>[
      DroneDiscoveredDevice(
        id: 'tcp:${config.host}:${config.port}',
        name: 'MAVLink TCP (${config.host}:${config.port})',
        transportType: DroneTransportType.tcp,
        subtitle: 'TCP endpoint ${config.host}:${config.port}',
        host: config.host,
        port: config.port,
      ),
    ];
  }

  @override
  Future<void> connect(
    DroneDiscoveredDevice? device,
    DroneHardwareConfig config,
  ) async {
    await disconnect();
    final host = device?.host ?? config.host;
    final port = device?.port ?? config.port;

    _socket = await Socket.connect(
      host,
      port,
      timeout: const Duration(seconds: 8),
    );
    _socket!.setOption(SocketOption.tcpNoDelay, true);
    _connected = true;

    _subscription = _socket!.listen(
      (Uint8List data) {
        if (data.isNotEmpty) {
          _bytesController.add(data);
        }
      },
      onDone: () {
        if (_connected) {
          _connected = false;
          _disconnectController.add('TCP connection closed by remote host');
        }
      },
      onError: (Object error) {
        if (_connected) {
          _connected = false;
          _disconnectController.add('TCP error: $error');
        }
      },
      cancelOnError: true,
    );
  }

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    final socket = _socket;
    if (!_connected || socket == null) return;
    socket.add(bytes);
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket?.destroy();
    _socket = null;
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _bytesController.close();
    await _disconnectController.close();
  }
}

/// Optional BLE UART bridge transport using flutter_blue_plus.
class BleDroneTransport implements DroneTransport {
  final StreamController<Uint8List> _bytesController =
      StreamController<Uint8List>.broadcast();
  final StreamController<String> _disconnectController =
      StreamController<String>.broadcast();

  final Map<String, BluetoothDevice> _foundDevices = <String, BluetoothDevice>{};
  BluetoothDevice? _device;
  BluetoothCharacteristic? _txChar;
  BluetoothCharacteristic? _rxChar;
  StreamSubscription<List<int>>? _rxSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  bool _connected = false;

  @override
  DroneTransportType get transportType => DroneTransportType.bluetoothBle;

  @override
  bool get isSimulated => false;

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
    _foundDevices.clear();
    final discovered = <String, DroneDiscoveredDevice>{};

    final sub = FlutterBluePlus.scanResults.listen((results) {
      for (final r in results) {
        final id = r.device.remoteId.str;
        _foundDevices[id] = r.device;
        final name = r.device.platformName.isNotEmpty
            ? r.device.platformName
            : (r.advertisementData.advName.isNotEmpty
                ? r.advertisementData.advName
                : 'BLE Device $id');
        discovered[id] = DroneDiscoveredDevice(
          id: 'ble:$id',
          name: name,
          transportType: DroneTransportType.bluetoothBle,
          subtitle: 'BLE • RSSI ${r.rssi} dBm • $id',
          bleRemoteId: id,
        );
      }
    });

    try {
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 5),
      );
      await Future<void>.delayed(const Duration(seconds: 5));
    } finally {
      await FlutterBluePlus.stopScan();
      await sub.cancel();
    }

    return discovered.values.toList(growable: false);
  }

  @override
  Future<void> connect(
    DroneDiscoveredDevice? device,
    DroneHardwareConfig config,
  ) async {
    await disconnect();
    final remoteId = device?.bleRemoteId;
    if (remoteId == null) {
      throw ArgumentError('Select a BLE telemetry device first.');
    }

    final target =
        _foundDevices[remoteId] ?? BluetoothDevice.fromId(remoteId);
    await target.connect(timeout: const Duration(seconds: 15));
    _device = target;

    final services = await target.discoverServices();
    final serviceTarget = config.bleServiceUuid.toLowerCase();
    final txTarget = config.bleTxCharacteristicUuid.toLowerCase();
    final rxTarget = config.bleRxCharacteristicUuid.toLowerCase();

    for (final s in services) {
      if (s.uuid.str.toLowerCase() == serviceTarget) {
        for (final c in s.characteristics) {
          final cu = c.uuid.str.toLowerCase();
          if (cu == txTarget) _txChar = c;
          if (cu == rxTarget) _rxChar = c;
        }
      }
    }

    if (_txChar == null || _rxChar == null) {
      await disconnect();
      throw StateError(
        'BLE UART characteristics not found on device. '
        'Verify BLE UUIDs in Drone Settings.',
      );
    }

    await _rxChar!.setNotifyValue(true);
    _rxSub = _rxChar!.onValueReceived.listen((bytes) {
      if (bytes.isNotEmpty) {
        _bytesController.add(Uint8List.fromList(bytes));
      }
    });

    _connSub = target.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected && _connected) {
        _connected = false;
        _disconnectController.add('BLE device disconnected');
      }
    });

    _connected = true;
  }

  @override
  Future<void> sendBytes(Uint8List bytes) async {
    final tx = _txChar;
    if (!_connected || tx == null) return;
    const maxChunk = 20;
    for (int offset = 0; offset < bytes.length; offset += maxChunk) {
      final end = (offset + maxChunk < bytes.length)
          ? offset + maxChunk
          : bytes.length;
      await tx.write(
        bytes.sublist(offset, end),
        withoutResponse: tx.properties.writeWithoutResponse,
      );
    }
  }

  @override
  Future<void> disconnect() async {
    _connected = false;
    await _rxSub?.cancel();
    _rxSub = null;
    await _connSub?.cancel();
    _connSub = null;
    try {
      await _device?.disconnect();
    } catch (_) {}
    _device = null;
    _txChar = null;
    _rxChar = null;
  }

  @override
  Future<void> dispose() async {
    await disconnect();
    await _bytesController.close();
    await _disconnectController.close();
  }
}
