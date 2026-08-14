import Flutter
import AVFoundation
import UIKit

/// Extracts filmstrip thumbnails using AVAssetImageGenerator. Requests all
/// timestamps in one pass; writes JPEGs to the caches dir and returns paths.
enum ThumbnailExtractor {
    static func extract(args: [String: Any], result: @escaping FlutterResult) {
        guard let path = args["sourcePath"] as? String,
              let stampsMs = args["timestampsMs"] as? [NSNumber] else {
            result(FlutterError(code: "bad_args", message: "sourcePath/timestampsMs required", details: nil))
            return
        }
        let width = (args["width"] as? NSNumber)?.intValue ?? 160
        let height = (args["height"] as? NSNumber)?.intValue ?? 90
        let quality = CGFloat((args["quality"] as? NSNumber)?.intValue ?? 70) / 100.0

        let asset = AVURLAsset(url: fileURL(path))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: width, height: height)
        // Filmstrip: fast, approximate is fine.
        generator.requestedTimeToleranceBefore = CMTime(value: 1, timescale: 4)
        generator.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 4)

        let times = stampsMs.map {
            NSValue(time: CMTime(value: CMTimeValue($0.int64Value), timescale: 1000))
        }

        let cacheDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("nvc_thumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        var output: [[String: Any]] = []
        let group = DispatchGroup()
        let lock = NSLock()

        for value in times { group.enter() }

        generator.generateCGImagesAsynchronously(forTimes: times) { requested, image, actual, resultType, error in
            defer { group.leave() }
            guard resultType == .succeeded, let image = image else { return }
            let ms = Int(CMTimeGetSeconds(requested) * 1000)
            let uiImage = UIImage(cgImage: image)
            guard let data = uiImage.jpegData(compressionQuality: quality) else { return }
            let file = cacheDir.appendingPathComponent("thumb_\(path.hashValue)_\(ms).jpg")
            try? data.write(to: file)
            lock.lock()
            output.append(["timestampMs": ms, "filePath": file.path])
            lock.unlock()
        }

        group.notify(queue: .main) {
            output.sort { ($0["timestampMs"] as! Int) < ($1["timestampMs"] as! Int) }
            result(output)
        }
    }
}
