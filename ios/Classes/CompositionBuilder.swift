import AVFoundation

/// Builds an in-memory `AVMutableComposition` from an EDL. No file is written.
///
/// Each clip contributes its `[trimStart, trimEnd]` range to a single video
/// track and a single audio track, laid end to end — the player sees one
/// seamless asset with a global timeline.
enum CompositionBuilder {

    struct ClipSpec {
        let sourcePath: String
        let trimStart: CMTime
        let trimEnd: CMTime
        let volume: Float
    }

    static func parseClips(_ raw: [[String: Any]]) -> [ClipSpec] {
        raw.map { m in
            ClipSpec(
                sourcePath: m["sourcePath"] as? String ?? "",
                trimStart: CMTime(value: CMTimeValue((m["trimStartMs"] as? NSNumber)?.int64Value ?? 0), timescale: 1000),
                trimEnd: CMTime(value: CMTimeValue((m["trimEndMs"] as? NSNumber)?.int64Value ?? 0), timescale: 1000),
                volume: (m["volume"] as? NSNumber)?.floatValue ?? 1.0)
        }
    }

    /// Returns the composition plus an audio mix (for per-clip volume).
    static func build(clips: [ClipSpec]) -> (AVMutableComposition, AVAudioMix?) {
        let composition = AVMutableComposition()
        let videoTrack = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid)
        let audioTrack = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid)

        var cursor = CMTime.zero
        var audioParams: [AVMutableAudioMixInputParameters] = []

        for clip in clips {
            let asset = AVURLAsset(url: fileURL(clip.sourcePath))
            let range = CMTimeRange(start: clip.trimStart, end: clip.trimEnd)

            if let srcVideo = asset.tracks(withMediaType: .video).first {
                try? videoTrack?.insertTimeRange(range, of: srcVideo, at: cursor)
                // Preserve source orientation.
                videoTrack?.preferredTransform = srcVideo.preferredTransform
            }
            if let srcAudio = asset.tracks(withMediaType: .audio).first {
                try? audioTrack?.insertTimeRange(range, of: srcAudio, at: cursor)
                if clip.volume != 1.0, let audioTrack = audioTrack {
                    let p = AVMutableAudioMixInputParameters(track: audioTrack)
                    p.setVolume(clip.volume, at: cursor)
                    audioParams.append(p)
                }
            }
            cursor = cursor + range.duration
        }

        var mix: AVAudioMix?
        if !audioParams.isEmpty {
            let m = AVMutableAudioMix()
            m.inputParameters = audioParams
            mix = m
        }
        return (composition, mix)
    }
}
