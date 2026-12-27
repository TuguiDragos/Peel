import Foundation
@testable import PeelCore
import Synchronization
import Testing

/// Answers every request from a table of canned replies, keyed by host, and sends nothing anywhere.
private final class CannedProtocol: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 200
        var body = Data()
        var headers: [String: String]?
        var redirect: String?
        var stopsAfterTheBody = false
    }

    static let replies = Mutex<[String: Reply]>([:])
    static let asked = Mutex<[String]>([])
    static let addresses = Mutex<[String]>([])
    static let times = Mutex<[ContinuousClock.Instant]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let host = request.url?.host() ?? ""
        Self.asked.withLock { $0.append(host) }
        Self.times.withLock { $0.append(.now) }
        Self.addresses.withLock { $0.append(request.url?.absoluteString ?? "") }
        guard let reply = Self.replies.withLock({ $0[host] }), let url = request.url,
              let response = HTTPURLResponse(
                url: url, statusCode: reply.status, httpVersion: "HTTP/1.1", headerFields: reply.headers
              )
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        if let redirect = reply.redirect, let target = URL(string: redirect) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        if reply.stopsAfterTheBody {
            client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}

/// Fails every request as macOS does when this Mac isn't online.
private final class OfflineProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
}

/// Fails every request as a server that closes the connection without answering does.
private final class DroppedProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
    }
}

/// The part of the update check that talks to the network, against replies written here.
@Suite(.serialized) struct UpdateCheckerTests {
    private var checker: UpdateChecker {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CannedProtocol.self]
        return UpdateChecker(session: URLSession(configuration: configuration), appStoreWindow: .forTheAppStore())
    }

    @Test func aServerThatDropsTheConnectionIsNoMacOffline() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DroppedProtocol.self]
        let checker = { (isOnline: Bool) in
            UpdateChecker(
                session: URLSession(configuration: configuration), appStoreWindow: .forTheAppStore(),
                isOnline: { isOnline }
            )
        }
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Fed.app"), bundleIdentifier: "org.example.fed", name: "Fed",
            version: "1.0", updateFeed: .sparkle(URL(string: "https://feed.example.com/appcast.xml")!)
        )

        let dropped = await checker(true).answer(for: app)
        let lost = await checker(false).answer(for: app)

        #expect(dropped.status == .failed && !dropped.wasOffline)
        #expect(lost.status == .failed && lost.wasOffline)
    }

    /// A session that waits for a network waits too for a server whose name doesn't resolve or that refuses the
    /// connection. With this Mac online, that is the server's failure, in macOS's words, and not a Mac offline.
    /// macOS 27 says of a refused secure connection now that it could not connect, now that TLS failed.
    @Test func aFeedServerThatRefusesTheConnectionIsNoMacOffline() async throws {
        let feed = try #require(URL(string: "https://127.0.0.1:9/appcast.xml"))
        let checker = UpdateChecker(appStoreWindow: .forTheAppStore(), isOnline: { true })
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Fed.app"), bundleIdentifier: "org.example.fed", name: "Fed",
            version: "1.0", updateFeed: .sparkle(feed)
        )
        let network = try #require(Bundle(identifier: "com.apple.CFNetwork"))
        let words = [URLError.Code.cannotConnectToHost, .secureConnectionFailed].map { code in
            UpdateFailure.Cause.noAnswer(network.localizedString(forKey: "Err\(code.rawValue)", value: nil, table: nil))
        }

        let answer = await checker.answer(for: app)

        #expect(answer.status == .failed && !answer.wasOffline && answer.reachedNoServer)
        let failure = try #require(answer.failure)
        #expect(failure.asked == .server("127.0.0.1"))
        #expect(words.contains(failure.cause))
    }

    @Test func aRequestThatWaitsForANetworkThisMacLacksLearnsNothing() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.waitsForConnectivity = true
        configuration.timeoutIntervalForResource = 2
        let checker = UpdateChecker(
            session: URLSession(configuration: configuration), appStoreWindow: .forTheAppStore(), isOnline: { false }
        )
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Fed.app"), bundleIdentifier: "org.example.fed", name: "Fed",
            version: "1.0", updateFeed: .sparkle(URL(string: "https://127.0.0.1:9/appcast.xml")!)
        )

        let answer = await checker.answer(for: app)

        #expect(answer.status == .failed && answer.wasOffline)
    }

    @Test func knowsWhetherThisMacHasANetworkWithinASecond() async {
        let check = await timedWhereItRuns { await NetworkPath.isOnline() }

        #expect(check.took < .seconds(2))
    }

    @Test func aCheckFromAMacThatIsntOnlineLearnsNothing() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OfflineProtocol.self]
        let offline = UpdateChecker(
            session: URLSession(configuration: configuration), appStoreWindow: .forTheAppStore()
        )
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Fed.app"), bundleIdentifier: "org.example.fed", name: "Fed",
            version: "1.0", updateFeed: .sparkle(URL(string: "https://feed.example.com/appcast.xml")!)
        )

        let away = await offline.answer(for: app)
        let down = await checker.answer(for: app)

        #expect(away.status == .failed && away.wasOffline)
        #expect(down.status == .failed && !down.wasOffline)
        let page = UpdateAnswer(
            status: .updateAvailable(version: "1.1", source: .developer, releaseNotes: nil),
            notesPage: URL(string: "https://notes.example.com/1.1.html")
        )
        #expect(await offline.releaseNotes(for: app, answer: page) == .offline)
        #expect(UpdateChecker.configuration.waitsForConnectivity)
    }

    /// Apple's lookup answers HTTP 400 for a region with no store, such as `150` (Europe), `001` (the world), or
    /// `AQ`. A region that is not two letters, or no region at all, asks the US store.
    @Test func asksAStoreThatExists() {
        #expect(UpdateChecker.storefront(of: Locale(identifier: "ro_RO")) == "ro")
        #expect(UpdateChecker.storefront(of: Locale(identifier: "en_US@rg=dezzzz")) == "de")
        #expect(UpdateChecker.storefront(of: Locale(identifier: "en_150")) == "us")
        #expect(UpdateChecker.storefront(of: Locale(identifier: "en_001")) == "us")
        #expect(UpdateChecker.storefront(of: Locale(identifier: "en")) == "us")
    }

    /// A two-letter region with no store, such as `AQ`, is refused too, so a 400 is retried with the US store.
    @Test func aRefusedStoreIsAskedOnceMoreAsTheUnitedStates() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CannedProtocol.self]
        let antarctic = UpdateChecker(
            session: URLSession(configuration: configuration), locale: Locale(identifier: "en_AQ"),
            appStoreWindow: .forTheAppStore()
        )
        let sold = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"),
            bundleIdentifier: "com.example.notes",
            name: "Notes Pro",
            version: "1.0",
            isFromAppStore: true,
            updateFeed: .appStore(.mac)
        )
        reply("itunes.apple.com", status: 400, #"{"errorMessage":"Invalid value(s) for key(s): [country]"}"#)
        #expect(await antarctic.status(for: sold) == .failed)
        #expect(CannedProtocol.asked.withLock { $0 } == ["itunes.apple.com", "itunes.apple.com"])
        reply("itunes.apple.com", status: 503, "")
        #expect(await antarctic.status(for: sold) == .failed)
        #expect(CannedProtocol.asked.withLock { $0 } == ["itunes.apple.com"], "only a refusal is asked again")
    }

    private func sparkleApp(version: String = "1.0", build: String = "100") -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/Editor.app"), bundleIdentifier: "com.example.editor", name: "Editor",
            version: version, buildVersion: build, updateFeed: .sparkle(URL(string: "https://feed.example.com/appcast.xml")!)
        )
    }

    private func reply(_ host: String, status: Int = 200, _ body: String) {
        CannedProtocol.replies.withLock { $0 = [host: .init(status: status, body: Data(body.utf8))] }
        CannedProtocol.asked.withLock { $0 = [] }
    }

    private func appcast(_ items: String) -> String {
        "<rss xmlns:sparkle=\"http://www.andymatuschak.org/xml-namespaces/sparkle\"><channel>\(items)</channel></rss>"
    }

    /// Sparkle compares build numbers, so a feed's `sparkle:version` is compared with the app's `CFBundleVersion`.
    @Test func comparesTheFeedsBuildWithTheAppsBuild() async {
        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"101\" sparkle:shortVersionString=\"1.0\" /></item>"))
        #expect(
            await checker.status(for: sparkleApp())
                == .updateAvailable(version: "1.0", source: .developer, releaseNotes: nil)
        )

        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"100\" sparkle:shortVersionString=\"1.0\" /></item>"))
        #expect(await checker.status(for: sparkleApp()) == .upToDate)
    }

    @Test func aBlankBuildLeavesTheComparisonToTheVersions() async throws {
        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"101\" sparkle:shortVersionString=\"1.0\" /></item>"))
        let directory = try TemporaryDirectory()
        let info = [
            "CFBundleIdentifier": "org.example.editor", "CFBundleShortVersionString": "1.0", "CFBundleVersion": " ",
            "SUFeedURL": "https://feed.example.com/appcast.xml",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: directory.file("Editor.app/Contents/Info.plist"))
        let app = try #require(AppInspector.inspect(directory.url.appending(path: "Editor.app")))

        #expect(await checker.status(for: app) == .upToDate)
    }

    @Test func asksNothingAboutAnAppFromSetapp() async throws {
        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /></item>"))
        func inspected(_ identifier: String, in directory: borrowing TemporaryDirectory) throws -> InstalledApp {
            let info = [
                "CFBundleIdentifier": identifier, "CFBundleShortVersionString": "1.0", "CFBundleVersion": "100",
                "SUFeedURL": "https://feed.example.com/appcast.xml",
            ]
            let data = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            try data.write(to: directory.file("Sample.app/Contents/Info.plist"))
            return try #require(AppInspector.inspect(directory.url.appending(path: "Sample.app")))
        }

        let fromSetapp = try TemporaryDirectory()
        #expect(await checker.status(for: try inspected("org.example.Sample-setapp", in: fromSetapp)) == .unsupported)
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)

        let sold = try TemporaryDirectory()
        #expect(
            await checker.status(for: try inspected("org.example.Sample", in: sold))
                == .updateAvailable(version: "2.0", source: .developer, releaseNotes: nil)
        )
        #expect(CannedProtocol.asked.withLock { $0 } == ["feed.example.com"])
    }

    @Test func asksTheAppStoreNoFasterThanItsWindowLets() async {
        CannedProtocol.replies.withLock {
            $0 = ["itunes.apple.com": .init(body: Data(#"{"resultCount":0,"results":[]}"#.utf8))]
        }
        CannedProtocol.times.withLock { $0 = [] }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CannedProtocol.self]
        let checker = UpdateChecker(
            session: URLSession(configuration: configuration),
            appStoreWindow: RequestWindow(limit: 2, window: .milliseconds(600))
        )
        let apps = (1...3).map { index in
            InstalledApp(
                url: URL(filePath: "/Applications/Store \(index).app"), bundleIdentifier: "org.example.store\(index)",
                name: "Store \(index)", version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
            )
        }

        await withTaskGroup(of: Void.self) { group in
            for app in apps {
                group.addTask { _ = await checker.status(for: app, preference: .appStore) }
            }
        }

        let times = CannedProtocol.times.withLock { $0 }.sorted()
        #expect(times.count == 3)
        #expect(times.count == 3 && times[2] - times[0] >= .milliseconds(400), "\(times)")
    }

    /// Only a 200 is an answer, and what is not an appcast is a failed check.
    @Test func readsOnlyAProperAnswer() async {
        reply("feed.example.com", status: 404, appcast("<item><sparkle:version>999</sparkle:version></item>"))
        #expect(await checker.status(for: sparkleApp()) == .failed)

        reply("feed.example.com", "<html>Sign in to continue</html")
        #expect(await checker.status(for: sparkleApp()) == .failed)

        reply("feed.example.com", "<html><body><p>Sign in to continue</p></body></html>")
        #expect(await checker.status(for: sparkleApp()) == .failed)

        reply("feed.example.com", "<plist version=\"1.0\"><dict><key>SUFeedEntries</key><array><dict><key>SUFeedEntryShortVersionString</key><string>16.0.3</string></dict></array></dict></plist>")
        #expect(await checker.status(for: sparkleApp()) == .failed)
    }

    @Test func saysWhyACheckFailed() async throws {
        let feed = UpdateFailure.Asked.server("feed.example.com")
        let failure = { await self.checker.answer(for: self.sparkleApp()).failure }
        let set = { (reply: CannedProtocol.Reply) in
            CannedProtocol.replies.withLock { $0 = ["feed.example.com": reply] }
        }

        for status in [404, 503, 204] {
            reply("feed.example.com", status: status, "")
            #expect(await failure() == UpdateFailure(asked: feed, cause: .answered(status)))
        }
        set(.init(body: Data("<html><body>Sign in</body></html>".utf8), headers: ["Content-Type": "text/html"]))
        #expect(await failure() == UpdateFailure(asked: feed, cause: .unreadable(type: "text/html")))
        reply("feed.example.com", "<rss><channel>")
        let undeclared = await failure()
        #expect(undeclared == UpdateFailure(asked: feed, cause: .unreadable(type: nil)))
        set(.init(body: Data("<html>".utf8), headers: ["Content-Type": " Text/HTML ; charset=utf-8"]))
        let declared = await failure()
        #expect(declared == UpdateFailure(asked: feed, cause: .unreadable(type: "text/html")))
        set(.init(body: Data("x".utf8), headers: ["Content-Length": "\(UpdateChecker.maximumFeedBytes + 1)"]))
        #expect(await failure() == UpdateFailure(asked: feed, cause: .tooLarge))
        set(.init(body: Data(count: UpdateChecker.maximumFeedBytes + 1)))
        #expect(await failure() == UpdateFailure(asked: feed, cause: .tooLarge))
        set(.init(status: 302, headers: ["Location": "http://feed.example.com/a.xml?k=1"], redirect: "http://feed.example.com/a.xml?k=1"))
        #expect(await failure() == UpdateFailure(asked: feed, cause: .sentOnTo("http://feed.example.com/a.xml")))
        set(.init(body: Data(appcast("<item>").utf8), stopsAfterTheBody: true))
        let cut = try #require(await failure())
        #expect(cut.asked == feed)
        guard case .noAnswer(let words) = cut.cause else { Issue.record("\(cut)"); return }
        #expect(!words.isEmpty)
        CannedProtocol.replies.withLock { $0 = [:] }
        let unreached = try #require(await failure())
        #expect(unreached.asked == feed)
        guard case .noAnswer(let reason) = unreached.cause else { Issue.record("\(unreached)"); return }
        #expect(!reason.isEmpty)

        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"100\" sparkle:shortVersionString=\"1.0\" /></item>"))
        #expect(await failure() == nil)
    }

    /// A working feed whose every release needs a newer macOS is not a feed that is down. Counted as a failure,
    /// it would read "Update check failed" and be retried every two days, forever.
    @Test func aFeedWithNothingForThisMacIsUpToDate() async {
        reply("feed.example.com", appcast("<item><sparkle:version>200</sparkle:version><sparkle:minimumSystemVersion>99.0</sparkle:minimumSystemVersion></item>"))
        #expect(await checker.status(for: sparkleApp()) == .upToDate)
    }

    /// A release for Apple silicon only is an update on this Mac when it has Apple silicon, and nothing at all when
    /// it has an Intel processor.
    @Test func aReleaseForAppleSiliconIsAnUpdateOnlyOnAppleSilicon() async {
        reply("feed.example.com", appcast("<item><sparkle:version>200</sparkle:version><sparkle:shortVersionString>2.0</sparkle:shortVersionString><sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements></item>"))
        let expected: UpdateStatus = HostArchitecture.isAppleSilicon
            ? .updateAvailable(version: "2.0", source: .developer, releaseNotes: nil)
            : .upToDate
        #expect(await checker.status(for: sparkleApp()) == expected)
    }

    private let homebrewChecked = Date(timeIntervalSince1970: 1_792_315_250)

    private func checking(at now: Date) -> UpdateChecker {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CannedProtocol.self]
        return UpdateChecker(
            session: URLSession(configuration: configuration), clock: { now }, appStoreWindow: .forTheAppStore()
        )
    }

    private var feedlessApp: InstalledApp {
        InstalledApp(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "com.example.app", name: "Example", version: "1.0")
    }

    private var fedApp: InstalledApp {
        InstalledApp(
            url: feedlessApp.url, bundleIdentifier: feedlessApp.bundleIdentifier, name: feedlessApp.name,
            version: "1.0", buildVersion: "100", updateFeed: sparkleApp().updateFeed
        )
    }

    private func cask(latest: String = "1.0", checked: Date?) -> HomebrewPackage {
        HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", latestVersion: latest, isOutdated: latest != "1.0",
            appNames: ["Example.app"]
        ).noting(lastUpdateCheck: checked)
    }

    /// Many apps installed with Homebrew carry no update feed of their own. In the automatic mode, Homebrew's
    /// answer is used for them rather than "Can't check for updates".
    @Test func automaticFallsBackToWhatHomebrewKnows() async {
        let app = feedlessApp
        let current = cask(checked: homebrewChecked)
        let checker = checking(at: homebrewChecked + 60 * 60)
        reply("nowhere.example.com", "")

        #expect(await checker.status(for: app, preference: .automatic, casks: [current]) == .upToDate)
        #expect(await checker.status(for: app, preference: .automatic, casks: []) == .unsupported)
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)

        // Its own feed fails: Homebrew's answer still stands.
        reply("feed.example.com", status: 500, "")
        var fed = sparkleApp()
        fed = InstalledApp(
            url: app.url,
            bundleIdentifier: app.bundleIdentifier,
            name: app.name,
            version: "1.0",
            updateFeed: fed.updateFeed
        )
        #expect(await checker.status(for: fed, preference: .automatic, casks: [current]) == .upToDate)
    }

    @Test func homebrewCanNotSayAnAppIsUpToDateADayAfterItChecked() async {
        let later = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let current = [cask(checked: homebrewChecked)]
        reply("nowhere.example.com", "")

        #expect(await later.status(for: feedlessApp, preference: .automatic, casks: current) == .unsupported)
        #expect(await later.status(for: feedlessApp, preference: .homebrew, casks: current) == .unsupported)
        #expect(
            await later.status(for: feedlessApp, preference: .automatic, casks: [cask(checked: nil)]) == .unsupported,
            "no check known"
        )
        #expect(
            await later.status(for: feedlessApp, casks: [cask(latest: "2.0", checked: nil)])
                == .updateAvailable(version: "2.0", source: .homebrew, releaseNotes: nil)
        )
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)

        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /></item>"))
        #expect(
            await later.status(for: fedApp, preference: .homebrew, casks: current)
                == .updateAvailable(version: "2.0", source: .developer, releaseNotes: nil)
        )
        #expect(CannedProtocol.asked.withLock { $0 } == ["feed.example.com"])

        reply("feed.example.com", status: 500, "")
        #expect(await later.status(for: fedApp, preference: .automatic, casks: current) == .failed)
    }

    @Test func answersWithoutAServerWhatHomebrewAndTheAppAloneDecide() async {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let later = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let current = [cask(checked: homebrewChecked)]
        let outdated = [cask(latest: "2.0", checked: nil)]
        let update = UpdateStatus.updateAvailable(version: "2.0", source: .homebrew, releaseNotes: nil)
        reply("nowhere.example.com", "")

        for preference in UpdateSource.allCases {
            for casks in [outdated, current, []] {
                for checker in [recent, later] {
                    let decided = checker.statusWithoutAsking(for: feedlessApp, preference: preference, casks: casks)
                    #expect(decided != nil)
                    #expect(await decided == checker.status(for: feedlessApp, preference: preference, casks: casks))
                }
            }
        }
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)

        #expect(recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: current) == .upToDate)
        #expect(later.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: current) == .unsupported)
        #expect(later.statusWithoutAsking(for: feedlessApp, preference: .developer, casks: outdated) == update)
        #expect(later.statusWithoutAsking(for: fedApp, preference: .automatic, casks: outdated) == update)
        #expect(recent.statusWithoutAsking(for: fedApp, preference: .automatic, casks: current) == nil, "feed first")
        #expect(recent.statusWithoutAsking(for: fedApp, preference: .homebrew, casks: current) == .upToDate)
        #expect(later.statusWithoutAsking(for: fedApp, preference: .homebrew, casks: current) == nil, "its feed answers")
        #expect(recent.statusWithoutAsking(for: fedApp, preference: .developer, casks: outdated) == nil)
    }

    @Test func namesTheCaskHomebrewHasNotCheckedForADay() {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let later = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let current = [cask(checked: homebrewChecked)]
        let unknown = [cask(checked: nil)]
        let outdated = [cask(latest: "2.0", checked: homebrewChecked)]

        #expect(later.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: current)?.cask.name == "example")
        #expect(later.homebrewCannotTell(about: feedlessApp, preference: .homebrew, casks: current)?.cask.name == "example")
        #expect(recent.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: unknown)?.cask.name == "example")
        #expect(recent.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: current) == nil)
        #expect(
            later.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: outdated) == nil,
            "an update Homebrew knows of is an answer"
        )
        #expect(later.homebrewCannotTell(about: feedlessApp, preference: .developer, casks: current)?.cask.name == "example")
        #expect(later.homebrewCannotTell(about: feedlessApp, preference: .appStore, casks: current)?.cask.name == "example")
        #expect(later.homebrewCannotTell(about: soldApp, preference: .appStore, casks: current) == nil, "Apple asked")
        #expect(later.homebrewCannotTell(about: fedApp, preference: .automatic, casks: current) == nil, "its feed")
        #expect(later.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: []) == nil)
        let notChecked = later.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: current)
        #expect(notChecked?.reason == .notCheckedRecently)
    }

    @Test func saysWhyItCanNotCheckAnApp() {
        let checker = checking(at: homebrewChecked)
        let iPad = InstalledApp(
            url: URL(filePath: "/Applications/Board.app"), bundleIdentifier: "org.example.board", name: "Board",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.iPhoneAndiPad(item: 1, store: "de"))
        )
        let mac = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"), bundleIdentifier: "org.example.notes", name: "Notes Pro",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
        )
        let unversioned = InstalledApp(
            url: URL(filePath: "/Applications/Tool.app"), bundleIdentifier: "org.example.tool", name: "Tool"
        )

        #expect(checker.whyItCannotCheck(iPad, preference: .automatic, casks: []) == .notInTheAppStore)
        #expect(checker.whyItCannotCheck(mac, preference: .automatic, casks: []) == .notInTheAppStore)
        #expect(checker.whyItCannotCheck(feedlessApp, preference: .automatic, casks: []) == .namesNoFeed)
        #expect(checker.whyItCannotCheck(unversioned, preference: .automatic, casks: []) == .namesNoVersion)
        let stale = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let current = cask(checked: homebrewChecked)
        let reason = stale.whyItCannotCheck(feedlessApp, preference: .automatic, casks: [current])
        #expect(reason == .homebrewCannotTell(HomebrewCannotTell(cask: current, reason: .notCheckedRecently)))
    }

    @Test func aHomebrewCheckDatedLaterThanNowIsNotRecent() {
        let earlier = checking(at: homebrewChecked - 300 * 24 * 60 * 60)
        let current = cask(checked: homebrewChecked)
        let reason = earlier.whyItCannotCheck(feedlessApp, preference: .automatic, casks: [current])

        #expect(reason == .homebrewCannotTell(HomebrewCannotTell(cask: current, reason: .notCheckedRecently)))
    }

    @Test func takesNoUpToDateFromHomebrewWhereItComparesNoVersion() {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let newest = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "latest", latestVersion: "latest", appNames: ["Example.app"]
        ).noting(lastUpdateCheck: homebrewChecked)
        let updatesItself = HomebrewPackage(
            name: "example", kind: .cask, installedVersion: "1.0", latestVersion: "1.0", appNames: ["Example.app"],
            appStanzas: 1, appUpdatesItself: true
        ).noting(lastUpdateCheck: homebrewChecked)
        let leftToTheApp = updatesItself.noting([.leavesAppsThatUpdateThemselves])
        let compared = updatesItself.noting([])

        #expect(recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: [newest]) == .unsupported)
        #expect(
            recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: [leftToTheApp]) == .unsupported
        )
        #expect(recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: [compared]) == .upToDate)
        #expect(recent.statusWithoutAsking(for: fedApp, preference: .homebrew, casks: [newest]) == nil, "its feed answers")
        let installsTheNewest = recent.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: [newest])
        let leftToItsApp = recent.homebrewCannotTell(about: feedlessApp, preference: .homebrew, casks: [leftToTheApp])
        #expect(installsTheNewest?.reason == .installsTheNewest)
        #expect(leftToItsApp?.reason == .leftToTheApp)
        #expect(recent.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: [compared]) == nil)
    }

    @Test func homebrewSaysNothingOfAnAppItInstalledFromAPackageThatUpdatesItself() throws {
        let json = """
        {"formulae": [], "casks": [{"token": "example", "installed": "1.0", "version": "1.1", "outdated": false,
          "auto_updates": true, "artifacts": [{"pkg": ["Example.pkg"]}]}]}
        """
        let place = PathPattern.comparablePath(of: feedlessApp.url)
        let casks = try #require(Homebrew.parseInstalled(Data(json.utf8))).map {
            $0.noting(lastUpdateCheck: homebrewChecked).noting(packagedApps: [place])
        }
        let recent = checking(at: homebrewChecked + 60 * 60)

        #expect(recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: casks) == .unsupported)
        #expect(recent.statusWithoutAsking(for: fedApp, preference: .homebrew, casks: casks) == nil, "its feed answers")
        let silence = recent.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: casks)
        #expect(silence?.reason == .leftToTheApp)
    }

    @Test func comparesTheVersionAnAppRunsAfterItUpdatedItself() {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let obsidian = InstalledApp(
            url: URL(filePath: "/Applications/Obsidian.app"), bundleIdentifier: "md.obsidian", name: "Obsidian",
            version: "1.15.0", runningVersion: "1.15.1"
        )
        func listed(_ latest: String) -> [HomebrewPackage] {
            [
                HomebrewPackage(
                    name: "obsidian", kind: .cask, latestVersion: latest, appNames: ["Obsidian.app"],
                    leftoverPatterns: ["~/Library/Preferences/md.obsidian.plist"], appUpdatesItself: true
                ).noting(lastUpdateCheck: homebrewChecked),
            ]
        }
        let newer = UpdateStatus.updateAvailable(version: "1.15.2", source: .homebrew, releaseNotes: nil)

        #expect(recent.statusWithoutAsking(for: obsidian, preference: .automatic, casks: listed("1.15.1")) == .upToDate)
        #expect(recent.statusWithoutAsking(for: obsidian, preference: .automatic, casks: listed("1.15.2")) == newer)
    }

    @Test func answersFromTheCatalogAboutACopyHomebrewDidNotInstall() async {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let later = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let checked = homebrewChecked
        func listed(_ latest: String, _ settings: Homebrew.Overrides = []) -> [HomebrewPackage] {
            [
                HomebrewPackage(
                    name: "example", kind: .cask, latestVersion: latest, appNames: ["Example.app"],
                    quitIdentifiers: ["com.example.app"], appUpdatesItself: true
                ).noting(lastUpdateCheck: checked).noting(settings),
            ]
        }
        let update = UpdateStatus.updateAvailable(version: "2.0", source: .homebrew, releaseNotes: nil)
        reply("nowhere.example.com", "")

        #expect(recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: listed("2.0")) == update)
        #expect(recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: listed("1.0")) == .upToDate)
        #expect(later.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: listed("1.0")) == .unsupported)
        #expect(await recent.status(for: feedlessApp, preference: .homebrew, casks: listed("1.0")) == .upToDate)
        let leftToTheApp = listed("1.0", [.leavesAppsThatUpdateThemselves])
        #expect(
            recent.statusWithoutAsking(for: feedlessApp, preference: .automatic, casks: leftToTheApp) == .upToDate,
            "Homebrew's settings decide only what it upgrades"
        )
        for preference in UpdateSource.allCases {
            let decided = { (known: UpdateStatus?) in
                recent.statusWithoutAsking(for: fedApp, preference: preference, casks: listed("2.0"), known: known)
            }
            #expect(decided(nil) == nil)
            #expect(decided(.failed) == update)
        }
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)

        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"100\" sparkle:shortVersionString=\"1.0\" /></item>"))
        #expect(await recent.status(for: fedApp, preference: .automatic, casks: listed("2.0")) == .upToDate, "its feed")
        reply("feed.example.com", status: 500, "")
        let answer = await recent.answer(for: fedApp, preference: .automatic, casks: listed("2.0"))
        #expect(answer.status == update)
        #expect(answer.standsInFor == .failed)
        #expect(answer.failure == UpdateFailure(asked: .server("feed.example.com"), cause: .answered(500)))

        let cannotTell = { (checker: UpdateChecker, casks: [HomebrewPackage]) in
            checker.homebrewCannotTell(about: feedlessApp, preference: .automatic, casks: casks)?.reason
        }
        #expect(cannotTell(later, listed("1.0")) == .notCheckedRecently)
        #expect(cannotTell(recent, listed("latest")) == .installsTheNewest)
        #expect(cannotTell(later, listed("1")) == nil, "a version written otherwise, which no check decides")
        #expect(cannotTell(recent, listed("1.0")) == nil)
    }

    private var soldApp: InstalledApp {
        InstalledApp(
            url: feedlessApp.url, bundleIdentifier: feedlessApp.bundleIdentifier, name: feedlessApp.name,
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
        )
    }

    @Test func everyPreferenceTurnsToHomebrewOnceItsOwnSourceCanNotAnswer() async {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let later = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let current = [cask(checked: homebrewChecked)]
        let outdated = [cask(latest: "2.0", checked: homebrewChecked)]
        let update = UpdateStatus.updateAvailable(version: "2.0", source: .homebrew, releaseNotes: nil)
        reply("nowhere.example.com", "")

        #expect(await recent.status(for: feedlessApp, preference: .developer, casks: current) == .upToDate)
        #expect(await recent.status(for: feedlessApp, preference: .appStore, casks: current) == .upToDate)
        #expect(await recent.status(for: feedlessApp, preference: .developer, casks: outdated) == update)
        #expect(await later.status(for: feedlessApp, preference: .developer, casks: current) == .unsupported)
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)

        reply("feed.example.com", status: 500, "")
        #expect(await recent.status(for: fedApp, preference: .developer, casks: current) == .upToDate)
        #expect(await recent.answer(for: fedApp, preference: .developer, casks: current).standsInFor == .failed)
        #expect(await recent.answer(for: fedApp, preference: .developer, casks: []).standsInFor == nil)

        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"100\" sparkle:shortVersionString=\"1.0\" /></item>"))
        #expect(await recent.status(for: fedApp, preference: .developer, casks: outdated) == .upToDate, "its feed first")
        #expect(await recent.status(for: fedApp, preference: .automatic, casks: outdated) == update)
    }

    @Test func aSourceThatHadNoAnswerGivesWayToWhatHomebrewKnowsNow() {
        let recent = checking(at: homebrewChecked + 60 * 60)
        let later = checking(at: homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        let current = [cask(checked: homebrewChecked)]
        let found = UpdateStatus.updateAvailable(version: "1.1", source: .developer, releaseNotes: nil)
        let decided = { (checker: UpdateChecker, preference: UpdateSource, known: UpdateStatus?) in
            checker.statusWithoutAsking(for: fedApp, preference: preference, casks: current, known: known)
        }

        #expect(decided(recent, .developer, .failed) == .upToDate)
        #expect(decided(recent, .appStore, .unsupported) == .upToDate)
        #expect(decided(recent, .automatic, .failed) == .upToDate)
        #expect(decided(recent, .developer, .upToDate) == nil)
        #expect(decided(recent, .developer, found) == nil)
        #expect(decided(recent, .developer, nil) == nil)
        #expect(decided(later, .developer, .failed) == .failed, "Homebrew can no longer tell")
        #expect(decided(later, .appStore, .unsupported) == .unsupported)
    }

    @Test func anAppStorePageThatIsNoWebPageIsNotKept() async {
        let sold = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"),
            bundleIdentifier: "com.example.notes",
            name: "Notes Pro",
            version: "1.0",
            isFromAppStore: true,
            updateFeed: .appStore(.mac)
        )

        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"mac-software","version":"2.0","trackViewUrl":"file:///Applications/Calculator.app"}]}"#)
        #expect(await checker.status(for: sold) == .updateAvailable(version: "2.0", source: .appStore))
    }

    @Test func aMacAppReadsNoIPhoneRecord() async {
        let sold = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"),
            bundleIdentifier: "com.example.notes",
            name: "Notes Pro",
            version: "1.0",
            isFromAppStore: true,
            updateFeed: .appStore(.mac)
        )

        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"software","version":"3.6.7","supportedDevices":["MacDesktop-MacDesktop","iPhone5s-iPhone5s","iPadAir-iPadAir"],"trackViewUrl":"https://apps.apple.com/app/id1"}]}"#)
        #expect(await checker.status(for: sold) == .unsupported)

        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"mac-software","version":"2.0","trackViewUrl":"https://apps.apple.com/app/id1"}]}"#)
        #expect(
            await checker.status(for: sold)
                == .updateAvailable(
                    version: "2.0",
                    source: .appStore,
                    releaseNotes: URL(string: "https://apps.apple.com/app/id1")
                )
        )

        reply("itunes.apple.com", #"{"resultCount":0,"results":[]}"#)
        #expect(await checker.status(for: sold) == .unsupported)

        reply("itunes.apple.com", "<html>")
        #expect(await checker.status(for: sold) == .failed, "an answer Peel can't read is still a failed check")
        let unreadable = await checker.answer(for: sold).failure
        #expect(unreadable == UpdateFailure(asked: .appStore, cause: .unreadable(type: nil)))
        reply("itunes.apple.com", status: 503, "")
        #expect(await checker.answer(for: sold).failure == UpdateFailure(asked: .appStore, cause: .answered(503)))
    }

    @Test func keepsAnAppStoreUpdateWhenALaterAnswerNamesAnOlderVersion() async {
        let notes = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"), bundleIdentifier: "com.example.notes", name: "Notes Pro",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
        )
        let found = UpdateStatus.updateAvailable(version: "1.2", source: .appStore)
        let mac = { (version: String) in #"{"resultCount":1,"results":[{"kind":"mac-software","version":"\#(version)"}]}"# }

        reply("itunes.apple.com", mac("1.1"))
        #expect(await checker.status(for: notes, earlier: found) == .failed)
        #expect(
            await checker.answer(for: notes, earlier: found).failure
                == UpdateFailure(asked: .appStore, cause: .olderThanFound(version: "1.1", found: "1.2"))
        )
        reply("itunes.apple.com", mac("1.0"))
        #expect(await checker.status(for: notes, earlier: found) == .failed)
        reply("itunes.apple.com", mac("1.3"))
        #expect(await checker.status(for: notes, earlier: found) == .updateAvailable(version: "1.3", source: .appStore))
        reply("itunes.apple.com", mac("1.1"))
        #expect(await checker.status(for: notes) == .updateAvailable(version: "1.1", source: .appStore))
    }

    @Test func aVersionThisMacsMacOSIsTooOldForIsNoUpdate() async {
        let notes = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"), bundleIdentifier: "com.example.notes", name: "Notes Pro",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
        )
        let iPad = InstalledApp(
            url: URL(filePath: "/Applications/Sketches.app"), bundleIdentifier: "com.example.sketches", name: "Sketches",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.iPhoneAndiPad(item: 1, store: "de"))
        )
        let needing = { (kind: String, minimum: String) in
            #"{"resultCount":1,"results":[{"kind":"\#(kind)","trackId":1,"version":"2.0","minimumOsVersion":"\#(minimum)"}]}"#
        }

        reply("itunes.apple.com", needing("mac-software", "99.0"))
        #expect(await checker.status(for: notes) == .upToDate)
        reply("itunes.apple.com", needing("mac-software", "26.0"))
        #expect(await checker.status(for: notes) == .updateAvailable(version: "2.0", source: .appStore))
        reply("itunes.apple.com", needing("software", "99.0"))
        #expect(await checker.status(for: iPad) == .updateAvailable(version: "2.0", source: .appStore))
    }

    @Test func believesTheAppStoreNoLongerListsAnAppWithAnUpdateFoundOnlyOnTheSecondAnswer() async {
        let notes = InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"), bundleIdentifier: "com.example.notes", name: "Notes Pro",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
        )
        let found = UpdateStatus.updateAvailable(version: "1.2", source: .appStore)
        reply("itunes.apple.com", #"{"resultCount":0,"results":[]}"#)

        let first = await checker.answer(for: notes, earlier: found)
        #expect(first.status == .failed && first.isNotListed)
        #expect(first.failure == UpdateFailure(asked: .appStore, cause: .unlistedAfterAnUpdate))
        #expect(first.following(found) == found)
        #expect(await checker.status(for: notes, earlier: found, notListedBefore: true) == .unsupported)
        #expect(await checker.status(for: notes) == .unsupported, "with no update found, it is believed at once")
    }

    @Test func asksTheMacListingOfAMacAppSoldWithItsIPhoneVersion() async {
        let notes = { (version: String) in
            InstalledApp(
                url: URL(filePath: "/Applications/Notes.app"), bundleIdentifier: "org.example.notes", name: "Notes",
                version: version, isFromAppStore: true, updateFeed: .appStore(.mac)
            )
        }
        CannedProtocol.addresses.withLock { $0 = [] }
        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"software","version":"7.1.30","supportedDevices":["MacDesktop-MacDesktop"],"trackViewUrl":"https://apps.apple.com/app/id1"}]}"#)
        #expect(
            await checker.status(for: notes("7.1.27"))
                == .updateAvailable(version: "7.1.30", source: .appStore, releaseNotes: URL(string: "https://apps.apple.com/app/id1"))
        )
        #expect(await checker.status(for: notes("7.1.30")) == .upToDate)
        let addresses = CannedProtocol.addresses.withLock { $0 }
        #expect(addresses.count == 2 && addresses.allSatisfy { $0.contains("entity=desktopSoftware") })
    }

    @Test func asksAboutAnIPhoneAppByItsListingNumberInTheStoreItCameFrom() async {
        let weather = InstalledApp(
            url: URL(filePath: "/Applications/Weather.app"), bundleIdentifier: "org.example.weather", name: "Weather",
            version: "6.9.1", isFromAppStore: true, updateFeed: .appStore(.iPhoneAndiPad(item: 1234, store: "de"))
        )
        CannedProtocol.addresses.withLock { $0 = [] }
        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"software","trackId":1234,"version":"6.9.2","trackViewUrl":"https://apps.apple.com/de/app/id1234"}]}"#)
        #expect(
            await checker.status(for: weather)
                == .updateAvailable(version: "6.9.2", source: .appStore, releaseNotes: URL(string: "https://apps.apple.com/de/app/id1234"))
        )
        #expect(CannedProtocol.addresses.withLock { $0 } == ["https://itunes.apple.com/lookup?id=1234&country=de"])

        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"software","trackId":5678,"version":"9.0"}]}"#)
        #expect(await checker.status(for: weather) == .unsupported, "another listing's record says nothing of this app")
    }

    @Test func checksAnIPhoneOrIPadAppOnTheMacAgainstItsOwnListing() async {
        let wrapped = { (version: String) in
            InstalledApp(
                url: URL(filePath: "/Applications/Weather.app"), bundleIdentifier: "org.example.weather",
                name: "Weather", version: version, isFromAppStore: true,
                updateFeed: .appStore(.iPhoneAndiPad(item: nil, store: nil))
            )
        }
        CannedProtocol.addresses.withLock { $0 = [] }
        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"software","version":"6.9.2","trackViewUrl":"https://apps.apple.com/app/id1","artistName":"Example LLC"}]}"#)
        #expect(
            await checker.status(for: wrapped("6.9.1"))
                == .updateAvailable(version: "6.9.2", source: .appStore, releaseNotes: URL(string: "https://apps.apple.com/app/id1"))
        )
        #expect(await checker.answer(for: wrapped("6.9.1")).developer == "Example LLC")
        #expect(await checker.status(for: wrapped("6.9.2")) == .upToDate)
        #expect(CannedProtocol.addresses.withLock { $0 }.allSatisfy { !$0.contains("entity=") })

        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"mac-software","version":"7.0","trackViewUrl":"https://apps.apple.com/app/id1"}]}"#)
        #expect(await checker.status(for: wrapped("6.9.2")) == .unsupported, "a Mac record says nothing of an iPad build")
    }

    /// An app whose bundle names no version, neither `CFBundleShortVersionString` nor `CFBundleVersion`, has nothing
    /// to compare a release with. Read as an empty version, any release was newer, forever. It claims no update, and
    /// nobody is asked.
    @Test func anAppThatNamesNoVersionClaimsNoUpdate() async {
        CannedProtocol.replies.withLock {
            $0 = [
                "feed.example.com": .init(body: Data(appcast("<item><sparkle:version>200</sparkle:version><sparkle:shortVersionString>2.0</sparkle:shortVersionString></item>").utf8)),
                "electron.example.com": .init(body: Data("version: 2.0.0\n".utf8)),
                "itunes.apple.com": .init(body: Data(#"{"resultCount":1,"results":[{"kind":"mac-software","version":"2.0","trackViewUrl":"https://apps.apple.com/app/id1"}]}"#.utf8)),
            ]
        }
        CannedProtocol.asked.withLock { $0 = [] }
        let feeds: [UpdateFeed] = [
            .sparkle(URL(string: "https://feed.example.com/appcast.xml")!),
            .electron(URL(string: "https://electron.example.com/latest-mac.yml")!),
            .appStore(.mac),
        ]
        for feed in feeds {
            let unversioned = InstalledApp(
                url: URL(filePath: "/Applications/Editor.app"), bundleIdentifier: "com.example.editor", name: "Editor",
                isFromAppStore: feed == .appStore(.mac), updateFeed: feed
            )
            #expect(await checker.status(for: unversioned) == .unsupported, "\(feed)")
        }
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)
    }
    private var storeApp: InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/Notes Pro.app"), bundleIdentifier: "com.example.notes", name: "Notes Pro",
            version: "1.0", isFromAppStore: true, updateFeed: .appStore(.mac)
        )
    }

    @Test func readsTheNotesInTheAnswerThatFoundTheUpdate() async {
        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /><description><![CDATA[<ul><li>New search</li></ul>]]></description></item>"))
        #expect(await checker.answer(for: sparkleApp()).notes == ReleaseNotes("<ul><li>New search</li></ul>", format: .html))

        reply("itunes.apple.com", #"{"resultCount":1,"results":[{"kind":"mac-software","version":"2.0","releaseNotes":"• Faster search\n• Fixed a crash"}]}"#)
        #expect(await checker.answer(for: storeApp).notes == ReleaseNotes("• Faster search\n• Fixed a crash", format: .plainText))

        let chat = InstalledApp(
            url: URL(filePath: "/Applications/Chat.app"), bundleIdentifier: "com.example.chat", name: "Chat",
            version: "1.0", updateFeed: .electron(URL(string: "https://updates.example.com/latest-mac.yml")!)
        )
        reply("updates.example.com", "version: 2.0\nreleaseNotes: Fixed a crash\nfiles:\n  - url: a.zip\n")
        #expect(await checker.answer(for: chat).notes == ReleaseNotes("Fixed a crash", format: .markdown))

        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"100\" sparkle:shortVersionString=\"1.0\" /><description>Old</description></item>"))
        #expect(await checker.answer(for: sparkleApp()).notes == nil, "nothing waits for an app that is up to date")
    }

    @Test func comparesTheLatestBuildVSCodesServiceOffersWithTheInstalledOne() async throws {
        let address = "https://update.code.visualstudio.com/api/update/darwin-arm64/stable/latest"
        let code = InstalledApp(
            url: URL(filePath: "/Applications/Visual Studio Code.app"), bundleIdentifier: "com.microsoft.VSCode",
            name: "Visual Studio Code", version: "1.143.1", updateFeed: .vsCode(try #require(URL(string: address)))
        )
        let offer = { (version: String) in
            #"{"url":"https://example.com/VSCode-darwin-arm64.zip","version":"2c33b50b16c472efe58357d1d2a8a5414bc23fbf","productVersion":"\#(version)"}"#
        }

        reply("update.code.visualstudio.com", offer("1.144.0"))
        #expect(await checker.status(for: code) == .updateAvailable(version: "1.144.0", source: .developer))
        #expect(CannedProtocol.addresses.withLock { $0.last } == address)
        for version in ["1.143.1", "1.143.0"] {
            reply("update.code.visualstudio.com", offer(version))
            #expect(await checker.status(for: code) == .upToDate, "\(version)")
        }
        for (status, body) in [(200, #"{"url":"https://example.com/VSCode-darwin-arm64.zip"}"#), (200, "<html></html>"), (204, "")] {
            reply("update.code.visualstudio.com", status: status, body)
            #expect(await checker.status(for: code) == .failed, "\(status) \(body)")
        }
    }

    @Test func asksTheCatalogOfMicrosoftAutoUpdateAboutTheBuildOfAnOfficeApp() async throws {
        let catalog = try #require(MicrosoftAutoUpdate.manifest(identifier: "com.microsoft.Excel", team: "UBF8T346G9"))
        let excel = { (build: String) in
            InstalledApp(
                url: URL(filePath: "/Applications/Microsoft Excel.app"), bundleIdentifier: "com.microsoft.Excel",
                name: "Microsoft Excel", version: "16.115", buildVersion: build, updateFeed: .microsoftAutoUpdate(catalog)
            )
        }
        let offers = """
            <plist version="1.0"><array><dict><key>Title</key><string>Microsoft Excel Update 16.115.3 (26112915)</string>
            <key>Update Version</key><string>16.115.26112915</string><key>app specific update filter</key><dict>
            <key>OfficeActivationLicense</key><array><string>Subscription</string></array></dict></dict>
            <dict><key>Update Version</key><string>16.114.26102720</string><key>app specific update filter</key><dict>
            <key>OfficeActivationLicense</key><array><string>2021-Consumer</string></array></dict></dict></array></plist>
            """

        reply("res.public.onecdn.static.microsoft", offers)
        #expect(await checker.status(for: excel("16.115.26110837")) == .updateAvailable(version: "16.115.3", source: .developer))
        #expect(CannedProtocol.addresses.withLock { $0.last } == catalog.absoluteString)
        reply("res.public.onecdn.static.microsoft", offers)
        #expect(await checker.status(for: excel("16.115.26112915")) == .upToDate)
        reply("res.public.onecdn.static.microsoft", offers)
        let answer = await checker.answer(for: excel("16.114.26102720"))
        #expect(answer.status == .unsupported)
        #expect(answer.failure == nil)
        #expect(checker.whyItCannotCheck(excel("16.114.26102720"), preference: .automatic, casks: []) == .dependsOnTheLicense)
    }

    @Test func anOfficeAppThatNamesNoBuildHasNothingToCompare() async throws {
        let catalog = try #require(MicrosoftAutoUpdate.manifest(identifier: "com.microsoft.Word", team: "UBF8T346G9"))
        let word = InstalledApp(
            url: URL(filePath: "/Applications/Microsoft Word.app"), bundleIdentifier: "com.microsoft.Word",
            name: "Microsoft Word", version: "16.115", updateFeed: .microsoftAutoUpdate(catalog)
        )

        #expect(await checker.status(for: word) == .unsupported)
        #expect(checker.whyItCannotCheck(word, preference: .automatic, casks: []) == .namesNoVersion)
    }

    @Test func anElectronReleaseTheAppWontOfferThisMacIsNoUpdate() async {
        let chat = InstalledApp(
            url: URL(filePath: "/Applications/Chat.app"), bundleIdentifier: "com.example.chat", name: "Chat",
            version: "1.0", updateFeed: .electron(URL(string: "https://updates.example.com/latest-mac.yml")!)
        )
        reply("updates.example.com", "version: 2.0.0\nminimumSystemVersion: 99.0.0\nfiles:\n  - url: a.zip\n")
        #expect(await checker.status(for: chat) == .upToDate)

        reply("updates.example.com", "version: 2.0.0\nminimumSystemVersion: 20.0.0\nfiles:\n  - url: a.zip\n")
        #expect(await checker.status(for: chat) == .updateAvailable(version: "2.0.0", source: .developer))
    }

    @Test func asksTheAppsOwnFeedForTheNotesOfAnUpdateHomebrewFound() async throws {
        let cask = HomebrewPackage(
            name: "editor", kind: .cask, installedVersion: "1.0", latestVersion: "2.0,200", isOutdated: true,
            appNames: ["Editor.app"]
        )
        reply("feed.example.com", appcast("<item><sparkle:version>300</sparkle:version><sparkle:shortVersionString>3.0</sparkle:shortVersionString><description>Too new</description></item><item><sparkle:version>200</sparkle:version><sparkle:shortVersionString>2.0</sparkle:shortVersionString><description>New search</description></item>"))
        let answer = await checker.answer(for: sparkleApp(), preference: .automatic, casks: [cask])

        #expect(answer.status.source == .homebrew)
        #expect(answer.notes == nil)
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty, "Homebrew's answer is found without asking anyone")
        let notes = try #require(ReleaseNotes("New search", format: .html))
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .found(notes))
        #expect(CannedProtocol.asked.withLock { $0 } == ["feed.example.com"])

        reply("feed.example.com", appcast("<item><sparkle:version>300</sparkle:version><sparkle:shortVersionString>3.0</sparkle:shortVersionString></item>"))
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .notGiven)

        reply("feed.example.com", status: 503, "")
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .unanswered)

        reply("feed.example.com", status: 404, "")
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .notGiven)
    }

    @Test func readsTheNotesPageAFeedLinksToAsSparkleDoes() async throws {
        func answer(linking page: String, _ body: Data, type: String) async -> UpdateAnswer {
            let item = "<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /><sparkle:releaseNotesLink>https://notes.example.com/\(page)</sparkle:releaseNotesLink></item>"
            CannedProtocol.replies.withLock {
                $0 = [
                    "feed.example.com": .init(body: Data(appcast(item).utf8)),
                    "notes.example.com": .init(body: body, headers: ["Content-Type": type]),
                ]
            }
            CannedProtocol.asked.withLock { $0 = [] }
            return await checker.answer(for: sparkleApp())
        }

        let html = await answer(linking: "2.0.html", Data("<h2>2.0</h2><ul><li>New search</li></ul>".utf8), type: "text/html")
        #expect(html.notes == nil)
        #expect(html.notesPage == URL(string: "https://notes.example.com/2.0.html"))
        let page = try #require(ReleaseNotes("<h2>2.0</h2><ul><li>New search</li></ul>", format: .html))
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: html) == .found(page))
        #expect(CannedProtocol.asked.withLock { $0 } == ["feed.example.com", "notes.example.com"])

        let markdown = await answer(linking: "2.0.md", Data("## 2.0\n- New search".utf8), type: "text/plain")
        let markdownNotes = try #require(ReleaseNotes("## 2.0\n- New search", format: .markdown))
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: markdown) == .found(markdownNotes))

        let text = await answer(linking: "notes", Data("New search".utf8), type: "text/plain")
        let textNotes = try #require(ReleaseNotes("New search", format: .plainText))
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: text) == .found(textNotes))

        let latin = await answer(linking: "2.0.html", "<p>Café</p>".data(using: .isoLatin1)!, type: "text/html; charset=iso-8859-1")
        let latinNotes = try #require(ReleaseNotes("<p>Café</p>", format: .html))
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: latin) == .found(latinNotes))
    }

    @Test func leadsToThePageOfNotesItCannotShow() async throws {
        let page = try #require(URL(string: "https://notes.example.com/2.0"))
        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /><sparkle:releaseNotesLink>\(page.absoluteString)</sparkle:releaseNotesLink></item>"))
        let answer = await checker.answer(for: sparkleApp())
        let styles = String(repeating: "p{color:#111;margin:0}", count: 1_000)

        reply("notes.example.com", "<html><head><style>\(styles)</style></head><body><p>New search</p></body></html>")
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .onPage(page))

        reply("notes.example.com", " \n")
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .notGiven, "the page is empty")
    }

    @Test func takesANotesPageTheServerRefusesForNoNotes() async {
        let item = "<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /><sparkle:releaseNotesLink>https://notes.example.com/2.0.html</sparkle:releaseNotesLink></item>"
        reply("feed.example.com", appcast(item))
        let answer = await checker.answer(for: sparkleApp())

        for status in [403, 404, 410] {
            reply("notes.example.com", status: status, "")
            #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .notGiven, "\(status)")
        }
        reply("notes.example.com", status: 503, "")
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: answer) == .unanswered)
    }

    @Test func readsANotesPagesFormatInSparklesOrder() {
        let page = URL(string: "https://notes.example.com/2.0")!

        #expect(UpdateChecker.format(ofNotesAt: page.appendingPathExtension("md"), type: "text/plain") == .markdown)
        #expect(UpdateChecker.format(ofNotesAt: page, type: "text/x-markdown") == .markdown)
        #expect(UpdateChecker.format(ofNotesAt: page.appendingPathExtension("txt"), type: "text/html") == .plainText)
        #expect(UpdateChecker.format(ofNotesAt: page, type: "Text/Plain") == .plainText)
        #expect(UpdateChecker.format(ofNotesAt: page, type: nil) == .html)
    }

    @Test func asksForNoNotesWhereNoAddressOfTheAppGivesThem() async {
        reply("feed.example.com", appcast("<item><enclosure url=\"https://feed.example.com/a.zip\" sparkle:version=\"200\" sparkle:shortVersionString=\"2.0\" /><link>https://feed.example.com/product</link></item>"))
        let product = await checker.answer(for: sparkleApp())
        #expect(product.status.releaseNotes == URL(string: "https://feed.example.com/product"), "the product page stays the link")
        #expect(product.notesPage == nil)
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: product) == .notGiven)
        #expect(CannedProtocol.asked.withLock { $0 } == ["feed.example.com"], "only the check itself")

        reply("example.com", "<p>A product page</p>")
        let named = InstalledApp(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "com.example.app", name: "Example", version: "1.0")
        let homepage = UpdateAnswer(status: .updateAvailable(version: "2.0", source: .homebrew, releaseNotes: URL(string: "https://example.com")))
        #expect(await checker.releaseNotes(for: named, answer: homepage) == .notGiven)
        let store = UpdateAnswer(status: .updateAvailable(version: "2.0", source: .appStore, releaseNotes: URL(string: "https://example.com/app")))
        #expect(await checker.releaseNotes(for: storeApp, answer: store) == .notGiven)
        #expect(await checker.releaseNotes(for: sparkleApp(), answer: UpdateAnswer(status: .upToDate)) == .notGiven)
        #expect(CannedProtocol.asked.withLock { $0 }.isEmpty)
    }
}
