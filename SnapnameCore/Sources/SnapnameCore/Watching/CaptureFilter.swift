import Foundation

public enum SkipReason: String, Sendable {
    case missing, hidden, notScreenCapture, recordingDisabled, alreadyProcessed, directory
    /// The file was created before watching started or resumed (e.g. an old screenshot edited and saved).
    case existedBeforeWatching
    /// The name no longer has the date and time macOS gave it: the user named it by hand (bulk processing only).
    case renamedByUser
}

public enum CaptureDecision: Equatable, Sendable {
    case process
    case skip(SkipReason)
}

/// 見つけたファイルを処理するかどうかを決める。
public struct CaptureFilter: Sendable {
    public var includeScreenRecordings: Bool
    public var includePhotos: Bool

    public init(includeScreenRecordings: Bool, includePhotos: Bool = false) {
        self.includeScreenRecordings = includeScreenRecordings
        self.includePhotos = includePhotos
    }

    public func decision(for url: URL) async -> CaptureDecision {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return .skip(.missing)
        }
        if url.lastPathComponent.hasPrefix(".") { return .skip(.hidden) }
        if isDirectory.boolValue { return .skip(.directory) }
        if await !ScreenCaptureDetector.isScreenCapture(url), !(includePhotos && PhotoMetadata.read(url) != nil) {
            return .skip(.notScreenCapture)
        }
        if !includeScreenRecordings, ScreenCaptureDetector.isMovie(url) { return .skip(.recordingDisabled) }
        if FileTagger.isProcessed(url) { return .skip(.alreadyProcessed) }
        return .process
    }
}
