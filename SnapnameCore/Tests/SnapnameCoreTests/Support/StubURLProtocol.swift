import Foundation

/// 記録と応答をロックで守る URLProtocol。テストは setUp で `reset()` する。
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    private struct State {
        var status = 200
        var data = Data()
        var lastRequest: URLRequest?
        var lastBody: Data?
    }
    nonisolated(unsafe) private static var state = State()
    private static let lock = NSLock()

    private static func withState<T>(_ body: (inout State) -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body(&state)
    }

    static func reset() { withState { $0 = State() } }
    static func respond(json: String, status: Int = 200) {
        withState { $0.status = status; $0.data = Data(json.utf8) }
    }
    static var lastRequest: URLRequest? { withState { $0.lastRequest } }
    static var lastJSONBody: [String: Any]? {
        guard let data = withState({ $0.lastBody }) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                data.append(buf, count: n)
            }
            stream.close()
            body = data
        }
        let (status, data) = Self.withState { s -> (Int, Data) in
            s.lastRequest = request
            s.lastBody = body
            return (s.status, s.data)
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

extension URLSession {
    static var stubbed: URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        return URLSession(configuration: config)
    }
}
