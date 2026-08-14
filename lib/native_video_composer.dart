/// A no-ffmpeg, native video composition + preview plugin for Flutter.
///
/// Exposes native editing primitives (AVFoundation on iOS, AndroidX Media3 on
/// Android) to your own Flutter UI:
///
/// * [NativeVideoComposerView] — a platform-native preview surface.
/// * [NativeVideoComposerController] — set an EDL ([VideoTimeline]), play,
///   pause, and scrub with [SeekMode] tolerance control. Rebuilding after a
///   trim is an in-memory recompose — no file written.
/// * [NativeVideoComposer] — view-independent thumbnail extraction (filmstrip)
///   and final export.
///
/// You build the timeline UI (filmstrip, trim handles, buttons) in Flutter and
/// drive it through these APIs. See the README for the architecture.
library;

export 'src/models.dart';
export 'src/composer_controller.dart';
export 'src/composer_view.dart';
export 'src/composer_service.dart';
export 'src/timeline_editor.dart';
