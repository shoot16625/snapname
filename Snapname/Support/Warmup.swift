import AppKit
import SnapnameCore

enum Warmup {
    /// Loads the language model and runs one Vision pass in the background so the first real screenshot is fast.
    /// Failures are ignored on purpose.
    static func run() {
        Task.detached(priority: .utility) {
            FoundationModelsGenerator.prewarm()
            guard let url = writeBlankImage() else { return }
            defer { try? FileManager.default.removeItem(at: url) }
            _ = try? await VisionAnalyzer().analyze(fileAt: url)
        }
    }

    private static func writeBlankImage() -> URL? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let data = {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 64, height: 64).fill()
            return rep.representation(using: .png, properties: [:])
        }() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snapname-warmup-\(UUID().uuidString).png")
        do { try data.write(to: url) } catch { return nil }
        return url
    }
}
