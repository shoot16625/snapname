import AVFoundation
import CoreVideo

/// Writes a tiny one-frame .mov, optionally with a QuickTime author, the way macOS marks its screen recordings.
enum MovieFixture {
    static func write(to url: URL, author: String?) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        if let author {
            let item = AVMutableMetadataItem()
            item.identifier = .quickTimeMetadataAuthor
            item.dataType = kCMMetadataBaseDataType_UTF8 as String
            item.value = author as NSString
            writer.metadata = [item]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 16, AVVideoHeightKey: 16,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 16, 16, kCVPixelFormatType_32ARGB, nil, &buffer)
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        adaptor.append(buffer!, withPresentationTime: .zero)
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}
