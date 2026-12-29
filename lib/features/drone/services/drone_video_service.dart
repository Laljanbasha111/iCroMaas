import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '../models/drone_hardware_config.dart';

enum DroneVideoState {
  idle('Standby'),
  connecting('Connecting'),
  streaming('Live'),
  disconnected('Disconnected'),
  error('Stream Error');

  const DroneVideoState(this.label);
  final String label;
}

class DroneVideoService extends ChangeNotifier {
  Player? _rtspPlayer;
  VideoController? _rtspController;
  StreamSubscription<String>? _rtspErrorSub;
  StreamSubscription<bool>? _rtspPlayingSub;

  HttpClient? _mjpegClient;
  StreamSubscription<List<int>>? _mjpegSub;
  final ValueNotifier<Uint8List?> mjpegFrame = ValueNotifier<Uint8List?>(null);

  DroneVideoState _state = DroneVideoState.idle;
  VideoStreamProtocol _activeProtocol = VideoStreamProtocol.none;
  String _activeUrl = '';
  String? _errorMessage;
  bool _disposed = false;

  DroneVideoState get state => _state;
  VideoStreamProtocol get activeProtocol => _activeProtocol;
  String get activeUrl => _activeUrl;
  String? get errorMessage => _errorMessage;
  VideoController? get rtspController => _rtspController;

  Future<void> connect({
    required VideoStreamProtocol protocol,
    required String url,
  }) async {
    await disconnect();

    final cleanUrl = url.trim();
    _activeProtocol = protocol;
    _activeUrl = cleanUrl;
    _errorMessage = null;

    if (protocol == VideoStreamProtocol.none) {
      _setState(DroneVideoState.idle);
      return;
    }

    if (cleanUrl.isEmpty) {
      _errorMessage =
          'No camera stream URL configured. Set RTSP or HTTP MJPEG URL in Drone Settings.';
      _setState(DroneVideoState.error);
      return;
    }

    _setState(DroneVideoState.connecting);

    if (protocol == VideoStreamProtocol.rtsp) {
      await _startRtsp(cleanUrl);
    } else if (protocol == VideoStreamProtocol.httpMjpeg) {
      await _startMjpeg(cleanUrl);
    }
  }

  Future<void> _startRtsp(String url) async {
    try {
      final player = Player(
        configuration: const PlayerConfiguration(
          title: 'iCroMaas Drone FPV',
        ),
      );
      final controller = VideoController(player);
      _rtspPlayer = player;
      _rtspController = controller;

      _rtspPlayingSub = player.stream.playing.listen((playing) {
        if (_disposed) return;
        if (playing && _state != DroneVideoState.streaming) {
          _errorMessage = null;
          _setState(DroneVideoState.streaming);
        }
      });

      _rtspErrorSub = player.stream.error.listen((err) {
        if (_disposed || err.trim().isEmpty) return;
        _errorMessage = err;
        _setState(DroneVideoState.error);
      });

      await player.open(
        Media(
          url,
          extras: const <String, dynamic>{
            'rtsp-transport': 'tcp',
            'network-caching': 120,
          },
        ),
        play: true,
      );
      notifyListeners();
    } catch (e) {
      _errorMessage = 'RTSP connection failed: $e';
      _setState(DroneVideoState.error);
    }
  }

  Future<void> _startMjpeg(String url) async {
    try {
      final uri = Uri.parse(url);
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 8);
      _mjpegClient = client;

      final request = await client.getUrl(uri);
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException(
          'HTTP ${response.statusCode} from MJPEG stream',
          uri: uri,
        );
      }

      final buffer = <int>[];
      _mjpegSub = response.listen(
        (List<int> chunk) {
          if (_disposed) return;
          buffer.addAll(chunk);

          // Extract complete JPEG frames marked by SOI (FF D8) .. EOI (FF D9).
          while (true) {
            final start = _findMarker(buffer, 0xFF, 0xD8, 0);
            if (start == -1) {
              if (buffer.length > 2) {
                buffer.removeRange(0, buffer.length - 1);
              }
              break;
            }
            if (start > 0) {
              buffer.removeRange(0, start);
            }
            final end = _findMarker(buffer, 0xFF, 0xD9, 2);
            if (end == -1) {
              if (buffer.length > 2 * 1024 * 1024) {
                buffer.clear();
              }
              break;
            }
            final frameBytes = Uint8List.fromList(buffer.sublist(0, end + 2));
            buffer.removeRange(0, end + 2);
            mjpegFrame.value = frameBytes;
            if (_state != DroneVideoState.streaming) {
              _errorMessage = null;
              _setState(DroneVideoState.streaming);
            }
          }
        },
        onError: (Object err) {
          if (_disposed) return;
          _errorMessage = 'MJPEG stream error: $err';
          _setState(DroneVideoState.error);
        },
        onDone: () {
          if (_disposed) return;
          if (_state == DroneVideoState.streaming ||
              _state == DroneVideoState.connecting) {
            _setState(DroneVideoState.disconnected);
          }
        },
        cancelOnError: true,
      );
    } catch (e) {
      _errorMessage = 'MJPEG connection failed: $e';
      _setState(DroneVideoState.error);
    }
  }

  int _findMarker(List<int> data, int b1, int b2, int from) {
    for (int i = from; i < data.length - 1; i++) {
      if (data[i] == b1 && data[i + 1] == b2) {
        return i;
      }
    }
    return -1;
  }

  Future<void> reconnect() async {
    await connect(protocol: _activeProtocol, url: _activeUrl);
  }

  /// Captures the live video frame as a local JPEG file for inspection or
  /// sending directly into iCroMaas crop analysis.
  Future<String?> captureSnapshotToFile() async {
    Uint8List? bytes;
    if (_activeProtocol == VideoStreamProtocol.rtsp && _rtspPlayer != null) {
      bytes = await _rtspPlayer!.screenshot(format: 'image/jpeg');
    } else if (_activeProtocol == VideoStreamProtocol.httpMjpeg) {
      bytes = mjpegFrame.value;
    }

    if (bytes == null || bytes.isEmpty) {
      return null;
    }

    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/drone_frame_${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(path).writeAsBytes(bytes, flush: true);
    return path;
  }

  Future<void> disconnect() async {
    await _rtspErrorSub?.cancel();
    _rtspErrorSub = null;
    await _rtspPlayingSub?.cancel();
    _rtspPlayingSub = null;
    try {
      await _rtspPlayer?.dispose();
    } catch (_) {}
    _rtspPlayer = null;
    _rtspController = null;

    await _mjpegSub?.cancel();
    _mjpegSub = null;
    _mjpegClient?.close(force: true);
    _mjpegClient = null;
    mjpegFrame.value = null;

    if (!_disposed && _state != DroneVideoState.idle) {
      _setState(DroneVideoState.disconnected);
    }
  }

  void _setState(DroneVideoState next) {
    if (_disposed || _state == next) return;
    _state = next;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    disconnect();
    mjpegFrame.dispose();
    super.dispose();
  }
}
