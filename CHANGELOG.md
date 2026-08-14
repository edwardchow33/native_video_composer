## 0.0.1

Initial scaffold.

- Native composition preview (AVFoundation / Media3): multi-clip concat, trim,
  seamless clip-to-clip playback as a single asset.
- `NativeVideoComposerController`: `setTimeline`, play/pause, `seekTo` with
  `SeekMode` tolerance control, position/state streams.
- `NativeVideoComposerView`: platform-native preview surface.
- `TimelineEditor`: EDL editing with undo/redo and drag coalescing.
- `NativeVideoComposer`: native thumbnail extraction (filmstrip) and export
  (AVAssetExportSession / Media3 Transformer).
