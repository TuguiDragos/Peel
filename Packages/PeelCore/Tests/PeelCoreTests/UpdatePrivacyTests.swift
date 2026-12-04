import Darwin
import Foundation
@testable import PeelCore
import Synchronization
import Testing

/// Records what would have been asked, and sends nothing.
private final class RecordingProtocol: URLProtocol, @unchecked Sendable {
    static let hosts = Mutex<[String]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        Self.hosts.withLock { $0.append(request.url?.host() ?? "") }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
}

/// A server on this Mac's loopback that answers one request and keeps the request's headers. It listens until its
/// test lets go of it, however late the request comes.
private final class OneRequestServer: Sendable {
    enum Answer {
        case feed
        case redirect(to: URL)

        var reply: String {
            switch self {
            case .feed:
                let body = #"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><sparkle:version>2</sparkle:version></item></channel></rss>"#
                return "HTTP/1.1 200 OK\r\nContent-Type: application/xml\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
            case .redirect(let url):
                return "HTTP/1.1 302 Found\r\nLocation: \(url.absoluteString)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            }
        }
    }

    /// What the thread that serves shares with the server, which it must not keep alive.
    private final class Received: Sendable {
        let headers = Mutex<[String: String]?>(nil)
        let answered = DispatchSemaphore(value: 0)
    }

    let port: UInt16
    private let received = Received()
    /// The end of a pipe the serving thread watches: closing it tells the thread to stop listening.
    private let letGo: Int32

    init(answering answer: Answer = .feed) throws {
        var ends: [Int32] = [0, 0]
        guard pipe(&ends) == 0 else { throw POSIXError(.EMFILE) }
        letGo = ends[1]
        let watched = ends[0]
        let listening = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listening, $0, length) == 0 && getsockname(listening, $0, &length) == 0
            }
        }
        guard bound, listen(listening, 1) == 0 else {
            close(listening)
            close(watched)
            close(letGo)
            throw POSIXError(.EADDRNOTAVAIL)
        }
        port = UInt16(bigEndian: address.sin_port)
        let reply = answer.reply
        Thread { [received] in Self.serve(listening, until: watched, reply: reply, keeping: received) }.start()
    }

    deinit {
        close(letGo)
    }

    var url: URL { URL(string: "http://127.0.0.1:\(port)/appcast.xml")! }

    var wasAsked: Bool { received.headers.withLock { $0 != nil } }

    func receivedHeaders() -> [String: String]? {
        guard received.answered.wait(timeout: .now() + 10) == .success else { return nil }
        return received.headers.withLock { $0 }
    }

    private static func serve(_ listening: Int32, until letGo: Int32, reply: String, keeping received: Received) {
        defer {
            close(listening)
            close(letGo)
        }
        var waiting = [
            pollfd(fd: listening, events: Int16(POLLIN), revents: 0),
            pollfd(fd: letGo, events: Int16(POLLIN), revents: 0),
        ]
        while poll(&waiting, 2, -1) < 0, errno == EINTR {}
        guard waiting[0].revents & Int16(POLLIN) != 0 else { return }
        let connection = accept(listening, nil, nil)
        guard connection >= 0 else { return }
        defer { close(connection) }
        var request = [UInt8]()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while !request.suffix(4).elementsEqual(Array("\r\n\r\n".utf8)) {
            let count = read(connection, &buffer, buffer.count)
            guard count > 0 else { return }
            request += buffer[..<count]
        }
        let lines = String(decoding: request, as: UTF8.self).components(separatedBy: "\r\n").dropFirst()
        received.headers.withLock { found in
            found = Dictionary(lines.compactMap { line in
                line.firstIndex(of: ":").map {
                    (String(line[..<$0]), line[line.index(after: $0)...].trimmingCharacters(in: .whitespaces))
                }
            }, uniquingKeysWith: { first, _ in first })
        }
        _ = Array(reply.utf8).withUnsafeBytes { write(connection, $0.baseAddress, $0.count) }
        received.answered.signal()
    }
}

/// Peel says it never sends the list of installed apps. Asking Apple about every app, one identifier at a time,
/// would send that list.
@Suite(.serialized) struct UpdatePrivacyTests {
    private var checker: UpdateChecker {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RecordingProtocol.self]
        return UpdateChecker(session: URLSession(configuration: configuration), appStoreWindow: .forTheAppStore())
    }

    @Test func asksAppleOnlyAboutAnAppItSold() async {
        RecordingProtocol.hosts.withLock { $0 = [] }
        let downloaded = InstalledApp(url: URL(filePath: "/Applications/Editor.app"), bundleIdentifier: "com.example.editor", name: "Editor", version: "1.0")
        let sold = InstalledApp(url: URL(filePath: "/Applications/Notes Pro.app"), bundleIdentifier: "com.example.notes", name: "Notes Pro", version: "1.0", isFromAppStore: true)

        #expect(await checker.status(for: downloaded, preference: .appStore) == .unsupported)
        #expect(RecordingProtocol.hosts.withLock { $0 }.isEmpty, "Apple was told about an app that did not come from its store")

        #expect(await checker.status(for: sold, preference: .appStore) == .failed)
        #expect(RecordingProtocol.hosts.withLock { $0 } == ["itunes.apple.com"])
    }

    @Test func tellsAFeedServerNothingButPeelsName() async throws {
        let server = try OneRequestServer()
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app"), bundleIdentifier: "org.example.editor", name: "Editor",
            version: "1", updateFeed: .sparkle(server.url)
        )

        #expect(await UpdateChecker().status(for: app, preference: .developer) != .failed)

        let headers = try #require(server.receivedHeaders())
        #expect(headers["User-Agent"] == "Peel")
        #expect(headers["Accept-Language"] == "*")
    }

    @Test func followsARedirectOnlyToHTTPS() async throws {
        let elsewhere = try OneRequestServer()
        let server = try OneRequestServer(answering: .redirect(to: elsewhere.url))
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Editor.app"), bundleIdentifier: "org.example.editor", name: "Editor",
            version: "1", updateFeed: .sparkle(server.url)
        )

        #expect(await UpdateChecker().status(for: app, preference: .developer) == .failed)
        #expect(server.wasAsked)
        #expect(!elsewhere.wasAsked)
    }

    /// A feed server can make an `ETag` or a date unique to one Mac and read it back in the next request (RFC 9110,
    /// section 17.14), so the session keeps no cache that would send one back.
    @Test func keepsNothingAFeedServerCouldReadBack() {
        let configuration = UpdateChecker.configuration
        #expect(configuration.urlCache == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(configuration.httpCookieStorage == nil)
    }

    @Test func keepsANotesLinkOnlyWhenItIsAWholeHTTPSAddress() throws {
        func item(linking link: String) throws -> AppcastItem {
            let feed = """
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>
            <sparkle:releaseNotesLink>\(link)</sparkle:releaseNotesLink>
            <enclosure url="https://example.com/a.zip" sparkle:version="200" sparkle:shortVersionString="2.0"/>
            </item></channel></rss>
            """
            let releases = Appcast.releases(in: Data(feed.utf8), systemVersion: "26.0.0", isAppleSilicon: true)
            return try #require(releases?.first)
        }

        #expect(try item(linking: "https://example.com/notes.html").notesPage != nil)
        let refused = [
            "http://example.com/notes.html", "file:///etc/hosts", "notes.html", "//example.com/notes.html",
            "https:notes.html", "https:///notes.html",
        ]
        for link in refused {
            let read = try item(linking: link)
            #expect(read.notesPage == nil, "\(link)")
            #expect(read.releaseNotes == nil, "\(link)")
        }
    }
}
