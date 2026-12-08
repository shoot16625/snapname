public struct ImageAnalysis: Sendable, Equatable {
    public var recognizedText: String
    public var labels: [String]
    public var appName: String?
    /// Whether the text was read from frames of a movie (snapname only handles screen recordings as movies).
    public var isScreenRecording: Bool

    public init(recognizedText: String, labels: [String], appName: String? = nil, isScreenRecording: Bool = false) {
        self.recognizedText = recognizedText
        self.labels = labels
        self.appName = appName
        self.isScreenRecording = isScreenRecording
    }
}
