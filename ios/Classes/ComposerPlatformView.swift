import Flutter
import UIKit
import AVFoundation

/// Creates one `ComposerPlatformView` per mounted Flutter view.
class ComposerViewFactory: NSObject, FlutterPlatformViewFactory {
    private let messenger: FlutterBinaryMessenger

    init(messenger: FlutterBinaryMessenger) {
        self.messenger = messenger
        super.init()
    }

    func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
        ComposerPlatformView(frame: frame, viewId: viewId, messenger: messenger)
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }
}

/// A UIView backed by an AVPlayerLayer, driven over a per-view method channel
/// (`native_video_composer/player/<id>`). Emits position/state/duration on the
/// matching event channel.
class ComposerPlatformView: NSObject, FlutterPlatformView {
    private let container = UIView()
    private let player = AVPlayer()
    private var playerLayer: AVPlayerLayer!

    private let methodChannel: FlutterMethodChannel
    private let eventSink = FlutterEventSinkHolder()

    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?

    init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
        methodChannel = FlutterMethodChannel(
            name: "native_video_composer/player/\(viewId)",
            binaryMessenger: messenger)

        super.init()

        container.frame = frame
        container.backgroundColor = .black
        playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspect
        playerLayer.frame = container.bounds
        playerLayer.backgroundColor = UIColor.black.cgColor
        container.layer.addSublayer(playerLayer)
        // Keep the layer sized to the container as Flutter lays it out.
        container.autoresizingMask = [.flexibleWidth, .flexibleHeight]

        let events = FlutterEventChannel(
            name: "native_video_composer/player/\(viewId)/events",
            binaryMessenger: messenger)
        events.setStreamHandler(eventSink)

        methodChannel.setMethodCallHandler { [weak self] call, result in
            self?.handle(call, result: result)
        }

        // ~30 Hz playhead updates.
        let interval = CMTime(value: 1, timescale: 30)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            self?.emit(["type": "position", "positionMs": Int(CMTimeGetSeconds(time) * 1000)])
        }

        NotificationCenter.default.addObserver(
            self, selector: #selector(didPlayToEnd),
            name: .AVPlayerItemDidPlayToEndTime, object: nil)
    }

    func view() -> UIView { container }

    // MARK: - Method handling

    private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "setTimeline":
            setTimeline(args, result: result)
        case "play":
            player.play()
            emit(["type": "state", "state": "playing"])
            result(nil)
        case "pause":
            player.pause()
            emit(["type": "state", "state": "paused"])
            result(nil)
        case "seek":
            seek(args, result: result)
        case "setVolume":
            player.volume = (args["volume"] as? NSNumber)?.floatValue ?? 1.0
            result(nil)
        case "dispose":
            dispose()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func setTimeline(_ args: [String: Any], result: @escaping FlutterResult) {
        let raw = args["clips"] as? [[String: Any]] ?? []
        let clips = CompositionBuilder.parseClips(raw)
        let (composition, mix) = CompositionBuilder.build(clips: clips)

        // Preserve playhead across the swap where possible.
        let previous = player.currentItem?.currentTime()

        let item = AVPlayerItem(asset: composition)
        item.audioMix = mix
        statusObservation?.invalidate()
        statusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
            switch item.status {
            case .readyToPlay: self?.emit(["type": "state", "state": "ready"])
            case .failed: self?.emit(["type": "state", "state": "error"])
            default: break
            }
        }
        player.replaceCurrentItem(with: item)

        let durationMs = Int(CMTimeGetSeconds(composition.duration) * 1000)
        emit(["type": "duration", "durationMs": durationMs])

        if let previous = previous, CMTimeGetSeconds(previous) > 0 {
            let clamped = min(previous, composition.duration)
            player.seek(to: clamped, toleranceBefore: .zero, toleranceAfter: .zero)
        }
        result(durationMs)
    }

    private func seek(_ args: [String: Any], result: @escaping FlutterResult) {
        let ms = (args["positionMs"] as? NSNumber)?.int64Value ?? 0
        let precise = (args["precise"] as? Bool) ?? true
        let target = CMTime(value: CMTimeValue(ms), timescale: 1000)
        // fast → large tolerance (nearest keyframe); precise → zero tolerance.
        let tolerance: CMTime = precise ? .zero : .positiveInfinity
        player.seek(to: target, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            self?.emit(["type": "position", "positionMs": Int(ms)])
            result(nil)
        }
    }

    @objc private func didPlayToEnd() {
        emit(["type": "state", "state": "completed"])
    }

    private func emit(_ payload: [String: Any]) {
        eventSink.send(payload)
    }

    private func dispose() {
        if let timeObserver = timeObserver {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        statusObservation?.invalidate()
        NotificationCenter.default.removeObserver(self)
        player.pause()
        player.replaceCurrentItem(with: nil)
        methodChannel.setMethodCallHandler(nil)
    }

    deinit { dispose() }
}
