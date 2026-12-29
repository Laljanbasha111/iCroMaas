import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../models/drone_hardware_config.dart';
import '../services/drone_video_service.dart';

class DroneVideoPanel extends StatelessWidget {
  final DroneVideoService videoService;
  final VideoStreamProtocol configuredProtocol;
  final String configuredUrl;
  final bool isFullScreen;
  final VoidCallback onToggleFullScreen;
  final VoidCallback onConnectOrReconnect;
  final VoidCallback? onOpenSettings;
  final Future<void> Function()? onCaptureAnalyze;

  const DroneVideoPanel({
    super.key,
    required this.videoService,
    required this.configuredProtocol,
    required this.configuredUrl,
    required this.isFullScreen,
    required this.onToggleFullScreen,
    required this.onConnectOrReconnect,
    this.onOpenSettings,
    this.onCaptureAnalyze,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: videoService,
      builder: (context, _) {
        final state = videoService.state;
        return Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0A0D14),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: state == DroneVideoState.streaming
                  ? const Color(0xFF2E7D32)
                  : Colors.white12,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildStreamSurface(state),
              _buildTopOverlay(state),
              _buildBottomOverlay(state),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStreamSurface(DroneVideoState state) {
    if (configuredProtocol == VideoStreamProtocol.none ||
        configuredUrl.trim().isEmpty) {
      return _buildPlaceholder(
        icon: Icons.videocam_off_outlined,
        title: 'Live Camera Not Configured',
        subtitle:
            'Set your Companion Pi RTSP or HTTP MJPEG URL in Drone Settings.',
        actionLabel: 'Configure Camera',
        onAction: onOpenSettings,
      );
    }

    if (state == DroneVideoState.connecting) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: Color(0xFF4CAF50)),
            SizedBox(height: 12),
            Text(
              'Connecting to live drone video...',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (state == DroneVideoState.error || state == DroneVideoState.disconnected) {
      return _buildPlaceholder(
        icon: Icons.signal_wifi_off,
        title: state == DroneVideoState.error
            ? 'Camera Stream Error'
            : 'Camera Disconnected',
        subtitle: videoService.errorMessage ?? configuredUrl,
        actionLabel: 'Reconnect Stream',
        onAction: onConnectOrReconnect,
      );
    }

    if (state == DroneVideoState.idle) {
      return _buildPlaceholder(
        icon: Icons.live_tv,
        title: '${configuredProtocol.label} Ready',
        subtitle: configuredUrl,
        actionLabel: 'Connect Video',
        onAction: onConnectOrReconnect,
      );
    }

    if (videoService.activeProtocol == VideoStreamProtocol.rtsp &&
        videoService.rtspController != null) {
      return Video(
        controller: videoService.rtspController!,
        fit: BoxFit.contain,
        controls: NoVideoControls,
      );
    }

    if (videoService.activeProtocol == VideoStreamProtocol.httpMjpeg) {
      return ValueListenableBuilder<Uint8List?>(
        valueListenable: videoService.mjpegFrame,
        builder: (context, frame, _) {
          if (frame == null) {
            return const Center(
              child: CircularProgressIndicator(color: Color(0xFF4CAF50)),
            );
          }
          return Image.memory(
            frame,
            gaplessPlayback: true,
            fit: BoxFit.contain,
          );
        },
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildPlaceholder({
    required IconData icon,
    required String title,
    required String subtitle,
    required String actionLabel,
    VoidCallback? onAction,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 42, color: Colors.white38),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            if (onAction != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(actionLabel),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white24),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTopOverlay(DroneVideoState state) {
    final badgeColor = switch (state) {
      DroneVideoState.streaming => const Color(0xFF2E7D32),
      DroneVideoState.connecting => const Color(0xFFF57C00),
      DroneVideoState.error => const Color(0xFFC62828),
      _ => Colors.black54,
    };

    return Positioned(
      top: 8,
      left: 8,
      right: 8,
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: badgeColor,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  state == DroneVideoState.streaming
                      ? Icons.fiber_manual_record
                      : Icons.videocam,
                  color: Colors.white,
                  size: 12,
                ),
                const SizedBox(width: 5),
                Text(
                  'CAM: ${state.label.toUpperCase()}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: isFullScreen ? 'Exit Full Screen' : 'Full Screen',
            onPressed: onToggleFullScreen,
            style: IconButton.styleFrom(backgroundColor: Colors.black54),
            icon: Icon(
              isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
              color: Colors.white,
              size: 20,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomOverlay(DroneVideoState state) {
    if (state != DroneVideoState.streaming) {
      return const SizedBox.shrink();
    }
    return Positioned(
      bottom: 8,
      right: 8,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (onCaptureAnalyze != null)
            ElevatedButton.icon(
              onPressed: onCaptureAnalyze,
              icon: const Icon(Icons.eco, size: 16),
              label: const Text('Analyze Frame'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
