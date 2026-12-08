import Foundation

enum Prompt {
    /// The system instructions. The keyword fields asked for depend on the language setting:
    /// A (english) one English list, B (localized) one mixed list, C (bilingual) separate English and Japanese lists.
    static func instructions(for language: NameLanguage) -> String {
        """
        You name screenshots from what the screen shows. Reply with:
        - slug: a short English name for the content on screen, 2 to 6 lowercase words joined by hyphens (kebab-case).
        - slugLocalized: a short name in the main language of the screen (may be the same as slug if it is English).
        \(keywordInstructions(for: language))
        Describe the content: the site or service name, the document title and the headings visible on screen.
        The frontmost app is only a hint; prefer the site or service name shown on screen over the app showing it.
        Never put a web browser's name (such as Chrome, Safari, Firefox or Edge) in slug or keywords,
        unless the screen itself is about the browser.
        Never include dates or the word "screenshot".
        """
    }

    private static func keywordInstructions(for language: NameLanguage) -> String {
        switch language {
        case .english:
            "- keywords: 3 to 8 search keywords in English only."
        case .localized:
            "- keywords: 3 to 8 search keywords, mixing Japanese and English."
        case .bilingual:
            """
            - keywordsEnglish: 2 to 4 search keywords in English.
            - keywordsJapanese: 2 to 4 search keywords in Japanese, even when the screen is in English (translate them).
            """
        }
    }

    /// Language C's keywords: English and Japanese taken in turn (so both survive the tag limit),
    /// trimmed, empty ones dropped, duplicates dropped ignoring case.
    static func mergeKeywords(english: [String], japanese: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for i in 0..<max(english.count, japanese.count) {
            for list in [english, japanese] where i < list.count {
                let keyword = list[i].trimmingCharacters(in: .whitespacesAndNewlines)
                if !keyword.isEmpty, seen.insert(keyword.lowercased()).inserted { result.append(keyword) }
            }
        }
        return result
    }

    static func input(for analysis: ImageAnalysis) -> String {
        var parts: [String] = []
        if let app = appHint(for: analysis.appName) { parts.append("Frontmost app (hint only): \(app)") }
        if !analysis.labels.isEmpty { parts.append("Labels: \(analysis.labels.joined(separator: ", "))") }
        parts.append("Text on screen:\n\(String(analysis.recognizedText.prefix(2000)))")
        return parts.joined(separator: "\n")
    }

    /// What the model is told about the frontmost app. A browser's name says nothing about the page
    /// it shows (and models tend to copy it into the name), so browsers become "a web browser".
    static func appHint(for appName: String?) -> String? {
        guard let appName, !appName.isEmpty else { return nil }
        return isWebBrowser(appName) ? "a web browser" : appName
    }

    private static let browserVendors = ["google ", "microsoft ", "mozilla "]
    private static let browsers = [
        "chrome", "chromium", "safari", "arc", "firefox", "edge", "brave", "opera", "vivaldi", "orion", "dia",
    ]

    /// Whether `appName` (the app's localized name) is a known web browser, including channels such as
    /// "Google Chrome Canary" or "Safari Technology Preview".
    static func isWebBrowser(_ appName: String) -> Bool {
        var name = appName.lowercased().trimmingCharacters(in: .whitespaces)
        if let vendor = browserVendors.first(where: name.hasPrefix) { name.removeFirst(vendor.count) }
        return browsers.contains { name == $0 || name.hasPrefix($0 + " ") }
    }
}
