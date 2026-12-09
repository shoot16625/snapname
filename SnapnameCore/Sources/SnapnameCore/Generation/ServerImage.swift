import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The image as a local model server can read it. Ollama and LM Studio decode JPEG and PNG but not
/// an iPhone's HEIC, so anything else is converted to JPEG (scaled down, which vision models do anyway).
enum ServerImage {
    struct Prepared: Sendable, Equatable {
        var data: Data
        var mimeType: String
    }

    static let maxPixelSize = 2048

    static func prepare(_ url: URL) -> Prepared? {
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else { return nil }
        if type.conforms(to: .png) { return (try? Data(contentsOf: url)).map { Prepared(data: $0, mimeType: "image/png") } }
        if type.conforms(to: .jpeg) { return (try? Data(contentsOf: url)).map { Prepared(data: $0, mimeType: "image/jpeg") } }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
                kCGImageSourceCreateThumbnailWithTransform: true,
              ] as CFDictionary)
        else { return nil }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return Prepared(data: data as Data, mimeType: "image/jpeg")
    }
}
