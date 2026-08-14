import 'package:flutter/foundation.dart';

import 'models.dart';

/// An editable [VideoTimeline] with undo/redo.
///
/// The timeline is immutable data, so history is just a stack of snapshots —
/// cheap to keep. Mutate through the helper methods; each records an undo
/// checkpoint. Listen (it's a [ChangeNotifier]) to rebuild your UI, and push
/// [timeline] to a `NativeVideoComposerController.setTimeline` whenever it
/// changes.
///
/// Drag coalescing: wrap a continuous gesture (e.g. dragging a trim handle) in
/// [beginTransaction] / [commitTransaction] so the whole drag becomes a single
/// undo step instead of one per frame.
class TimelineEditor extends ChangeNotifier {
  TimelineEditor([VideoTimeline initial = const VideoTimeline()])
      : _timeline = initial;

  VideoTimeline _timeline;
  final List<VideoTimeline> _undoStack = [];
  final List<VideoTimeline> _redoStack = [];

  VideoTimeline? _transactionBaseline;

  /// Current timeline (the EDL to push to the controller).
  VideoTimeline get timeline => _timeline;

  List<VideoClip> get clips => _timeline.clips;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  // ---------------------------------------------------------------------------
  // History plumbing
  // ---------------------------------------------------------------------------

  void _apply(VideoTimeline next, {bool record = true}) {
    if (record && _transactionBaseline == null) {
      _undoStack.add(_timeline);
      _redoStack.clear();
    }
    _timeline = next;
    notifyListeners();
  }

  /// Begin a coalesced edit. Mutations until [commitTransaction] do not create
  /// individual undo steps; the state before [beginTransaction] becomes the
  /// single undo checkpoint.
  void beginTransaction() {
    _transactionBaseline ??= _timeline;
  }

  /// End a coalesced edit, recording one undo step if anything changed.
  void commitTransaction() {
    final baseline = _transactionBaseline;
    _transactionBaseline = null;
    if (baseline != null && !identical(baseline, _timeline)) {
      _undoStack.add(baseline);
      _redoStack.clear();
    }
  }

  void undo() {
    if (_undoStack.isEmpty) return;
    _redoStack.add(_timeline);
    _timeline = _undoStack.removeLast();
    notifyListeners();
  }

  void redo() {
    if (_redoStack.isEmpty) return;
    _undoStack.add(_timeline);
    _timeline = _redoStack.removeLast();
    notifyListeners();
  }

  void clearHistory() {
    _undoStack.clear();
    _redoStack.clear();
  }

  // ---------------------------------------------------------------------------
  // Mutations
  // ---------------------------------------------------------------------------

  void addClip(VideoClip clip, {bool record = true}) {
    _apply(VideoTimeline(clips: [..._timeline.clips, clip]), record: record);
  }

  void insertClip(int index, VideoClip clip, {bool record = true}) {
    final list = [..._timeline.clips];
    list.insert(index.clamp(0, list.length), clip);
    _apply(VideoTimeline(clips: list), record: record);
  }

  void removeClip(String id, {bool record = true}) {
    _apply(
      VideoTimeline(clips: _timeline.clips.where((c) => c.id != id).toList()),
      record: record,
    );
  }

  void moveClip(int oldIndex, int newIndex, {bool record = true}) {
    final list = [..._timeline.clips];
    if (oldIndex < 0 || oldIndex >= list.length) return;
    final clip = list.removeAt(oldIndex);
    list.insert(newIndex.clamp(0, list.length), clip);
    _apply(VideoTimeline(clips: list), record: record);
  }

  /// Update a clip's trim in/out. Pass `record: false` for live drag updates
  /// inside a [beginTransaction] block.
  void trimClip(
    String id, {
    Duration? trimStart,
    Duration? trimEnd,
    bool record = true,
  }) {
    _apply(
      VideoTimeline(
        clips: _timeline.clips
            .map((c) => c.id == id
                ? c.copyWith(trimStart: trimStart, trimEnd: trimEnd)
                : c)
            .toList(),
      ),
      record: record,
    );
  }

  void setVolume(String id, double volume, {bool record = true}) {
    _apply(
      VideoTimeline(
        clips: _timeline.clips
            .map((c) => c.id == id ? c.copyWith(volume: volume) : c)
            .toList(),
      ),
      record: record,
    );
  }

  /// Replace the entire timeline (records one undo step).
  void replace(VideoTimeline next, {bool record = true}) =>
      _apply(next, record: record);
}
