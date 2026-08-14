import Flutter
import AVFoundation

/// Exports the EDL to a single .mp4 using AVAssetExportSession over the same
/// AVMutableComposition used for preview (but built from the original sources).
enum CompositionExporter {
    static func export(args: [String: Any],
                       progress: FlutterEventSinkHolder,
                       result: @escaping FlutterResult) {
        guard let outputPath = args["outputPath"] as? String else {
            result(FlutterError(code: "bad_args", message: "outputPath required", details: nil))
            return
        }
        let raw = args["clips"] as? [[String: Any]] ?? []
        let clips = CompositionBuilder.parseClips(raw)
        let (composition, mix) = CompositionBuilder.build(clips: clips)

        let presetName = presetFor(args["preset"] as? String ?? "p1080")
        guard let session = AVAssetExportSession(asset: composition, presetName: presetName) else {
            result(FlutterError(code: "export_failed", message: "Could not create export session", details: nil))
            return
        }

        let outURL = fileURL(outputPath)
        try? FileManager.default.removeItem(at: outURL)
        session.outputURL = outURL
        session.outputFileType = .mp4
        session.audioMix = mix
        session.shouldOptimizeForNetworkUse = true

        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: 0.2)
        timer.setEventHandler {
            progress.send(Double(session.progress))
        }
        timer.resume()

        session.exportAsynchronously {
            timer.cancel()
            DispatchQueue.main.async {
                switch session.status {
                case .completed:
                    progress.send(1.0)
                    result(outURL.path)
                case .cancelled:
                    result(FlutterError(code: "cancelled", message: "Export cancelled", details: nil))
                default:
                    result(FlutterError(code: "export_failed",
                                        message: session.error?.localizedDescription ?? "unknown",
                                        details: nil))
                }
            }
        }
    }

    private static func presetFor(_ preset: String) -> String {
        switch preset {
        case "p540": return AVAssetExportPreset640x480
        case "p720": return AVAssetExportPreset1280x720
        case "p1080": return AVAssetExportPreset1920x1080
        default: return AVAssetExportPresetHighestQuality
        }
    }
}
