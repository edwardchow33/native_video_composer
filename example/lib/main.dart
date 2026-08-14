import 'package:flutter/material.dart';
import 'package:native_video_composer/native_video_composer.dart';

void main() => runApp(const DemoApp());

class DemoApp extends StatelessWidget {
  const DemoApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: const DemoPage(),
      );
}

/// Minimal demo of the exposed API. This is NOT a real editor UI — it only
/// exercises the plugin surface (preview view, controller, timeline editor,
/// undo/redo, seek modes). You build your own CapCut-style UI on top.
class DemoPage extends StatefulWidget {
  const DemoPage({super.key});
  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  final _controller = NativeVideoComposerController();
  final _editor = TimelineEditor();

  Duration _position = Duration.zero;
  ComposerState _state = ComposerState.idle;

  // Replace these with real files picked in your app.
  static const _sources = <String>[
    '/path/to/clipA.mp4',
    '/path/to/clipB.mp4',
    '/path/to/clipC.mp4',
  ];

  @override
  void initState() {
    super.initState();
    _controller.positionStream.listen((p) => setState(() => _position = p));
    _controller.stateStream.listen((s) => setState(() => _state = s));
    _editor.addListener(_pushTimeline);
  }

  Future<void> _pushTimeline() async {
    await _controller.onReady;
    await _controller.setTimeline(_editor.timeline);
  }

  void _addClip(String path) {
    _editor.addClip(VideoClip(
      id: '${path.hashCode}_${_editor.clips.length}',
      sourcePath: path,
      trimStart: Duration.zero,
      trimEnd: const Duration(seconds: 5),
    ));
  }

  /// Example of the trim gesture pattern: coalesce a drag into one undo step,
  /// live-update (record:false), preview with a fast seek, settle with precise.
  Future<void> _trimFirstClipTo(Duration newEnd) async {
    if (_editor.clips.isEmpty) return;
    final id = _editor.clips.first.id;
    _editor.beginTransaction();
    _editor.trimClip(id, trimEnd: newEnd, record: false); // live
    // Preview the trim point quickly while "dragging":
    await _controller.seekTo(newEnd, mode: SeekMode.fast);
    _editor.commitTransaction(); // one undo step for the whole gesture
    await _controller.seekTo(newEnd, mode: SeekMode.precise); // settle
  }

  @override
  void dispose() {
    _editor.removeListener(_pushTimeline);
    _controller.dispose();
    _editor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('native_video_composer demo')),
      body: Column(
        children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: NativeVideoComposerView(controller: _controller),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'state: ${_state.name}   '
              'pos: ${_position.inMilliseconds}ms / '
              '${_editor.timeline.duration.inMilliseconds}ms   '
              'clips: ${_editor.clips.length}',
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final s in _sources)
                ElevatedButton(
                  onPressed: () => _addClip(s),
                  child: Text('Add ${s.split('/').last}'),
                ),
              ElevatedButton(onPressed: _controller.play, child: const Text('Play')),
              ElevatedButton(onPressed: _controller.pause, child: const Text('Pause')),
              ElevatedButton(
                onPressed: () => _trimFirstClipTo(const Duration(seconds: 3)),
                child: const Text('Trim A→3s'),
              ),
              AnimatedBuilder(
                animation: _editor,
                builder: (_, __) => Row(mainAxisSize: MainAxisSize.min, children: [
                  ElevatedButton(
                    onPressed: _editor.canUndo ? _editor.undo : null,
                    child: const Text('Undo'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _editor.canRedo ? _editor.redo : null,
                    child: const Text('Redo'),
                  ),
                ]),
              ),
              ElevatedButton(
                onPressed: () => NativeVideoComposer.export(
                  _editor.timeline,
                  ExportOptions(
                    outputPath: '/path/to/output.mp4',
                    preset: ExportPreset.p1080,
                  ),
                  onProgress: (p) => debugPrint('export ${(p * 100).round()}%'),
                ),
                child: const Text('Export'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
