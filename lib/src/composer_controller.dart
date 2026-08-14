import 'dart:async';

import 'package:flutter/services.dart';

import 'models.dart';

/// Controls one native composition preview player.
///
/// Lifecycle:
/// 1. Create a controller: `final c = NativeVideoComposerController();`
/// 2. Mount a [NativeVideoComposerView] with this controller. When the native
///    view is created it calls [attach] and [onReady] completes.
/// 3. Push an EDL: `await c.setTimeline(timeline);`
/// 4. Drive playback: [play], [pause], [seekTo]; observe [positionStream] /
///    [stateStream].
/// 5. [dispose] when done.
///
/// Rebuilding the composition (e.g. after a trim) is done by calling
/// [setTimeline] again. Natively this is an in-memory recompose + swap of the
/// player item — milliseconds, no file written, no re-encode.
class NativeVideoComposerController {
  NativeVideoComposerController();

  MethodChannel? _channel;
  StreamSubscription<dynamic>? _eventSub;

  final _ready = Completer<void>();
  final _positionController = StreamController<Duration>.broadcast();
  final _stateController = StreamController<ComposerState>.broadcast();

  ComposerState _state = ComposerState.idle;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _disposed = false;

  /// Completes once the native view is created and this controller is wired.
  Future<void> get onReady => _ready.future;

  /// Latest playhead position emitted by the native player.
  Duration get position => _position;

  /// Total duration of the current composition.
  Duration get duration => _duration;

  /// Latest playback state.
  ComposerState get state => _state;

  /// Playhead updates (~30/sec while playing, plus on every seek).
  Stream<Duration> get positionStream => _positionController.stream;

  /// Playback state transitions.
  Stream<ComposerState> get stateStream => _stateController.stream;

  /// Called by [NativeVideoComposerView] once the platform view exists.
  /// You normally do not call this directly.
  void attach(int viewId) {
    if (_disposed) return;
    _channel = MethodChannel('native_video_composer/player/$viewId');
    _eventSub = EventChannel('native_video_composer/player/$viewId/events')
        .receiveBroadcastStream()
        .listen(_onEvent, onError: (Object e) {
      _emitState(ComposerState.error);
    });
    if (!_ready.isCompleted) _ready.complete();
  }

  void _onEvent(dynamic event) {
    if (event is! Map) return;
    switch (event['type']) {
      case 'position':
        _position = Duration(milliseconds: (event['positionMs'] as num).toInt());
        _positionController.add(_position);
        break;
      case 'duration':
        _duration = Duration(milliseconds: (event['durationMs'] as num).toInt());
        break;
      case 'state':
        final name = event['state'] as String;
        _emitState(ComposerState.values.firstWhere(
          (s) => s.name == name,
          orElse: () => ComposerState.idle,
        ));
        break;
    }
  }

  void _emitState(ComposerState s) {
    _state = s;
    _stateController.add(s);
  }

  Future<T> _invoke<T>(String method, [Map<String, dynamic>? args]) async {
    await onReady;
    final channel = _channel;
    if (channel == null) {
      throw StateError('Controller not attached to a view.');
    }
    return await channel.invokeMethod<T>(method, args) as T;
  }

  /// (Re)build the native composition from [timeline] and load it into the
  /// player. Returns the composed total [Duration]. Call this on first load
  /// and after any edit (trim / reorder / add / remove clip).
  Future<Duration> setTimeline(VideoTimeline timeline) async {
    final ms = await _invoke<int>('setTimeline', timeline.toMap());
    _duration = Duration(milliseconds: ms);
    return _duration;
  }

  Future<void> play() => _invoke<void>('play');

  Future<void> pause() => _invoke<void>('pause');

  /// Seek the composition to [position].
  ///
  /// Use [SeekMode.fast] while a scrub drag is in flight and
  /// [SeekMode.precise] when it settles. See [SeekMode].
  Future<void> seekTo(Duration position, {SeekMode mode = SeekMode.precise}) {
    return _invoke<void>('seek', {
      'positionMs': position.inMilliseconds,
      'precise': mode == SeekMode.precise,
    });
  }

  /// Set overall player volume (0.0 .. 1.0).
  Future<void> setVolume(double volume) =>
      _invoke<void>('setVolume', {'volume': volume.clamp(0.0, 1.0)});

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await _channel?.invokeMethod<void>('dispose');
    } catch (_) {}
    await _eventSub?.cancel();
    await _positionController.close();
    await _stateController.close();
  }
}
