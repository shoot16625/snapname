import Foundation

/// 最近前に出たアプリの記録。スクショを撮った時点で最前面だったアプリを引くのに使う。
public struct FrontmostAppTimeline: Sendable {
    private struct Entry: Sendable { let name: String; let date: Date }
    private var entries: [Entry] = []
    private let window: TimeInterval

    public init(window: TimeInterval = 30) { self.window = window }

    public mutating func record(_ name: String, at date: Date) {
        entries.append(Entry(name: name, date: date))
        entries.sort { $0.date < $1.date }
        let cutoff = date.addingTimeInterval(-window)
        if entries.count > 1 {
            let latest = entries.removeLast()
            entries.removeAll { $0.date < cutoff }
            entries.append(latest)
        }
    }

    /// `date` 以前で最後に前に出たアプリ。
    public func name(at date: Date) -> String? {
        entries.last { $0.date <= date }?.name
    }
}
