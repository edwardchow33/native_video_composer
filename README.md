# native_video_composer

No-ffmpeg **native video composition & preview** for Flutter. Multi-clip
concat, trim, seamless playback and frame-tolerant scrubbing — powered by
**AVFoundation** (iOS) and **AndroidX Media3 / ExoPlayer** (Android).

This package is **UI-less by design**: it exposes the native editing primitives
so you can build your own CapCut-style timeline UI in Flutter and drive it
through a clean Dart API. No ffmpeg, no GPL, no binary bundling.

## Why

Flutter's `video_player` wraps the same native frameworks (AVFoundation /
Media3) but only exposes a thin *playback* slice — one source, `seekTo` with no
tolerance control, no composition, no export. That's why scrubbing lags and
clip-to-clip playback stutters.

This plugin exposes the **editing** parts of the same frameworks:

| Capability | iOS | Android |
| --- | --- | --- |
| Concat + trim as one asset | `AVMutableComposition` | ExoPlayer clipped-`MediaItem` playlist |
| Seamless clip-to-clip playback | single composition | gapless playlist |
| Tolerant scrub seek | `seek(to:toleranceBefore:toleranceAfter:)` | `SeekParameters` |
| Filmstrip thumbnails | `AVAssetImageGenerator` | `MediaMetadataRetriever` |
| Export mp4 | `AVAssetExportSession` | Media3 `Transformer` |

Editing is **metadata only**: trimming a clip rebuilds an in-memory composition
and swaps the player item — milliseconds, no file written, no re-encode.

## Architecture

```
Your Flutter UI (timeline, filmstrip, trim handles, buttons — you build this)
        │  mutate
        ▼
TimelineEditor ──► VideoTimeline (EDL: [{clip, trimStart, trimEnd, order}])   ◄── undo/redo
        │  setTimeline(edl)                     │  export(edl)
        ▼                                       ▼
NativeVideoComposerController            NativeVideoComposer.export
   + NativeVideoComposerView             (AVAssetExportSession / Transformer)
   (AVPlayer / ExoPlayer in a
    PlatformView — preview & scrub)
```

`VideoTimeline` is the single source of truth. The same EDL feeds both the live
preview and the final export.

## Quick start

```dart
final controller = NativeVideoComposerController();
final editor = TimelineEditor();

// 1. Mount the preview surface.
NativeVideoComposerView(controller: controller)

// 2. Push the EDL whenever it changes.
editor.addListener(() async {
  await controller.onReady;
  await controller.setTimeline(editor.timeline);
});

// 3. Build the EDL from your picked files.
editor.addClip(VideoClip(
  id: 'a', sourcePath: pathA,
  trimStart: Duration.zero, trimEnd: const Duration(seconds: 5),
));
editor.addClip(VideoClip(
  id: 'b', sourcePath: pathB,
  trimStart: Duration.zero, trimEnd: const Duration(seconds: 8),
));

// 4. Play / scrub.
await controller.play();
await controller.seekTo(pos, mode: SeekMode.precise);
```

### Trim gesture (the CapCut feel)

Coalesce a drag into one undo step, preview cheaply while dragging, settle
precisely on release:

```dart
onDragStart: () => editor.beginTransaction();

onDragUpdate: (newEnd) {
  editor.trimClip('a', trimEnd: newEnd, record: false); // live, no history spam
  controller.seekTo(newEnd, mode: SeekMode.fast);        // responsive preview
}

onDragEnd: () {
  editor.commitTransaction();                            // one undo step
  controller.seekTo(currentEnd, mode: SeekMode.precise); // sharp settle frame
}
```

Trimming clip A then pressing Play shows **trimmed A + B + C** seamlessly,
because the native side recomposes the whole timeline as one asset.

### Undo / redo

```dart
editor.undo();   editor.redo();
editor.canUndo;  editor.canRedo;   // for enabling buttons
```

Because the EDL is immutable data, history is just a stack of snapshots. Each
mutation records a checkpoint (unless inside a `beginTransaction` block).

### Filmstrip thumbnails

```dart
final thumbs = await NativeVideoComposer.generateThumbnails(ThumbnailRequest(
  sourcePath: pathA,
  timestamps: [for (var s = 0; s < 15; s++) Duration(seconds: s)],
  size: const Size(160, 90),
));
// thumbs[i].filePath → paint into your timeline track.
```

### Export (last step)

```dart
final out = await NativeVideoComposer.export(
  editor.timeline,
  ExportOptions(outputPath: outPath, preset: ExportPreset.p1080),
  onProgress: (p) => print('${(p * 100).round()}%'),
);
```

## API surface

- **`NativeVideoComposerView`** — native preview surface (PlatformView).
- **`NativeVideoComposerController`** — `setTimeline`, `play`, `pause`,
  `seekTo(mode:)`, `setVolume`, `positionStream`, `stateStream`, `dispose`.
- **`TimelineEditor`** — `addClip`, `insertClip`, `removeClip`, `moveClip`,
  `trimClip`, `setVolume`, `undo`/`redo`, `beginTransaction`/`commitTransaction`.
- **`NativeVideoComposer`** — `generateThumbnails`, `export`, `readDuration`.
- **Models** — `VideoClip`, `VideoTimeline`, `SeekMode`, `ComposerState`,
  `ThumbnailRequest`, `Thumbnail`, `ExportOptions`, `ExportPreset`.

## Scrubbing performance note

Native composition plays back seamlessly and gives you tolerance-controlled
seeks. But *how fast a seek lands* still depends on the source encoding: long-GOP
phone footage decodes from the nearest keyframe, so exact seeks aren't instant.

Two ways to get buttery scrubbing:
1. **During a drag** use `SeekMode.fast` (nearest keyframe) and switch to
   `SeekMode.precise` on settle — already wired into the trim example.
2. **All-intra proxies** (optional, future): transcode imported clips to
   all-keyframe media so *every* seek is instant. Doable natively via
   `AVAssetWriter` (`maxKeyFrameInterval = 1`) / `MediaCodec`
   (`KEY_I_FRAME_INTERVAL = 0`) — no ffmpeg. Not implemented yet; see roadmap.

## Requirements

- **iOS** 13+ · **Android** minSdk 21 (Media3 1.4.1)
- Source files must be local paths / `file://` URIs.

## Roadmap

- [x] Phase 1 — native composition preview: concat, trim, play, tolerant seek
- [x] Thumbnails, export (AVAssetExportSession / Media3 Transformer)
- [x] Undo/redo timeline editor
- [ ] Phase 2 — native all-intra proxy generation for instant scrubbing
- [ ] Transitions (crossfade) via `AVMutableVideoComposition` / Media3 effects
- [ ] Text / overlay tracks
- [ ] Type-safe bridge via Pigeon (currently MethodChannel)

## License

MIT
