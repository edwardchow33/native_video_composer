# 使用指南 — native_video_composer

一個**無 ffmpeg、純 native** 嘅 Flutter video composition + preview plugin。
提供 native 剪輯能力（iOS `AVFoundation` / Android `Media3`）畀你自己嘅 Flutter
UI call，做到 CapCut 式：多 clip concat、trim、無縫播放、跟手 scrubbing、undo/redo、
export mp4。**UI 由你砌**，呢個 package 只 expose 底層能力。

---

## 目錄
1. [安裝](#1-安裝)
2. [平台設定](#2-平台設定)
3. [三個核心概念](#3-三個核心概念)
4. [最快上手（5 步）](#4-最快上手5-步)
5. [API 逐個點 call](#5-api-逐個點-call)
   - [NativeVideoComposerView（preview 畫面）](#51-nativevideocomposerviewpreview-畫面)
   - [NativeVideoComposerController（播放控制）](#52-nativevideocomposercontroller播放控制)
   - [TimelineEditor（改 EDL + undo/redo）](#53-timelineeditor改-edl--undoredo)
   - [NativeVideoComposer（thumbnail / export）](#54-nativevideocomposerthumbnail--export)
6. [Trim 拖動手感（重點）](#6-trim-拖動手感重點)
7. [Undo / Redo](#7-undo--redo)
8. [Filmstrip 縮圖帶](#8-filmstrip-縮圖帶)
9. [Export（最後一步）](#9-export最後一步)
10. [完整 mini editor 接線範例](#10-完整-mini-editor-接線範例)
11. [注意事項 / 常見問題](#11-注意事項--常見問題)

---

## 1. 安裝

`pubspec.yaml`（用本機路徑或 git）：

```yaml
dependencies:
  native_video_composer:
    path: ../native_video_composer   # 或 git: url/ref
```

```bash
flutter pub get
```

import：

```dart
import 'package:native_video_composer/native_video_composer.dart';
```

---

## 2. 平台設定

**iOS** — 最低 iOS 13。`ios/Podfile`：

```ruby
platform :ios, '13.0'
```

**Android** — 最低 `minSdk 21`。`android/app/build.gradle(.kts)`：

```kotlin
defaultConfig { minSdk = 21 }
```

Media3 依賴已喺 plugin 內部聲明，你 app 唔使另外加。讀本機檔案唔需要額外權限；
如果你用 `image_picker` / file picker 攞返嘅係本機路徑即可。

---

## 3. 三個核心概念

```
你嘅 Flutter UI（timeline、filmstrip、trim handle、掣 —— 你砌）
        │ 改
        ▼
TimelineEditor ──► VideoTimeline (EDL)  ◄── undo / redo
        │ setTimeline(edl)              │ export(edl)
        ▼                               ▼
NativeVideoComposerController      NativeVideoComposer.export
 + NativeVideoComposerView         (最終 mp4)
 (native player 喺 PlatformView，
  負責 preview + scrub)
```

- **`VideoTimeline`（EDL）**：純資料，記住「邊條片、trim 邊到邊、咩次序」。**唯一真相來源。**
- **`TimelineEditor`**：改 EDL 嘅工具，內建 undo/redo。
- **`Controller` + `View`**：Controller 落指令（setTimeline / play / seek），View 係 native
  畫面。改完 EDL 就 `setTimeline` 推落去 → native **記憶體重砌成一個 asset**（毫秒級、唔寫檔）。
- **`NativeVideoComposer`**：唔使畫面都用得嘅靜態功能（抽縮圖、export）。

---

## 4. 最快上手（5 步）

```dart
class MyEditor extends StatefulWidget { const MyEditor({super.key});
  @override State<MyEditor> createState() => _MyEditorState(); }

class _MyEditorState extends State<MyEditor> {
  final controller = NativeVideoComposerController();
  final editor = TimelineEditor();

  @override
  void initState() {
    super.initState();
    // ③ EDL 一有改動就推落 native
    editor.addListener(() async {
      await controller.onReady;
      await controller.setTimeline(editor.timeline);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      // ① 放 preview 畫面
      AspectRatio(
        aspectRatio: 16 / 9,
        child: NativeVideoComposerView(controller: controller),
      ),
      Row(children: [
        ElevatedButton(
          onPressed: () {
            // ② 加 clip（改 EDL）
            editor.addClip(VideoClip(
              id: 'a', sourcePath: '/path/clipA.mp4',
              trimStart: Duration.zero, trimEnd: const Duration(seconds: 5),
            ));
          },
          child: const Text('Add A'),
        ),
        // ④ 播放
        ElevatedButton(onPressed: controller.play, child: const Text('Play')),
      ]),
    ]);
  }

  @override
  void dispose() {
    controller.dispose();  // ⑤ 記得 dispose
    editor.dispose();
    super.dispose();
  }
}
```

---

## 5. API 逐個點 call

### 5.1 `NativeVideoComposerView`（preview 畫面）

擺喺任何位置，佢就係 native player 嘅畫面。

```dart
NativeVideoComposerView(
  controller: controller,           // 綁定一個 controller
  backgroundColor: Colors.black,    // 可選，letterbox 底色
)
```

> 每個 View 對應一個 native player。當 native view 建立好，會自動 `controller.attach()`，
> `controller.onReady` 就完成。

### 5.2 `NativeVideoComposerController`（播放控制）

```dart
final controller = NativeVideoComposerController();

// 等 view 準備好（第一次 setTimeline 前要 await）
await controller.onReady;

// 推 EDL 落 native，重砌 composition，回傳總長度
final Duration total = await controller.setTimeline(editor.timeline);

// 播放控制
await controller.play();
await controller.pause();

// Seek —— 有兩個 mode（見第 6 節）
await controller.seekTo(const Duration(seconds: 3), mode: SeekMode.fast);    // 拖動用
await controller.seekTo(const Duration(seconds: 3), mode: SeekMode.precise); // 停手用

// 整體音量 0.0 ~ 1.0
await controller.setVolume(0.8);

// 監聽 playhead 同狀態
final sub1 = controller.positionStream.listen((pos) => print('位置 $pos'));
final sub2 = controller.stateStream.listen((s) => print('狀態 $s')); // playing/paused/ready/...

// 即時讀值
controller.position;   // Duration
controller.duration;   // Duration
controller.state;      // ComposerState

// 用完
await sub1.cancel(); await sub2.cancel();
await controller.dispose();
```

`ComposerState`：`idle / buffering / ready / playing / paused / completed / error`。

### 5.3 `TimelineEditor`（改 EDL + undo/redo）

`TimelineEditor` 係 `ChangeNotifier`，改嘢會 `notifyListeners()`，方便你 rebuild UI +
推 EDL 落 controller。

```dart
final editor = TimelineEditor();               // 空 timeline 起手
// 或 TimelineEditor(VideoTimeline(clips: [...])); // 帶初始值

// 加 / 插 / 刪 / 移
editor.addClip(clip);
editor.insertClip(1, clip);
editor.removeClip('a');
editor.moveClip(0, 2);                          // 換位（reorder）

// Trim（改 in / out）
editor.trimClip('a', trimStart: const Duration(seconds: 1),
                     trimEnd:   const Duration(seconds: 4));

// 單 clip 音量
editor.setVolume('a', 0.5);

// 成條 timeline 換走
editor.replace(VideoTimeline(clips: [...]));

// 讀資料
editor.timeline;   // VideoTimeline（推去 controller.setTimeline）
editor.clips;      // List<VideoClip>
editor.timeline.duration;         // 總長
editor.timeline.startOf(clip);    // 某 clip 喺 timeline 上嘅起點
```

`VideoClip` 係 immutable，改用 `copyWith`：

```dart
final c2 = clip.copyWith(trimEnd: const Duration(seconds: 6));
```

undo/redo 見第 7 節。

### 5.4 `NativeVideoComposer`（thumbnail / export）

靜態 API，唔使有 View 都用得。

```dart
// 讀源片長度
final Duration d = await NativeVideoComposer.readDuration('/path/clipA.mp4');

// 抽縮圖（見第 8 節）
final thumbs = await NativeVideoComposer.generateThumbnails(...);

// Export（見第 9 節）
final outPath = await NativeVideoComposer.export(...);
```

---

## 6. Trim 拖動手感（重點）

要做到「拖 trim handle 時 preview 即刻跟」，用呢個 pattern：拖動途中用平嘅
`SeekMode.fast`（就近 keyframe，跟到手指）＋只推 EDL 唔記 undo；放手先 `precise`
（準 frame）＋收一個 undo step。

```dart
// 拖動開始
onTrimStart: () {
  editor.beginTransaction();          // 開始 coalesce，成段拖動只算一步 undo
}

// 拖動途中（每次手指移動）
onTrimUpdate: (Duration newEnd) {
  editor.trimClip('a', trimEnd: newEnd, record: false); // 即時更新，唔洗 history
  controller.setTimeline(editor.timeline);              // 重砌（native 毫秒級）
  controller.seekTo(newEnd, mode: SeekMode.fast);       // 平 seek，preview 跟手
}

// 放手
onTrimEnd: () {
  editor.commitTransaction();                           // 收一個 undo step
  controller.seekTo(currentEnd, mode: SeekMode.precise);// 停手跳準 frame（清晰）
}
```

`record: false` = 唔即刻入 history；`beginTransaction / commitTransaction` 令整段拖動變成
**一步** undo（唔會拖一吓入一步）。

> Trim 完 A 再 Play → 會見到 **trimmed A + B + C** 連住播，因為 native 把成條
> timeline 重砌成一個 asset，clip 之間無縫。

---

## 7. Undo / Redo

```dart
editor.undo();
editor.redo();

editor.canUndo;   // bool —— 用嚟 enable/disable 掣
editor.canRedo;

editor.clearHistory();  // 例如 load 新 project 時清走
```

因為 EDL 係 immutable 資料，history 只係一疊 snapshot，好平。每個 mutation 預設收一步
undo（除非喺 `beginTransaction` 內用 `record: false`）。

UI 綁定例子（掣會自動 enable/disable，因為 editor 係 ChangeNotifier）：

```dart
AnimatedBuilder(
  animation: editor,
  builder: (_, __) => Row(children: [
    IconButton(onPressed: editor.canUndo ? editor.undo : null, icon: const Icon(Icons.undo)),
    IconButton(onPressed: editor.canRedo ? editor.redo : null, icon: const Icon(Icons.redo)),
  ]),
)
```

---

## 8. Filmstrip 縮圖帶

一次過抽多個時間點嘅縮圖（native 高效），寫成 JPG 落 cache，回傳路徑。

```dart
final clip = editor.clips.first;

// 每 0.5 秒抽一張
final stamps = <Duration>[
  for (var ms = 0; ms < clip.duration.inMilliseconds; ms += 500)
    Duration(milliseconds: ms),
];

final List<Thumbnail> thumbs = await NativeVideoComposer.generateThumbnails(
  ThumbnailRequest(
    sourcePath: clip.sourcePath,
    timestamps: stamps,
    size: const Size(160, 90),   // 縮圖細啲 = 快啲、慳位
    quality: 70,
  ),
);

// 畫落 timeline track
for (final t in thumbs) {
  // t.timestamp  -> Duration
  // t.filePath   -> Image.file(File(t.filePath))
}
```

> 建議：import 時抽一次、cache 起，唔好每次入 editor 重抽；長片可以「scroll 到邊抽到邊」。

---

## 9. Export（最後一步）

用**原片**全質輸出（唔係 preview 嗰啲）。iOS 用 `AVAssetExportSession`，Android 用
Media3 `Transformer` —— **完全冇 ffmpeg**。

```dart
final outPath = '${(await getTemporaryDirectory()).path}/final.mp4';

final result = await NativeVideoComposer.export(
  editor.timeline,                     // 同一份 EDL
  ExportOptions(
    outputPath: outPath,
    preset: ExportPreset.p1080,        // p540 / p720 / p1080 / source
  ),
  onProgress: (p) => print('export ${(p * 100).round()}%'),  // 0.0 ~ 1.0
);

print('完成：$result');
```

---

## 10. 完整 mini editor 接線範例

`example/lib/main.dart` 有一個可跑嘅最小示範，涵蓋：加 clip、trim、play/pause、
undo/redo、seek mode、export。將入面 `_sources` 換成你真實檔案路徑即可。

重點接線邏輯：

```dart
// EDL 一改動就自動推落 native preview
editor.addListener(() async {
  await controller.onReady;
  await controller.setTimeline(editor.timeline);
});

// 監聽 playhead 更新你嘅 playhead UI
controller.positionStream.listen((pos) => setState(() => _playhead = pos));
```

---

## 11. 注意事項 / 常見問題

**Q. 拖 scrub 有時未夠即時？**
Native 食**原片**，長 GOP 手機片 exact seek 要由 keyframe decode，未必即時。已用
`SeekMode.fast`（拖動）/ `precise`（停手）分級頂住。想真·即時 → 用 all-intra proxy
（roadmap，`AVAssetWriter maxKeyFrameInterval=1` / `MediaCodec I_FRAME_INTERVAL=0`，一樣無 ffmpeg），未實作。

**Q. `setTimeline` 幾時 call？**
每次 EDL 改動（加/刪/trim/reorder）之後。native 重砌係記憶體操作、毫秒級、唔寫檔，
所以拖動途中都可以頻繁 call。

**Q. `sourcePath` 用咩格式？**
本機絕對路徑或 `file://` URI。網絡 URL 未支援。

**Q. 一個畫面可唔可以多個 player？**
一個 `NativeVideoComposerView` 對應一個 `NativeVideoComposerController`。要多個 preview
就開多個 pair。

**Q. Transition / 文字 overlay？**
未做（roadmap）。底層框架支援（`AVMutableVideoComposition` / Media3 effects），之後補。

**Q. 記得 dispose。**
`controller.dispose()` + `editor.dispose()`（後者係 ChangeNotifier）喺 `State.dispose` 內 call。

---

## API 一覽

| 類 | 主要成員 |
|---|---|
| `NativeVideoComposerView` | `controller`, `backgroundColor` |
| `NativeVideoComposerController` | `onReady`, `setTimeline`, `play`, `pause`, `seekTo(mode:)`, `setVolume`, `positionStream`, `stateStream`, `position`, `duration`, `state`, `dispose` |
| `TimelineEditor` | `addClip`, `insertClip`, `removeClip`, `moveClip`, `trimClip`, `setVolume`, `replace`, `undo`, `redo`, `canUndo`, `canRedo`, `beginTransaction`, `commitTransaction`, `clearHistory`, `timeline`, `clips` |
| `NativeVideoComposer`（靜態） | `generateThumbnails`, `export`, `readDuration` |
| Models | `VideoClip`, `VideoTimeline`, `SeekMode`, `ComposerState`, `ThumbnailRequest`, `Thumbnail`, `ExportOptions`, `ExportPreset` |
