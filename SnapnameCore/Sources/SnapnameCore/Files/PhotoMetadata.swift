import Foundation
import ImageIO

/// What a camera writes into a photo: that a camera took it, when, and where.
public struct PhotoMetadata: Sendable, Equatable {
    public var takenAt: Date?
    public var latitude: Double?
    public var longitude: Double?

    public init(takenAt: Date? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        self.takenAt = takenAt
        self.latitude = latitude
        self.longitude = longitude
    }

    /// `nil` unless `url` is a still image whose metadata names the camera (make or model).
    /// A file macOS marked as a screen capture is never a photo.
    public static func read(_ url: URL, timeZone: TimeZone = .current) -> PhotoMetadata? {
        guard !ScreenCaptureDetector.isMovie(url), !isMarkedScreenCapture(url),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let camera = [tiff[kCGImagePropertyTIFFMake], tiff[kCGImagePropertyTIFFModel]]
            .compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }
        guard camera.contains(where: { !$0.isEmpty }) else { return nil }

        var m = PhotoMetadata()
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        if let taken = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            m.takenAt = date(taken, offset: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String, timeZone: timeZone)
        }
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           let lat = gps[kCGImagePropertyGPSLatitude] as? Double,
           let lon = gps[kCGImagePropertyGPSLongitude] as? Double {
            m.latitude = (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" ? -lat : lat
            m.longitude = (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" ? -lon : lon
        }
        return m
    }

    private static func isMarkedScreenCapture(_ url: URL) -> Bool {
        guard let data = ExtendedAttributes.get(ScreenCaptureDetector.attribute, at: url) else { return false }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil) as? Bool) == true
    }

    /// EXIF "2026:12:09 19:29:00" with an optional "+09:00"; without one, local time.
    private static func date(_ text: String, offset: String?, timeZone: TimeZone) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        if let offset {
            f.dateFormat = "yyyy:MM:dd HH:mm:ssxxx"
            if let d = f.date(from: text + offset) { return d }
        }
        f.timeZone = timeZone
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: text)
    }
}
