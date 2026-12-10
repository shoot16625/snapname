import Foundation

enum Prompt {
    /// The system instructions. The keyword fields asked for depend on the language setting:
    /// A (english) one English list, B (localized) one mixed list, C (bilingual) separate English and Japanese lists.
    static func instructions(for language: NameLanguage, photo: Bool = false) -> String {
        if photo { return photoInstructions(for: language) }
        return """
        You name screenshots and screen recordings from the text read on screen. Reply with:
        - slug: 2 to 6 lowercase English words joined by hyphens: start slug with the concrete subject
        (the specific product, service, site, app or tool shown, spelled as on screen),
        then the specific topic (a title, heading, repository, project or task on screen).
        The first lines of text are usually the window, site or app title.
        When a Main heading is given, it is the largest text on screen: take the topic from it,
        not from smaller text such as a sidebar, menu or tab list.
        - slugLocalized: a short name in the main language of the screen (may be the same as slug if it is English).
        \(keywordInstructions(for: language))
        Rules:
        - Be concrete. Prefer proper nouns seen on screen (product names, repository names, titles) over descriptions.
        - Avoid generic words (recording, screen, screenshot, video, quicktime, naming, page, app, document,
        overview, management, saas) unless that word is the actual subject.
        - The frontmost app is only a hint; prefer the site or service name shown on screen over the app showing it.
        An app that is not a web browser (such as Terminal, Xcode, Slack or VS Code) may be the subject
        when the app itself is what is shown. When the text names no product or service,
        start slug with the frontmost app's name (unless it is a web browser).
        - Never start slug with a number.
        - Use only names and words found in the input; never make up a product, service, title or topic.
        - Product, service, brand and app names keep their original spelling in every field; never write them in katakana.
        - Never put a web browser's name (such as Chrome, Safari, Firefox or Edge) in slug or keywords,
        unless the screen itself is about the browser.
        - Never include dates or the word "screenshot".
        """
    }

    /// For a camera photo, which usually has no text: the model sees the image (when it can) and names what it shows.
    private static func photoInstructions(for language: NameLanguage) -> String {
        """
        You name photos taken with a camera from what they show. Reply with:
        - slug: 1 to 4 lowercase English words joined by hyphens: the main subject first
        (the scene, kind of place, main objects or activity), most specific first.
        Use only as many words as it takes to name the subject; leave out generic words
        such as device, object, item or thing.
        - slugLocalized: a short name in Japanese for the same subject.
        \(keywordInstructions(for: language))
        Rules:
        - Be concrete: "ramen-counter" or "wine-bar-shelves", not "food" or "indoor-scene".
        - Use any text visible in the photo (a sign, a label, a title) when it names the subject.
        - Labels are hints from an image classifier; they may be vague or wrong.
        - Never put the place name, the camera, the phone, dates or the words photo, image or picture in slug;
        the place is added to the file name separately.
        - Never make up a name, brand or title that is not visible.
        """
    }

    private static func keywordInstructions(for language: NameLanguage) -> String {
        switch language {
        case .english:
            "- keywords: 3 to 8 search keywords in English only, most specific first."
        case .localized:
            "- keywords: 3 to 8 search keywords, mixing Japanese and English, taken from what is on screen."
        case .bilingual:
            """
            - keywordsEnglish: 2 to 4 search keywords in English, most specific first.
            - keywordsJapanese: 2 to 4 search keywords written in Japanese (kana or kanji), even when the screen is in English.
            Each one must be either a Japanese translation of one of the English keywords
            or Japanese words that appear in the on-screen text. Never add a name or topic that is not on screen.
            """
        }
    }

    /// The field descriptions given to the model (Foundation Models @Guide and the Ollama JSON schema).
    enum FieldDescription {
        static let slug = "2-6 lowercase English words joined by hyphens: first the product, service, app or tool "
            + "shown (often named in the first lines of text), then the specific topic or title; no generic words"
        static let slugLocalized = "A short name in the main language of the screen"
        /// A photo's slug: what it shows, not a product or screen title.
        static let photoSlug = "1-4 lowercase English words joined by hyphens: what the photo is of, most specific first "
            + "(a product or title name when its text is readable); no generic words such as device, object or item"
        static let photoSlugLocalized = "A short name in Japanese for the same subject"
        static let keywords = "Search keywords taken from what is on screen; names keep their original spelling"
        static let keywordsEnglish = "Search keywords in English, most specific first"
        static let keywordsJapanese = "Search keywords written in Japanese: each is a translation of one of the English "
            + "keywords or Japanese words visible on screen; product names keep their original spelling"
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

    /// Whether the analysis gives a text-only model anything to name. Without text or labels it invents a name,
    /// and a letter or two (the edge of a cut-off logo or word) is no better than none.
    static func hasSomethingToRead(_ analysis: ImageAnalysis) -> Bool {
        let readable = analysis.recognizedText.filter { $0.isLetter || $0.isNumber }.count
        return readable >= minReadableCharacters || !usefulLabels(analysis.labels).isEmpty
            || (analysis.isPhoto && !(analysis.place ?? "").isEmpty)
    }

    static let minReadableCharacters = 3

    /// Whether a model that can see should be shown the image: a photo, or a screenshot with too little
    /// text to name it from (a diagram, a chart, a game, a photo on screen).
    static func wantsImage(_ analysis: ImageAnalysis) -> Bool {
        analysis.isPhoto
            || analysis.recognizedText.filter { $0.isLetter || $0.isNumber }.count < sparseTextCharacters
    }

    static let sparseTextCharacters = 40

    /// Added to a screenshot's input when its image is attached.
    static let sparseScreenshotNote = """
        The screenshot image is attached. It has little text, so name it from what the image shows \
        (a diagram, chart, illustration, photo or scene), using the text above where it helps. \
        With so little text the screen has no main language: write slugLocalized in Japanese.
        """

    /// Every capture is classified as a screenshot, so that label only invites the model to say so.
    private static func usefulLabels(_ labels: [String]) -> [String] {
        labels.filter { $0.lowercased() != "screenshot" }
    }

    static func input(for analysis: ImageAnalysis) -> String {
        if analysis.isPhoto { return photoInput(for: analysis) }
        var parts: [String] = []
        // A capture with little text is a picture cut out of a window (a logo, an icon, a diagram): the app it was
        // taken in rarely names it, and the instructions would have the model start slug with that app's name.
        if !wantsImage(analysis), let app = appHint(for: analysis.appName) {
            parts.append("Frontmost app (hint only): \(app)")
        }
        if analysis.isScreenRecording {
            parts.append(
                "Source: frames of a screen recording (context only; name what was on screen, "
                    + "not the fact that it was recorded)")
        }
        let labels = usefulLabels(analysis.labels)
        if !labels.isEmpty { parts.append("Labels: \(labels.joined(separator: ", "))") }
        if let heading = ScreenHeading.find(in: analysis.textLines) {
            parts.append("Main heading: \(heading.prefix(150))")
        }
        let text = String(analysis.recognizedText.prefix(2000))
        parts.append(text.isEmpty ? "Text on screen: (none recognized)" : "Text on screen:\n\(text)")
        return parts.joined(separator: "\n")
    }

    /// A photo's input: no frontmost app (it says nothing about a photo taken elsewhere) and no screen heading.
    private static func photoInput(for analysis: ImageAnalysis) -> String {
        var parts = ["Source: a camera photo"]
        if let place = analysis.place, !place.isEmpty { parts.append("Place: \(place)") }
        let labels = usefulLabels(analysis.labels)
        if !labels.isEmpty { parts.append("Labels: \(labels.joined(separator: ", "))") }
        let text = String(analysis.recognizedText.prefix(2000))
        if !text.isEmpty { parts.append("Text in the photo:\n\(text)") }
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
