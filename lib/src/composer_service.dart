import 'dart:async';

import 'package:flutter/services.dart';

import 'models.dart';

/// Stateless, view-independent operations: thumbnail extraction (for building
/// a timeline filmstrip) and final export. These do not require a
/// [NativeVideoComposerView] to be mounted.
class NativeVideoComposer {
  NativeVideoComposer._();

  static const MethodChannel _channel =
      MethodChannel('native_video_composer/global');

  /// Extract thumbnails from a source file at the requested [timestamps].
  ///
  /// Natively uses AVAssetImageGenerator (iOS) / MediaMetadataRetriever
  /// (Android). Thumbnails are written as JPEGs into the app cache dir and the
  /// file paths returned. Use large numbers of timestamps in one call — the
  /// native side extracts them in a single pass where possible.
  static Future<List<Thumbnail>> generateThumbnails(
    ThumbnailRequest request,
  ) async {
    final result = await _channel.invokeListMethod<Map<dynamic, dynamic>>(
      'generateThumbnails',
      request.toMap(),
    );
    if (result == null) return const [];
    return result
        .map((m) => Thumbnail(
              timestamp: Duration(milliseconds: (m['timestampMs'] as num).toInt()),
              filePath: m['filePath'] as String,
            ))
        .toList();
  }

  /// Export the [timeline] to a single .mp4 at full quality using the original
  /// source files (not proxies). Natively uses AVAssetExportSession (iOS) /
  /// Media3 Transformer (Android).
  ///
  /// [onProgress] receives values in 0.0 .. 1.0. Returns the output path.
  static Future<String> export(
    VideoTimeline timeline,
    ExportOptions options, {
    void Function(double progress)? onProgress,
  }) async {
    StreamSubscription<dynamic>? progressSub;
    if (onProgress != null) {
      progressSub = const EventChannel('native_video_composer/export/progress')
          .receiveBroadcastStream()
          .listen((event) {
        if (event is num) onProgress(event.toDouble());
      });
    }
    try {
      final path = await _channel.invokeMethod<String>('export', {
        ...timeline.toMap(),
        ...options.toMap(),
      });
      return path!;
    } finally {
      await progressSub?.cancel();
    }
  }

  /// Read the duration of a source file.
  static Future<Duration> readDuration(String sourcePath) async {
    final ms = await _channel.invokeMethod<int>('readDuration', {
      'sourcePath': sourcePath,
    });
    return Duration(milliseconds: ms ?? 0);
  }
}
