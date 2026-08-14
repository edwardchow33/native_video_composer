import 'dart:ui' show Size;

/// A single clip on the timeline.
///
/// A clip references a source video file and the sub-range of that file
/// (`trimStart`..`trimEnd`) that should appear on the timeline. Trimming a
/// clip in your UI is just changing [trimStart] / [trimEnd] and pushing the
/// updated [VideoTimeline] to the controller — no file is written.
class VideoClip {
  const VideoClip({
    required this.id,
    required this.sourcePath,
    required this.trimStart,
    required this.trimEnd,
    this.volume = 1.0,
  }) : assert(trimEnd > trimStart, 'trimEnd must be greater than trimStart');

  /// Stable identifier you control (used for diffing / referencing a clip).
  final String id;

  /// Absolute path (or file:// URI) to the source video on disk.
  final String sourcePath;

  /// In-point inside the source file.
  final Duration trimStart;

  /// Out-point inside the source file.
  final Duration trimEnd;

  /// Per-clip audio volume, 0.0 (mute) .. 1.0 (full).
  final double volume;

  /// Duration this clip occupies on the timeline.
  Duration get duration => trimEnd - trimStart;

  VideoClip copyWith({
    String? id,
    String? sourcePath,
    Duration? trimStart,
    Duration? trimEnd,
    double? volume,
  }) {
    return VideoClip(
      id: id ?? this.id,
      sourcePath: sourcePath ?? this.sourcePath,
      trimStart: trimStart ?? this.trimStart,
      trimEnd: trimEnd ?? this.trimEnd,
      volume: volume ?? this.volume,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'sourcePath': sourcePath,
        'trimStartMs': trimStart.inMilliseconds,
        'trimEndMs': trimEnd.inMilliseconds,
        'volume': volume,
      };

  @override
  String toString() =>
      'VideoClip($id, $sourcePath, ${trimStart.inMilliseconds}..${trimEnd.inMilliseconds}ms, vol=$volume)';
}

/// The Edit Decision List (EDL): the ordered set of clips that make up the
/// composition. This is the single source of truth for "what the edited video
/// is". Push it to the controller to (re)build the native composition.
class VideoTimeline {
  const VideoTimeline({this.clips = const []});

  /// Clips in playback order.
  final List<VideoClip> clips;

  /// Total duration of the composed timeline.
  Duration get duration => clips.fold(
        Duration.zero,
        (total, clip) => total + clip.duration,
      );

  /// Start offset of [clip] on the global timeline.
  Duration startOf(VideoClip clip) {
    var offset = Duration.zero;
    for (final c in clips) {
      if (identical(c, clip) || c.id == clip.id) return offset;
      offset += c.duration;
    }
    return offset;
  }

  VideoTimeline copyWith({List<VideoClip>? clips}) =>
      VideoTimeline(clips: clips ?? this.clips);

  Map<String, dynamic> toMap() => {
        'clips': clips.map((c) => c.toMap()).toList(),
      };
}

/// Playback state reported by the native player.
enum ComposerState { idle, buffering, ready, playing, paused, completed, error }

/// How precise a seek should be.
///
/// During an active scrub drag use [SeekMode.fast] (snaps to the nearest
/// keyframe — cheap, stays responsive). When the drag settles use
/// [SeekMode.precise] to land exactly on the target frame.
enum SeekMode {
  /// Nearest keyframe. Cheap; may be off by up to one GOP. Use while dragging.
  fast,

  /// Exact frame. More expensive on long-GOP media. Use on settle / step.
  precise,
}

/// A request to extract thumbnails from a source file (e.g. for a filmstrip).
class ThumbnailRequest {
  const ThumbnailRequest({
    required this.sourcePath,
    required this.timestamps,
    this.size = const Size(160, 90),
    this.quality = 70,
  });

  final String sourcePath;

  /// Positions inside the source file to sample.
  final List<Duration> timestamps;

  /// Target size of each thumbnail (aspect handled natively; may letterbox).
  final Size size;

  /// JPEG quality 0..100.
  final int quality;

  Map<String, dynamic> toMap() => {
        'sourcePath': sourcePath,
        'timestampsMs': timestamps.map((t) => t.inMilliseconds).toList(),
        'width': size.width.round(),
        'height': size.height.round(),
        'quality': quality,
      };
}

/// A single extracted thumbnail.
class Thumbnail {
  const Thumbnail({required this.timestamp, required this.filePath});

  final Duration timestamp;

  /// Path to the written JPEG on disk (in the app cache dir).
  final String filePath;
}

/// Output resolution preset for [export].
enum ExportPreset { p540, p720, p1080, source }

/// Options controlling a final export.
class ExportOptions {
  const ExportOptions({
    required this.outputPath,
    this.preset = ExportPreset.p1080,
  });

  /// Absolute destination path for the exported .mp4.
  final String outputPath;

  final ExportPreset preset;

  Map<String, dynamic> toMap() => {
        'outputPath': outputPath,
        'preset': preset.name,
      };
}
