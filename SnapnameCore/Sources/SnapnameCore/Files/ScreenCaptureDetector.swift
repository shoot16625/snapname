import AVFoundation
import Foundation

public enum ScreenCaptureDetector {
    static let attribute = "com.apple.metadata:kMDItemIsScreenCapture"
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "pdf", "mov", "mp4"]
    static let movieExtensions: Set<String> = ["mov", "mp4"]
    static let namePattern = #"^(スクリーンショット|Screenshot|画面収録|Screen Recording) \d{4}-\d{2}-\d{2}"#
    /// The QuickTime author macOS writes into its screen recordings (they carry no extended attribute).
    static let recordingAuthor = "ReplayKitRecording"

    public static func isMovie(_ url: URL) -> Bool {
        movieExtensions.contains(url.pathExtension.lowercased())
    }

    public static func isScreenCapture(_ url: URL) async -> Bool {
        // An explicit attribute decides on its own; the name and the movie's author are only fallbacks when it is absent.
        if let data = ExtendedAttributes.get(attribute, at: url),
           let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? Bool {
            return value
        }
        guard extensions.contains(url.pathExtension.lowercased()) else { return false }
        if url.lastPathComponent.range(of: namePattern, options: .regularExpression) != nil { return true }
        guard isMovie(url) else { return false }
        return await hasRecordingAuthor(url)
    }

    private static func hasRecordingAuthor(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.metadata) else { return false }
        for item in items where item.identifier == .quickTimeMetadataAuthor || item.commonKey == .commonKeyAuthor {
            if let value = try? await item.load(.stringValue), value == recordingAuthor { return true }
        }
        return false
    }
}
