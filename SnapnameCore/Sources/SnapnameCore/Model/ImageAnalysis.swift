/// One line of text read from the picture, with where it sits. Both values are fractions of the picture's height.
public struct TextLine: Sendable, Equatable {
    public var text: String
    public var height: Double
    /// Distance from the top of the picture to the top of the line.
    public var top: Double

    public init(text: String, height: Double, top: Double) {
        self.text = text
        self.height = height
        self.top = top
    }
}

public struct ImageAnalysis: Sendable, Equatable {
    public var recognizedText: String
    public var labels: [String]
    public var appName: String?
    /// Whether the text was read from frames of a movie (snapname only handles screen recordings as movies).
    public var isScreenRecording: Bool
    /// The lines of `recognizedText` with their size and position (a movie: those of its first frame).
    public var textLines: [TextLine]

    public init(
        recognizedText: String, labels: [String], appName: String? = nil, isScreenRecording: Bool = false,
        textLines: [TextLine] = []
    ) {
        self.recognizedText = recognizedText
        self.labels = labels
        self.appName = appName
        self.isScreenRecording = isScreenRecording
        self.textLines = textLines
    }
}
