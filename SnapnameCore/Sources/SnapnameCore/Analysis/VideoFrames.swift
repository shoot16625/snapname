import AVFoundation
import CoreGraphics
import Foundation

enum VideoFrames {
    /// 0 秒・長さの半分・長さ − 0.1 秒の 3 枚。
    static func extract(from url: URL) async throws -> [CGImage] {
        let asset = AVURLAsset(url: url)
        let seconds = try await asset.load(.duration).seconds
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance

        let times = seconds.isFinite && seconds > 0 ? [0, seconds / 2, max(0, seconds - 0.1)] : [0]
        var frames: [CGImage] = []
        for t in times {
            frames.append(try await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image)
        }
        return frames
    }
}
