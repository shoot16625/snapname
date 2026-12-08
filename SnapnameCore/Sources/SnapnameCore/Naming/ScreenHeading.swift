/// The screen's main heading: text clearly larger than the rest, in the upper part of the screen.
/// A title that wraps onto several lines of the same size is one heading.
/// Screens of even-sized text (terminals, code, chats) have none.
public enum ScreenHeading {
    public static func find(in lines: [TextLine]) -> String? {
        guard lines.count >= 3 else { return nil }
        let ordered = lines.sorted { $0.top < $1.top }
        let candidates = ordered.indices.filter { i in
            ordered[i].top < 0.66 && ordered[i].text.filter(\.isLetter).count >= 3
        }
        guard let main = candidates.max(by: { ordered[$0].height < ordered[$1].height }) else { return nil }
        let size = ordered[main].height
        let heights = lines.map(\.height).sorted()
        guard size >= heights[heights.count / 2] * 1.4 else { return nil }

        func sameSize(_ line: TextLine) -> Bool { abs(line.height - size) <= size * 0.25 }
        func close(_ upper: TextLine, _ lower: TextLine) -> Bool { lower.top - (upper.top + upper.height) < size * 1.5 }
        var first = main, last = main
        while first > 0, sameSize(ordered[first - 1]), close(ordered[first - 1], ordered[first]) { first -= 1 }
        while last + 1 < ordered.count, sameSize(ordered[last + 1]), close(ordered[last], ordered[last + 1]) { last += 1 }
        return ordered[first...last].map(\.text).joined(separator: " ")
    }
}
