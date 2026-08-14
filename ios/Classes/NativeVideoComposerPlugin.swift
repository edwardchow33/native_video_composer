import Flutter
import UIKit
import AVFoundation

/// Plugin entry point.
///
/// Registers:
///  * the platform-view factory for `native_video_composer/preview`
///  * the global method channel `native_video_composer/global` for
///    view-independent operations (thumbnails, export, readDuration).
public class NativeVideoComposerPlugin: NSObject, FlutterPlugin {
    private let exportProgress = FlutterEventSinkHolder()

    public static func register(with registrar: FlutterPluginRegistrar) {
        let instance = NativeVideoComposerPlugin()

        // Platform view factory (one native player per mounted view).
        let factory = ComposerViewFactory(messenger: registrar.messenger())
        registrar.register(factory, withId: "native_video_composer/preview")

        // Global method channel.
        let channel = FlutterMethodChannel(
            name: "native_video_composer/global",
            binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(instance, channel: channel)

        // Export progress event channel.
        let progress = FlutterEventChannel(
            name: "native_video_composer/export/progress",
            binaryMessenger: registrar.messenger())
        progress.setStreamHandler(instance.exportProgress)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        let args = call.arguments as? [String: Any] ?? [:]
        switch call.method {
        case "generateThumbnails":
            ThumbnailExtractor.extract(args: args, result: result)
        case "export":
            CompositionExporter.export(
                args: args,
                progress: exportProgress,
                result: result)
        case "readDuration":
            guard let path = args["sourcePath"] as? String else {
                result(FlutterError(code: "bad_args", message: "sourcePath required", details: nil))
                return
            }
            let asset = AVURLAsset(url: fileURL(path))
            let ms = Int(CMTimeGetSeconds(asset.duration) * 1000)
            result(ms)
        default:
            result(FlutterMethodNotImplemented)
        }
    }
}

/// Helper: accept both raw paths and file:// URIs.
func fileURL(_ path: String) -> URL {
    if path.hasPrefix("file://") { return URL(string: path)! }
    return URL(fileURLWithPath: path)
}

/// A reusable holder that lets a method call push events onto a stream.
class FlutterEventSinkHolder: NSObject, FlutterStreamHandler {
    private var sink: FlutterEventSink?

    func send(_ value: Any) {
        DispatchQueue.main.async { self.sink?(value) }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        sink = nil
        return nil
    }
}
