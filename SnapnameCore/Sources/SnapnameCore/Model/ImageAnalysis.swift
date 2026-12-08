public struct ImageAnalysis: Sendable, Equatable {
    public var recognizedText: String
    public var labels: [String]
    public var appName: String?

    public init(recognizedText: String, labels: [String], appName: String? = nil) {
        self.recognizedText = recognizedText
        self.labels = labels
        self.appName = appName
    }
}
