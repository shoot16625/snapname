import Foundation

public enum ScreenCaptureDetector {
    static let attribute = "com.apple.metadata:kMDItemIsScreenCapture"
    static let extensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "pdf", "mov"]
    static let namePattern = #"^(スクリーンショット|Screenshot|画面収録|Screen Recording) \d{4}-\d{2}-\d{2}"#

    public static func isScreenCapture(_ url: URL) -> Bool {
        // An explicit attribute decides on its own; the name is only a fallback when it is absent.
        if let data = ExtendedAttributes.get(attribute, at: url),
           let value = try? PropertyListSerialization.propertyList(from: data, format: nil) as? Bool {
            return value
        }
        guard extensions.contains(url.pathExtension.lowercased()) else { return false }
        return url.lastPathComponent.range(of: namePattern, options: .regularExpression) != nil
    }
}
