import Foundation
import SnapnameCore

/// A `FileEventSource` the test feeds by hand. `events()` may be called once.
final class ManualEventSource: FileEventSource, @unchecked Sendable {
    private let stream: AsyncStream<URL>
    private let continuation: AsyncStream<URL>.Continuation

    init() {
        (stream, continuation) = AsyncStream<URL>.makeStream(bufferingPolicy: .unbounded)
    }

    func events() -> AsyncStream<URL> { stream }
    func send(_ url: URL) { continuation.yield(url) }
    func finish() { continuation.finish() }
}
