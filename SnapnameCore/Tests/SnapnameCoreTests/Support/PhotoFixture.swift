import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A JPEG like the ones an iPhone writes: camera make and model, shooting time, GPS.
enum PhotoFixture {
    struct GPS { var latitude: Double; var longitude: Double }

    static func jpeg(
        in dir: TempDirectory, name: String = "IMG_1234.jpg",
        make: String? = "Apple", model: String? = "iPhone 15 Pro",
        taken: String? = "2026:12:09 19:29:00", offset: String? = "+09:00", gps: GPS? = GPS(latitude: 35.6467, longitude: 139.7101),
        lines: [String] = ["Hello"]
    ) -> URL {
        let url = dir.url.appendingPathComponent(name)
        var tiff: [CFString: Any] = [:]
        if let make { tiff[kCGImagePropertyTIFFMake] = make }
        if let model { tiff[kCGImagePropertyTIFFModel] = model }
        var exif: [CFString: Any] = [:]
        if let taken { exif[kCGImagePropertyExifDateTimeOriginal] = taken }
        if let offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
        var props: [CFString: Any] = [kCGImagePropertyTIFFDictionary: tiff, kCGImagePropertyExifDictionary: exif]
        if let gps {
            props[kCGImagePropertyGPSDictionary] = [
                kCGImagePropertyGPSLatitude: abs(gps.latitude), kCGImagePropertyGPSLatitudeRef: gps.latitude < 0 ? "S" : "N",
                kCGImagePropertyGPSLongitude: abs(gps.longitude), kCGImagePropertyGPSLongitudeRef: gps.longitude < 0 ? "W" : "E",
            ] as [CFString: Any]
        }
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, FixtureImage.cgImage(lines: lines), props as CFDictionary)
        precondition(CGImageDestinationFinalize(dest))
        return url
    }
}
