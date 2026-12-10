/// Checks on a model's slug after it is generated: the instructions alone do not stop it from naming a sidebar item
/// or adding words that describe the file rather than what it shows.
public enum NameCheck {
    /// Words that say what the file is, not what it shows.
    static let filler: Set<String> = ["screenshot", "screenshots", "screen", "recording", "quicktime", "snapshot"]

    /// Words a model pads a photo's subject with that name no kind of thing ("mouse-computer-device").
    static let photoFiller: Set<String> = ["device", "devices", "object", "objects", "item", "items", "thing", "things", "stuff"]

    private static let stopWords: Set<String> = ["the", "and", "for", "with", "from", "your", "you", "our", "this", "that"]

    /// The slug without the words of `place` (it already has its own part of a photo's name);
    /// the slug unchanged if nothing else would be left.
    public static func dropPlace(_ slug: String, place: String) -> String {
        let placeWords = Set(Slug.ascii(place).split(separator: "-"))
        let kept = slug.split(separator: "-").filter { !placeWords.contains($0) }
        return kept.isEmpty ? slug : kept.joined(separator: "-")
    }

    /// The slug without filler words; the slug unchanged if nothing else would be left.
    /// A photo's slug also loses the `photoFiller` words.
    public static func dropFiller(_ slug: String, photo: Bool = false) -> String {
        let kept = slug.split(separator: "-").filter {
            !filler.contains(String($0)) && !(photo && photoFiller.contains(String($0)))
        }
        return kept.isEmpty ? slug : kept.joined(separator: "-")
    }

    /// Whether the slug is about the screen's main heading: it shares a word with it.
    /// True when there is no heading, or the heading has no English words to compare with.
    public static func isSpecific(_ slug: String, heading: String?) -> Bool {
        guard let heading else { return true }
        let headingWords = Set(words(Slug.ascii(heading)))
        guard !headingWords.isEmpty else { return true }
        return !headingWords.isDisjoint(with: words(slug))
    }

    /// Words of 3 letters or more, without stop words, singular ("reports" → "report").
    private static func words(_ slug: String) -> [String] {
        slug.split(separator: "-").map(String.init)
            .filter { $0.count >= 3 && !stopWords.contains($0) }
            .map { $0.count > 3 && $0.hasSuffix("s") ? String($0.dropLast()) : $0 }
    }
}
