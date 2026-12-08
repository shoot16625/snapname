import Foundation

enum Prompt {
    static let instructions = """
        You name screenshots from their content. Reply with:
        - slug: a short English name for what the screenshot shows, 2 to 6 lowercase words joined by hyphens (kebab-case).
        - slugLocalized: a short name in the main language of the screen (may be the same as slug if it is English).
        - keywords: 3 to 8 search keywords, mixing Japanese and English.
        Prefer proper nouns such as app and service names. Never include dates or the word "screenshot".
        """

    static func input(for analysis: ImageAnalysis) -> String {
        var parts: [String] = []
        if let app = analysis.appName, !app.isEmpty { parts.append("App: \(app)") }
        if !analysis.labels.isEmpty { parts.append("Labels: \(analysis.labels.joined(separator: ", "))") }
        parts.append("Text on screen:\n\(String(analysis.recognizedText.prefix(2000)))")
        return parts.joined(separator: "\n")
    }
}
