import Foundation

/// A fake HTTP server for one test. Requests made through `session` to
/// `baseURL` are answered by the closure and never leave the process.
final class StubServer: @unchecked Sendable {
    /// Gets the request path and how many times that path has been asked
    /// for, this time included.
    typealias Responder = @Sendable (_ path: String, _ hit: Int) -> (status: Int, body: String)

    let baseURL: URL
    let session: URLSession

    private let host = "\(UUID().uuidString.lowercased()).test"
    private let respond: Responder
    private let lock = NSLock()
    private var counts: [String: Int] = [:]

    init(_ respond: @escaping Responder) {
        self.respond = respond
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        baseURL = components.url ?? URL(fileURLWithPath: "/")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        session = URLSession(configuration: configuration)
        StubProtocol.register(self, host: host)
    }

    func hits(_ path: String) -> Int {
        lock.withLock { counts[path, default: 0] }
    }

    fileprivate func answer(_ path: String) -> (status: Int, body: String) {
        let hit = lock.withLock {
            counts[path, default: 0] += 1
            return counts[path, default: 0]
        }
        return respond(path, hit)
    }
}

private final class StubProtocol: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var servers: [String: StubServer] = [:]

    static func register(_ server: StubServer, host: String) {
        lock.withLock { servers[host] = server }
    }

    override static func canInit(with request: URLRequest) -> Bool { true }
    override static func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url, let host = url.host,
              let server = Self.lock.withLock({ Self.servers[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let (status, body) = server.answer(url.path)
        let data = Data(body.utf8)
        guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1",
                                             headerFields: ["Content-Length": "\(data.count)"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
