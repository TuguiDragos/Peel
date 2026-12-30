import Foundation
import Observation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

private nonisolated final class AppcastProtocol: URLProtocol, @unchecked Sendable {
    static let body = Mutex(Data())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body.withLock { $0 })
        client?.urlProtocolDidFinishLoading(self)
    }
}

private nonisolated final class HeldProtocol: URLProtocol, @unchecked Sendable {
    static let body = Mutex(Data())
    static let arrived = Mutex<AsyncStream<Void>.Continuation?>(nil)
    static let gate = DispatchSemaphore(value: 0)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        _ = Self.arrived.withLock { $0?.yield() }
        _ = Self.gate.wait(timeout: .now() + 10)
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body.withLock { $0 })
        client?.urlProtocolDidFinishLoading(self)
    }
}

private nonisolated final class SometimesOfflineProtocol: URLProtocol, @unchecked Sendable {
    static let isOffline = Mutex(false)
    static let body = Mutex(Data())

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard !Self.isOffline.withLock({ $0 }), let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body.withLock { $0 })
        client?.urlProtocolDidFinishLoading(self)
    }
}

private nonisolated final class NotesProtocol: URLProtocol, @unchecked Sendable {
    /// What the notes page answers, or nil to hold it until it is stopped.
    static let notesStatus = Mutex<Int?>(503)
    static let asked = Mutex<[String]>([])
    static let arrived = Mutex<AsyncStream<Void>.Continuation?>(nil)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        Self.asked.withLock { $0.append(host) }
        let isFeed = host == "feed.example.com"
        if !isFeed { _ = Self.arrived.withLock { $0?.yield() } }
        guard let status = isFeed ? 200 : Self.notesStatus.withLock({ $0 }),
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if isFeed {
            client?.urlProtocol(self, didLoad: Data(#"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" /><sparkle:releaseNotesLink>https://notes.example.com/1.1.html</sparkle:releaseNotesLink></item></channel></rss>"#.utf8))
        }
        client?.urlProtocolDidFinishLoading(self)
    }
}

private nonisolated final class TwoFeedsProtocol: URLProtocol, @unchecked Sendable {
    static let arrived = Mutex<AsyncStream<Void>.Continuation?>(nil)
    /// A request to the held feed, with the thread it started on, where its answer has to be given.
    private struct Held: @unchecked Sendable {
        let load: TwoFeedsProtocol
        let thread: Thread
    }

    private static let held = Mutex<[Held]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard request.url?.host() == "held.example.com" else { return answer() }
        let request = Held(load: self, thread: .current)
        Self.held.withLock { $0.append(request) }
        _ = Self.arrived.withLock { $0?.yield() }
    }

    static func answerHeld() {
        let loads = held.withLock { loads in
            defer { loads = [] }
            return loads
        }
        for request in loads {
            request.load.perform(#selector(answer), on: request.thread, with: nil, waitUntilDone: false)
        }
    }

    @objc private func answer() {
        guard let url = request.url, let host = url.host(),
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        let (build, version) = host == "held.example.com" ? ("100", "1.0") : ("101", "1.1")
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
            <enclosure url="https://\(host)/u.zip" sparkle:version="\(build)" \
            sparkle:shortVersionString="\(version)" /></item></channel></rss>
            """.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

/// Answers turns.example.com with the versions in `versions`, one request after another, and holds held.example.com
/// until `answerHeld()`, which answers it with the version the made-up apps have.
private nonisolated final class TurnsProtocol: URLProtocol, @unchecked Sendable {
    static let versions = Mutex<[String]>([])
    private struct Held: @unchecked Sendable {
        let load: TurnsProtocol
        let thread: Thread
    }

    private static let held = Mutex<[Held]>([])

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard request.url?.host() == "held.example.com" else {
            return answer(version: Self.versions.withLock { $0.isEmpty ? "1.0" : $0.removeFirst() })
        }
        let request = Held(load: self, thread: .current)
        Self.held.withLock { $0.append(request) }
    }

    static func answerHeld() {
        let loads = held.withLock { loads in
            defer { loads = [] }
            return loads
        }
        for request in loads {
            request.load.perform(#selector(answerAsTheAppIs), on: request.thread, with: nil, waitUntilDone: false)
        }
    }

    @objc private func answerAsTheAppIs() {
        answer(version: "1.0")
    }

    private func answer(version: String) {
        guard let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)
        else { return }
        let build = version == "1.0" ? "100" : "101"
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
            <enclosure url="https://example.com/u.zip" sparkle:version="\(build)" \
            sparkle:shortVersionString="\(version)" /></item></channel></rss>
            """.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private nonisolated final class TestClock: Sendable {
    private let moment: Mutex<Date>

    init(_ moment: Date) {
        self.moment = Mutex(moment)
    }

    func now() -> Date {
        moment.withLock { $0 }
    }

    func set(_ moment: Date) {
        self.moment.withLock { $0 = moment }
    }
}

@Suite(.serialized) struct AppLibraryTests {
    @Test func aRoundRemembersItsAnswerInTheStoresItWasGiven() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = folder.appending(path: "Updated.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
        )
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.example.updated", "CFBundleName": "Updated", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": "100",
            "SUFeedURL": "https://feed.example.com/appcast.xml",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let defaults = made.defaults
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AppcastProtocol.self]
        AppcastProtocol.body.withLock {
            $0 = Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
            <enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" />\
            </item></channel></rss>
            """.utf8)
        }
        let notes = ReleaseNotesStore(url: folder.appending(path: "release-notes.json"))
        let standardBefore = UserDefaults.standard.data(forKey: SettingsKey.updateMemory)
        let library = AppLibrary(
            defaults: defaults,
            updateChecker: UpdateChecker(session: URLSession(configuration: configuration)),
            releaseNotesStore: notes,
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.updated" })
        await library.checkForUpdates([app], force: true)

        #expect(library.hasUpdate(app))
        #expect(library.shownUpdateStatus(of: app)?.version == "1.1")
        let remembered = try #require(defaults.data(forKey: SettingsKey.updateMemory))
        #expect(String(decoding: remembered, as: UTF8.self).contains("org.example.updated"))
        #expect(FileManager.default.fileExists(atPath: notes.url.path(percentEncoded: false)))
        #expect(UserDefaults.standard.data(forKey: SettingsKey.updateMemory) == standardBefore)
    }

    private func soldApp(in folder: URL) throws -> URL {
        let bundle = folder.appending(path: "Sold.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: bundle.appending(path: "Contents/_MASReceipt"), withIntermediateDirectories: true
        )
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.example.sold", "CFBundleName": "Sold", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0", "CFBundleVersion": "100",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        try Data().write(to: bundle.appending(path: "Contents/_MASReceipt/receipt"))
        return bundle
    }

    private func library(
        with defaults: UserDefaults,
        notesIn folder: URL,
        clock: TestClock? = nil,
        answeredBy answering: URLProtocol.Type = AppcastProtocol.self,
        writingAnswersEvery every: Duration = .milliseconds(500),
        listingAppsIn listed: URL? = nil,
        systemExtensions: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS
    ) -> AppLibrary {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [answering]
        let session = URLSession(configuration: configuration)
        return AppLibrary(
            defaults: defaults,
            updateChecker: clock.map { clock in UpdateChecker(session: session, clock: { clock.now() }) }
                ?? UpdateChecker(session: session),
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: appFolders(listing: listed, in: folder),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")),
            systemExtensions: systemExtensions,
            answersWrittenEvery: every
        )
    }

    /// The app folders a library reads, in `folder`, holding `listed` as a folder chosen in Settings.
    private func appFolders(listing listed: URL?, in folder: URL) -> AppFolders {
        let folders = AppFolders(url: folder.appending(path: "app-folders.json"))
        if let listed { folders.add([listed]) }
        return folders
    }

    private let homebrewChecked = Date(timeIntervalSince1970: 1_792_315_250)

    private func caskApp(_ name: String, in folder: URL, feed: String? = nil) throws -> URL {
        let bundle = folder.appending(path: "\(name).app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
        )
        var info: [String: Any] = [
            "CFBundleIdentifier": "org.example.\(name.lowercased())", "CFBundleName": name,
            "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "100",
        ]
        info["SUFeedURL"] = feed
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        return bundle
    }

    /// An app no page of Peel moves while macOS has `filter`, the system extension it carries.
    private func filteredApp(in folder: URL) throws -> URL {
        let bundle = try caskApp("Filtered", in: folder)
        let filter = bundle.appending(path: "Contents/Library/SystemExtensions/\(Self.filter.identifier).systemextension")
        try FileManager.default.createDirectory(
            at: filter.appending(path: "Contents"), withIntermediateDirectories: true
        )
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": Self.filter.identifier, "CFBundleName": Self.filter.name],
            format: .xml, options: 0
        ).write(to: filter.appending(path: "Contents/Info.plist"))
        return bundle
    }

    private nonisolated static let filter = AppExtension(
        identifier: "org.example.filter", name: "Example Filter", kind: .systemExtension, point: nil, owner: nil,
        url: nil, election: .on, teamIdentifier: nil, reportedState: nil, category: nil
    )

    private func cask(_ name: String, latest: String = "1.0", checked: Date?) -> HomebrewPackage {
        HomebrewPackage(
            name: name.lowercased(), kind: .cask, installedVersion: "1.0", latestVersion: latest,
            isOutdated: latest != "1.0", appNames: ["\(name).app"]
        ).noting(lastUpdateCheck: checked)
    }

    private func listing(_ version: String) -> Data {
        Data(#"{"resultCount":1,"results":[{"kind":"mac-software","version":"\#(version)"}]}"#.utf8)
    }

    @Test func aRequestMadeBeforeTheFirstReadingWaitsForTheOtherApps() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )

        #expect(await library.revealRequested([bundle]))

        #expect(library.hasLoaded)
        #expect(library.apps(library.shown).map(\.bundleIdentifier) == ["org.example.sold"])
    }

    @Test(.microsoftAutoUpdateOnThisMac) func everyReadingOfTheAppsSaysWhereMicrosoftAutoUpdateIs() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let reader = library(with: made.defaults, notesIn: folder)
        let known = try #require(AppInspector.applicationURL(forBundleIdentifier: "com.microsoft.autoupdate2"))

        await reader.load()
        #expect(reader.microsoftAutoUpdate == known)
        await reader.refresh()
        #expect(reader.microsoftAutoUpdate == known)
    }

    @Test func aReadingAskedForBeforeTheFirstOneIsTheFirstOne() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let listed = folder.appending(path: "Listed", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: listed, withIntermediateDirectories: true)
        _ = try caskApp("Remembered", in: listed)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let reader = library(with: made.defaults, notesIn: folder, listingAppsIn: listed)
        await reader.load()
        let app = try #require(reader.apps.first { $0.bundleIdentifier == "org.example.remembered" })
        let found = UpdateStatus.updateAvailable(version: "2.0", source: .developer)
        var memory = UpdateMemories()
        memory.keep(
            UpdateMemory(status: found, schedule: .next(after: found, following: nil), checked: .now, describing: app),
            for: app
        )
        let remembered = try #require(memory.data)
        made.defaults.set(remembered, forKey: SettingsKey.updateMemory)
        let fresh = library(with: made.defaults, notesIn: folder, listingAppsIn: listed)

        await fresh.refresh()

        #expect(fresh.hasLoaded, "the reading did not put back what earlier runs learned")
        #expect(fresh.hasUpdate(app))
        #expect(fresh.followedRevision == fresh.revision, "the work that follows the list would run a second time")
    }

    @Test func aFirstReadingThatWasStoppedStartsOver() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let listed = folder.appending(path: "Listed", directoryHint: .isDirectory)
        _ = try caskApp("Kept", in: listed)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, listingAppsIn: listed)
        let loading = Task { await library.load() }
        try await until("the first reading runs") { library.scanRun.isRunning }

        library.stop()
        await loading.value

        #expect(library.hasLoaded)
        #expect(library.apps.contains { $0.bundleIdentifier == "org.example.kept" }, "no app was read")
    }

    @Test func anUpgradeThatShowsInTheVersionLeavesNothingMoreToSay() {
        let app = { (version: String?, running: String?) in
            InstalledApp(
                url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example",
                version: version, runningVersion: running
            )
        }
        let said = { (before: InstalledApp, after: InstalledApp, ending: HomebrewLibrary.CommandResult.Ending) in
            AppLibrary.Upgrade(of: before, to: after, ending: ending)?.ending
        }

        #expect(said(app("5.0", nil), app("5.1", nil), .finished) == nil)
        #expect(said(app("5.0", nil), app("5.0", nil), .finished) == .finished)
        #expect(said(app("5.0", nil), app(nil, nil), .finished) == .finished)
        #expect(said(app("5.0", "5.2"), app("5.1", "5.2"), .finished) == .finished)
        #expect(said(app("5.0", nil), app("5.1", nil), .failed) == .failed)
        #expect(said(app("5.0", nil), app("5.1", nil), .stopped) == .stopped)
    }

    @Test func remembersTheSortItWasLeftOn() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        func library() -> AppLibrary {
            AppLibrary(
                defaults: made.defaults,
                releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
                appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
                appMemory: AppMemory(url: folder.appending(path: "apps.json"))
            )
        }

        #expect(library().sort == .name)
        library().sort = .dateAdded
        #expect(library().sort == .dateAdded)
        made.defaults.set("byColor", forKey: SettingsKey.applicationsSort)
        #expect(library().sort == .name, "a value no version wrote")
    }

    @Test func knowsAnAppItListedBeforeByItsIdentifier() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let listed = try caskApp("Listed", in: folder)
        let never = try caskApp("Never", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let memory = AppMemory(url: folder.appending(path: "apps.json"))
        await memory.remember([try #require(AppInspector.inspect(listed))])
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: memory
        )

        #expect(await library.hasListed(listed))
        #expect(await !library.hasListed(never))
    }

    @Test func anAppNoPageMovesStaysOutOfTheBatch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try filteredApp(in: folder)
        _ = try caskApp("Plain", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(
            with: made.defaults, notesIn: folder, listingAppsIn: folder, systemExtensions: { [Self.filter] }
        )
        await library.load()
        let filteredApp = try #require(library.apps.first { $0.bundleIdentifier == "org.example.filtered" })
        let plainApp = try #require(library.apps.first { $0.bundleIdentifier == "org.example.plain" })
        library.picked = [filteredApp.id, plainApp.id]

        #expect(library.whoRemoves.isEmpty)

        await library.readWhoRemoves()

        #expect(library.neverMoved.contains(filteredApp.id))
        #expect(!library.neverMoved.contains(plainApp.id))
        #expect(library.picked == [plainApp.id])
        #expect(library.whoRemoves[plainApp.id] == .itsPage)
        #expect(library.removedElsewhere(filteredApp) == library.whoRemoves[filteredApp.id]?.removedElsewhere)
        #expect(library.removedElsewhere(filteredApp) != nil)
    }

    @Test func neverMovesWhatMacOSKeepsNorWhatIsRemovedElsewhere() {
        func app(_ name: String, isSystemProtected: Bool = false) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: "org.example.\(name.lowercased())", name: name, isSystemProtected: isSystemProtected
            )
        }
        let (kept, left, plain) = (app("Kept", isSystemProtected: true), app("Left"), app("Plain"))
        let answers: [InstalledApp.ID: WhoRemoves] = [
            kept.id: .itsPage, left.id: .elsewhere(.byRemovePeel), plain.id: .itsPage,
        ]

        #expect(AppLibrary.neverMoved([kept, left, plain], answers) == [kept.id, left.id])
    }

    @Test func oneAppAskedForIsTheChosenRowAndSeveralAreTheBatch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundles = try ["First", "Second", "Third"].map { try caskApp($0, in: folder) }
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        let names = { (ids: Set<InstalledApp.ID>) in library.apps(ids).map(\.name) }

        #expect(await library.reveal([bundles[0], bundles[1]]))
        #expect(library.selection == nil && names(library.picked) == ["First", "Second"])

        #expect(await library.reveal([bundles[2]]))
        #expect(names(library.shown) == ["Third"] && names(library.picked) == ["First", "Second"])

        #expect(await library.reveal([bundles[1], bundles[2]]))
        #expect(library.selection == nil && names(library.picked) == ["Second", "Third"])
    }

    @Test func anAppNoPageMovesAskedForWithOthersIsOnlyShownOnTheirPage() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let filtered = try filteredApp(in: folder)
        let plain = try caskApp("Plain", in: folder)
        let kept = URL(filePath: "/System/Applications/Calculator.app", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, systemExtensions: { [Self.filter] })
        let names = { (ids: Set<InstalledApp.ID>) in library.apps(ids).map(\.name) }

        #expect(await library.reveal([filtered, plain]))
        #expect(library.selection == nil && names(library.picked) == ["Plain"])
        #expect(names(library.shown) == ["Filtered", "Plain"])

        library.picked = []
        #expect(library.shown.isEmpty, "it was listed only beside the apps asked for with it")

        #expect(await library.reveal([filtered, kept]))
        #expect(library.selection == nil && library.picked.isEmpty)
        #expect(library.shown.count == 2, "none of these can go, and their page says why for each")

        library.selection = library.apps(library.shown).first?.id
        library.selection = nil
        #expect(library.shown.isEmpty, "their page is answered once another row is chosen")
    }

    @Test func anAppThatCanGoByNowLeavesThePageOfTheBatch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let filtered = try filteredApp(in: folder)
        let plain = try caskApp("Plain", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let installed = Mutex([Self.filter])
        let library = library(
            with: made.defaults, notesIn: folder, systemExtensions: { installed.withLock { $0 } }
        )
        #expect(await library.reveal([filtered, plain]))

        await library.readWhoRemoves()
        library.selection = library.picked.first
        library.selection = nil
        #expect(library.shown.count == 2, "it stays with the batch, whatever row is chosen meanwhile")

        installed.withLock { $0 = [] }
        await library.readWhoRemoves()
        #expect(library.shown == library.picked && library.picked.count == 1)
    }

    @Test(.untilItIsAHang, arguments: [true, false])
    func aRequestThatEndsLateGivesWayToANewerOneShown(newerIsRead: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundles = try ["First", "Second", "Third"].map { try caskApp($0, in: folder) }
        let gone = folder.appending(path: "Gone.app", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let answers = HeldFirstAnswer(installed: [])
        let library = library(with: made.defaults, notesIn: folder, systemExtensions: { await answers.answer() })

        async let older = library.reveal([bundles[0], bundles[1]])
        await answers.untilTheFirstIsHeld()
        #expect(await library.reveal([newerIsRead ? bundles[2] : gone]) == newerIsRead)
        await answers.letTheFirstGo()

        #expect(await older)
        #expect(library.apps(library.shown).map(\.name) == (newerIsRead ? ["Third"] : ["First", "Second"]))
    }

    @Test func theNewestQuestionAboutAppsNoPageMovesAnswers() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try filteredApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let answers = HeldFirstAnswer(installed: [Self.filter])
        let library = library(
            with: made.defaults, notesIn: folder, listingAppsIn: folder, systemExtensions: { await answers.answer() }
        )
        await library.load()
        let filteredApp = try #require(library.apps.first { $0.bundleIdentifier == "org.example.filtered" })

        async let older: Void = library.readWhoRemoves()
        await answers.untilTheFirstIsHeld()
        await library.readWhoRemoves()
        await answers.letTheFirstGo()
        await older

        #expect(!library.neverMoved.contains(filteredApp.id))
    }

    @Test func anAppAskedForUnderAnotherSpellingOfItsPathIsListedOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let appFolders = AppFolders(url: folder.appending(path: "app-folders.json"))
        appFolders.add([folder])
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: appFolders,
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        let spelledOtherwise = URL(
            filePath: bundle.path(percentEncoded: false).uppercased().replacing("/SOLD.APP/", with: "/Sold.app")
        )

        #expect(await library.revealRequested([spelledOtherwise]))

        #expect(library.apps.filter { $0.bundleIdentifier == "org.example.sold" }.count == 1)
    }

    @Test func aReadingOfTheAppsWaitsWhileARemovalOfAppsRuns() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        // A removal of apps starts from a list already read, so the reading it meets is not the first one.
        await library.load()
        let started = Mutex(false)
        var reading: Task<Void, Never>?

        await library.whileRemovingApps {
            reading = Task { @MainActor in
                started.withLock { $0 = true }
                await library.refresh()
            }
            // The reading runs on the main actor until it first waits, so once it has started it stands there.
            try? await until("the reading starts") { started.withLock { $0 } }
            #expect(!library.scanRun.isRunning, "a reading took the moving apps off the list, and their page with them")
        }
        await reading?.value

        #expect(library.removalsOfApps == 0)
    }

    private func openPage(
        in folder: URL, defaults: UserDefaults
    ) async throws -> (library: AppLibrary, app: InstalledApp) {
        let chosen = folder.appending(path: "Chosen", directoryHint: .isDirectory)
        _ = try caskApp("Tool", in: chosen)
        let library = library(with: defaults, notesIn: folder, listingAppsIn: chosen)
        await library.load()
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.selection = app.id
        return (library, app)
    }

    private func replaceVersion(of bundle: URL, with version: String) throws {
        let info = bundle.appending(path: "Contents/Info.plist")
        try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
        let facts = [
            "CFBundleIdentifier": "org.example.tool", "CFBundleName": "Tool", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": version, "CFBundleVersion": version,
        ]
        try PropertyListSerialization.data(fromPropertyList: facts, format: .xml, options: 0).write(to: info)
    }

    @Test func theAppOfAnUpgradeKeepsItsPageWhileItsPlaceIsEmpty() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let (library, app) = try await openPage(in: folder, defaults: made.defaults)

        await library.whileHomebrewUpgrades([app.id]) {
            try? FileManager.default.removeItem(at: app.url)
            let foundAChange = await library.refresh()
            #expect(!foundAChange && library.selection == app.id, "its page closed in the middle of the upgrade")
            #expect(throws: Never.self) { try replaceVersion(of: app.url, with: "2.0") }
        }

        #expect(library.apps.first { $0.id == app.id }?.version == "2.0")
        #expect(library.selection == app.id)
    }

    @Test func anAppShownFromElsewhereKeepsItsPageThroughItsUpgradeToo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let bundle = try caskApp("Tool", in: folder)
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })

        await library.whileHomebrewUpgrades([app.id]) {
            try? FileManager.default.removeItem(at: bundle)
            await library.refresh()
            #expect(library.selection == app.id)
            #expect(throws: Never.self) { try replaceVersion(of: bundle, with: "2.0") }
        }

        #expect(library.selection == app.id)
    }

    @Test func anAppAnUpgradeLeftNowhereLeavesTheListAsTheUpgradeEnds() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let (library, app) = try await openPage(in: folder, defaults: made.defaults)

        await library.whileHomebrewUpgrades([app.id]) {
            try? FileManager.default.removeItem(at: app.url)
            await library.refresh()
            #expect(library.apps.contains { $0.id == app.id }, "Homebrew may still bring it back")
        }

        #expect(!library.apps.contains { $0.id == app.id })
        #expect(library.selection == nil)
    }

    @Test(.untilItIsAHang) func aReadingBegunWhileItsPlaceWasEmptyClosesNoPageOnceTheUpgradeEnded() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Tool.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.tool", name: "Tool", version: "1.0"
        )
        let gate = MadeUpPages.Gate()
        let readings = Mutex(0)
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")),
            scanning: { _, _ in
                let number = readings.withLock { $0 += 1; return $0 }
                guard number == 2 else { return AppScan(apps: [app]) }
                await gate.pass()
                return AppScan(apps: [])
            }
        )
        await library.load()
        library.selection = app.id
        var reading: Task<Bool, Never>?

        await library.whileHomebrewUpgrades([app.id]) {
            reading = Task { await library.refresh() }
            try? await until("the reading starts") { readings.withLock { $0 } == 2 }
        }
        gate.open()
        _ = await reading?.value

        #expect(library.apps.map(\.id) == [app.id])
        #expect(library.selection == app.id)
    }

    @Test func anAppShownFromElsewhereLeavesTheListOnceItIsGone() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        func isListed() -> Bool { library.apps.contains { $0.bundleIdentifier == "org.example.sold" } }

        #expect(await library.reveal([bundle]))
        await library.refresh()
        #expect(isListed())
        try FileManager.default.removeItem(at: bundle)
        await library.refresh()

        #expect(!isListed())
    }

    @Test(.holdsTheIconCache) func anAppShownFromElsewhereHasItsIconBeforeItsPageShows() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        #expect(await library.reveal([bundle]))

        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.sold" })
        #expect(IconCache.icon(for: app.url) !== IconCache.anyApp, "its page shows any app's icon first")
    }

    @Test func saysWhenAnAppSomethingAskedForCanNotBeShown() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        let gone = folder.appending(path: "Gone.app", directoryHint: .isDirectory)

        await library.reveal([bundle])
        #expect(library.couldNotShow == nil)
        #expect(library.selection != nil)

        await library.reveal([gone])
        #expect(library.couldNotShow == CouldNotShow(url: gone, reason: .gone))
        #expect(library.selection != nil)

        let broken = folder.appending(path: "Broken.app/Contents", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        library.couldNotShow = nil
        #expect(await library.reveal([bundle, broken.deletingLastPathComponent()]))
        #expect(library.couldNotShow == CouldNotShow(url: broken.deletingLastPathComponent(), reason: .noInfo))
    }

    /// A request naming a link opens the app it leads to, never a page of the link, which would select the app's own
    /// files while only the link moved; and a file named like an app is no app.
    @Test func aRequestForALinkOpensTheAppItLeadsTo() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder.appending(path: "Elsewhere"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = folder.appending(path: "Sold.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bundle)
        let plain = folder.appending(path: "Plain.app", directoryHint: .isDirectory)
        try Data("not an app".utf8).write(to: plain)
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        #expect(await library.reveal([URL(filePath: link.path(percentEncoded: false), directoryHint: .isDirectory)]))
        let shown = try #require(library.apps(library.shown).first)
        #expect(shown.url.deletingLastPathComponent().lastPathComponent == "Elsewhere")
        #expect(await !library.reveal([plain]))
        #expect(library.couldNotShow == CouldNotShow(url: plain, reason: .notAnApp))
    }

    @Test func aRequestThroughALinkAndTheFolderAboveItOpensTheAppTheDiskFinds() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try soldApp(in: folder.appending(path: "Real"))
        _ = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let inner = folder.appending(path: "Real/Inner", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: folder.appending(path: "Link"), withDestinationURL: inner)
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        let throughTheLink = folder.appending(path: "Link").path(percentEncoded: false) + "/../Sold.app"

        #expect(await library.reveal([URL(filePath: throughTheLink, directoryHint: .isDirectory)]))
        let shown = try #require(library.apps(library.shown).first)
        #expect(shown.url.deletingLastPathComponent().lastPathComponent == "Real")
    }

    @Test func anOlderAppStoreAnswerLeavesTheUpdateItFound() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.sold" })
        AppcastProtocol.body.withLock { $0 = listing("1.2") }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.2")

        AppcastProtocol.body.withLock { $0 = listing("1.1") }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.2")
    }

    @Test func checkingEveryAppAgainAsksAnAppThatIsNotDue() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.sold" })
        AppcastProtocol.body.withLock { $0 = listing("1.0") }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        AppcastProtocol.body.withLock { $0 = listing("1.1") }
        await library.checkForUpdates([app])
        #expect(library.shownUpdateStatus(of: app) == .upToDate, "not due yet")
        library.checkEveryAppAgain()
        library.checkEveryAppAgain()
        await library.recheck?.value
        #expect(library.shownUpdateStatus(of: app)?.version == "1.1")
    }

    @Test func aCheckPeelStoppedDuringWaitsAsOneThatFailed() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(["org.example.sold"], forKey: SettingsKey.updatesBeingChecked)
        let library = library(with: made.defaults, notesIn: folder, listingAppsIn: folder)

        await library.load()
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.sold" })
        AppcastProtocol.body.withLock { $0 = listing("1.1") }
        await library.checkForUpdates([app])
        #expect(library.shownUpdateStatus(of: app) == .failed, "the check that stopped Peel was made again at once")
        #expect(made.defaults.stringArray(forKey: SettingsKey.updatesBeingChecked)?.isEmpty != false)

        await library.checkForUpdates([app])
        #expect(library.shownUpdateStatus(of: app) == .failed, "asked again before the wait after a failure")
    }

    @Test func aStoppedRoundNotesOnlyWhatItAskedAndKeepsWhatAStopOfPeelCutShort() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundles = try (1...8).map { try caskApp("Fed\($0)", in: folder, feed: "https://feed.example.com/\($0).xml") }
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(["org.example.fed8"], forKey: SettingsKey.updatesBeingChecked)
        HeldProtocol.body.withLock {
            $0 = Data(#"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><enclosure url="https://feed.example.com/u.zip" sparkle:version="100" sparkle:shortVersionString="1.0" /></item></channel></rss>"#.utf8)
        }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        HeldProtocol.arrived.withLock { $0 = arrival }
        defer { HeldProtocol.arrived.withLock { $0 = nil } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: HeldProtocol.self)

        #expect(await library.reveal(bundles))
        let apps = library.apps.filter { $0.bundleIdentifier?.hasPrefix("org.example.fed") == true }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        #expect(apps.count == 8)
        let round = Task { await library.checkForUpdates(apps, force: true) }
        for await _ in arrivals { break }
        round.cancel()
        (0..<6).forEach { _ in HeldProtocol.gate.signal() }
        await round.value
        Self.takeBackTheGatesLeftOpen()

        #expect(made.defaults.stringArray(forKey: SettingsKey.updatesBeingChecked) == ["org.example.fed8"])
        let last = try #require(apps.last)
        HeldProtocol.gate.signal()
        await library.checkForUpdates([last], force: true)
        Self.takeBackTheGatesLeftOpen()
        #expect(library.shownUpdateStatus(of: last) == .failed, "asked at once, its mark lost with the stopped round")
        #expect(made.defaults.stringArray(forKey: SettingsKey.updatesBeingChecked) == nil)
    }

    /// Signals no held request took stay for the next test, which would find its request let through.
    private static func takeBackTheGatesLeftOpen() {
        while HeldProtocol.gate.wait(timeout: .now()) == .success {}
    }

    @Test func stoppingTheRoundOfEveryAppEndsIt() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        library.checkEveryAppAgain()
        #expect(library.isCheckingEveryApp)
        #expect(library.isRunning, "Rescan's Stop would not be offered")
        let round = library.recheck
        library.stop()

        #expect(!library.isRunning)
        #expect(!library.isCheckingEveryApp)
        #expect(round?.isCancelled == true)
        await round?.value
        #expect(!library.isCheckingEveryApp)
    }

    @Test func theListFilteredBySourceFollowsTheAppsHomebrewInstalled() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([bundle]))
        library.sources = [.homebrew]
        #expect(library.visibleApps(matching: "").isEmpty)

        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)

        #expect(library.visibleApps(matching: "").rest.map(\.bundleIdentifier) == ["org.example.tool"])
    }

    @Test func knowsHomebrewsAppsOnlyOnceAReadingKnowsThemAll() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        #expect(!library.hasMatchedHomebrew)
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: false)
        #expect(!library.hasMatchedHomebrew, "a reading that couldn't say of every app whether Homebrew installed it")
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.hasMatchedHomebrew)
        #expect(!library.knowsHomebrewsApps, "the apps themselves aren't read yet")
    }

    @Test func showsWhatHomebrewSaysOfAnAppWithNoFeedAsSoonAsHomebrewIsRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        library.loadHomebrewCasks([cask("Tool", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")

        clock.set(homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .unsupported)
    }

    @Test func showsWhatHomebrewsCatalogSaysOfAnAppItDidNotInstallAsSoonAsHomebrewIsRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))
        let checked = homebrewChecked
        let listed = { (latest: String) in
            HomebrewPackage(
                name: "tool", kind: .cask, latestVersion: latest, appNames: ["Tool.app"],
                quitIdentifiers: ["org.example.tool"]
            ).noting(lastUpdateCheck: checked)
        }

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.loadHomebrewCasks([listed("2.0")], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")
        #expect(library.cask(for: app) == nil, "Homebrew didn't install it, so it can't upgrade it")

        library.loadHomebrewCasks([listed("1.0")], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)
    }

    @Test func anUpdateHomebrewLearnsOfReplacesTheUpToDateItGaveBefore() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        library.loadHomebrewCasks([cask("Tool", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")
    }

    @Test func aRoundTakesBackHomebrewsUpToDateOnceItsCheckIsADayOld() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        clock.set(homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        await library.checkForUpdates([app])
        #expect(library.shownUpdateStatus(of: app) == .unsupported, "not due, yet Homebrew can no longer tell")
    }

    @Test func homebrewsUpToDateInPlaceOfAFailedFeedEndsADayAfterHomebrewsCheck() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = Data() }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)
        let saved = try #require(made.defaults.data(forKey: SettingsKey.updateMemory))
        let memory = try #require(UpdateMemories(data: saved))
        #expect(memory.entry(for: app)?.schedule.isRetrying == true, "the feed failed")

        clock.set(homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .failed)
        #expect(library.updateFailures[app.id]?.cause == .unreadable(type: nil))
    }

    @Test func aFailedCheckKeepsWhyAcrossALaunch() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = Data("<html>".utf8) }
        let why = UpdateFailure(asked: .server("feed.example.com"), cause: .unreadable(type: nil))
        let earlier = library(with: made.defaults, notesIn: folder)
        #expect(await earlier.reveal([bundle]))
        let app = try #require(earlier.apps.first { $0.bundleIdentifier == "org.example.fed" })

        await earlier.checkForUpdates([app], force: true)
        #expect(earlier.shownUpdateStatus(of: app) == .failed)
        #expect(earlier.updateFailures[app.id] == why)

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AppcastProtocol.self]
        let relaunched = AppLibrary(
            defaults: made.defaults,
            updateChecker: UpdateChecker(session: URLSession(configuration: configuration)),
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        #expect(await relaunched.reveal([bundle]))
        await relaunched.load()
        #expect(relaunched.shownUpdateStatus(of: app) == .failed)
        #expect(relaunched.updateFailures[app.id] == why)

        AppcastProtocol.body.withLock { $0 = newerFeed }
        await relaunched.checkForUpdates([app], force: true)
        #expect(relaunched.hasUpdate(app))
        #expect(relaunched.updateFailures[app.id] == nil)
    }

    @Test func homebrewsUpToDateInPlaceOfAFailedFeedEndsWhenHomebrewNoLongerHasTheApp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = Data() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        library.loadHomebrewCasks([], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .failed)
    }

    @Test func homebrewsUpToDateInPlaceOfAFailedFeedLeavesTheUpdateTheFeedFound() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        AppcastProtocol.body.withLock {
            $0 = Data(#"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" /></item></channel></rss>"#.utf8)
        }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.1")

        AppcastProtocol.body.withLock { $0 = Data() }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.1", "the feed failed")

        clock.set(homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.1")
    }

    @Test func aFeedThatFailedKeepsNoUpdateHomebrewNoLongerReports() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = Data() }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        library.loadHomebrewCasks([cask("Fed", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")

        clock.set(homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .failed)
    }

    @Test func anUpdateHomebrewNoLongerReportsGoesAsSoonAsHomebrewIsRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        library.loadHomebrewCasks([cask("Fed", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")

        library.loadHomebrewCasks([cask("Fed", latest: "2.1", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.1")

        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == nil)
        let saved = try #require(made.defaults.data(forKey: SettingsKey.updateMemory))
        let memory = try #require(UpdateMemories(data: saved))
        #expect(memory.entry(for: app) == nil, "its feed answers at the next round")
    }

    @Test func aRoundAsksEveryAppEvenWhenAppsLeaveTheListBeforeTheirAnswers() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let bundles = try (1...9).map { try caskApp("App\($0)", in: folder, feed: "https://feed.example.com/appcast.xml") }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock {
            $0 = Data(#"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" /></item></channel></rss>"#.utf8)
        }
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal(Array(bundles.prefix(8))))
        let asked = library.apps.filter { $0.name.hasPrefix("App") }.sorted { $0.name < $1.name }
        for bundle in bundles.prefix(7) { try FileManager.default.removeItem(at: bundle) }
        #expect(await library.reveal([bundles[8]]))

        await library.checkForUpdates(asked, force: true)

        let last = try #require(asked.last)
        #expect(asked.count == 8 && last.name == "App8")
        #expect(library.hasUpdate(last), "the eighth app was asked once the first seven left the list")
    }

    @Test func aRoundWhileThisMacIsntOnlineKeepsWhatWasKnown() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        SometimesOfflineProtocol.body.withLock {
            $0 = Data(#"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><enclosure url="https://feed.example.com/u.zip" sparkle:version="100" sparkle:shortVersionString="1.0" /></item></channel></rss>"#.utf8)
        }
        SometimesOfflineProtocol.isOffline.withLock { $0 = false }
        defer { SometimesOfflineProtocol.isOffline.withLock { $0 = false } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: SometimesOfflineProtocol.self)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        await library.checkForUpdates([app], force: true)
        let remembered = { () -> UpdateMemories? in
            made.defaults.data(forKey: SettingsKey.updateMemory).flatMap(UpdateMemories.init(data:))
        }
        let known = remembered()
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        SometimesOfflineProtocol.isOffline.withLock { $0 = true }
        await library.checkForUpdates([app], force: true)

        #expect(library.shownUpdateStatus(of: app) == .upToDate)
        #expect(known != nil && remembered() == known, "nothing learned, nothing put off")
    }

    @Test func anAppStoreUpdateStaysUntilTwoAnswersInARowListNoSuchApp() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try soldApp(in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.sold" })
        AppcastProtocol.body.withLock { $0 = listing("1.2") }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.2")

        AppcastProtocol.body.withLock { $0 = Data(#"{"resultCount":0,"results":[]}"#.utf8) }
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "1.2")

        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .unsupported)
    }

    @Test func notesNoServerAnsweredWaitForTheirTurnUnlessThePersonAsks() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        NotesProtocol.notesStatus.withLock { $0 = 503 }
        NotesProtocol.asked.withLock { $0 = [] }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: NotesProtocol.self)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })

        await library.checkForUpdates([app], force: true)
        #expect(library.hasUpdate(app))
        #expect(NotesProtocol.asked.withLock { $0 } == ["feed.example.com", "notes.example.com"])

        await library.checkForUpdates([app])
        #expect(NotesProtocol.asked.withLock { $0 }.count == 2, "the next round asks nothing")

        await library.checkForUpdates([app], force: true)
        #expect(NotesProtocol.asked.withLock { $0 }.suffix(2) == ["feed.example.com", "notes.example.com"])
    }

    @Test func aStoppedRoundPutsNoNotesOff() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        NotesProtocol.notesStatus.withLock { $0 = nil }
        defer { NotesProtocol.notesStatus.withLock { $0 = 503 } }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        NotesProtocol.arrived.withLock { $0 = arrival }
        defer { NotesProtocol.arrived.withLock { $0 = nil } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: NotesProtocol.self)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })

        let round = Task { await library.checkForUpdates([app], force: true) }
        for await _ in arrivals { break }
        round.cancel()
        await round.value

        #expect(library.hasUpdate(app))
        #expect(library.releaseNotes.asks("org.example.fed", version: "1.1"))
    }

    /// What an earlier launch kept about `app`: up to date two days ago, and due again only in two days.
    private func keepAnAnswerTwoDaysOld(about app: InstalledApp, in defaults: UserDefaults) {
        let day: TimeInterval = 24 * 60 * 60
        let answered = Date.now - 2 * day
        let schedule = UpdateSchedule.next(
            after: .upToDate, following: UpdateSchedule.next(after: .upToDate, from: answered - 2 * day), from: answered
        )
        var memories = UpdateMemories()
        memories.keep(UpdateMemory(status: .upToDate, schedule: schedule, checked: answered, describing: app), for: app)
        defaults.set(memories.data, forKey: SettingsKey.updateMemory)
    }

    private let newerFeed = Data("""
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
        <enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" />\
        </item></channel></rss>
        """.utf8)

    @Test func theFirstRoundSinceLaunchAsksAgainAboutAnAnswerADayOld() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = newerFeed }
        let earlier = library(with: made.defaults, notesIn: folder, listingAppsIn: folder)
        await earlier.load()
        let app = try #require(earlier.apps.first { $0.bundleIdentifier == "org.example.fed" })
        keepAnAnswerTwoDaysOld(about: app, in: made.defaults)

        let library = library(with: made.defaults, notesIn: folder, listingAppsIn: folder)
        await library.load()
        await library.checkForUpdates([app])
        #expect(library.hasUpdate(app))
    }

    @Test func aFirstRoundWithNoNetworkLeavesAnAnswerADayOldToTheNext() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = newerFeed }
        let earlier = library(with: made.defaults, notesIn: folder, listingAppsIn: folder)
        await earlier.load()
        let app = try #require(earlier.apps.first { $0.bundleIdentifier == "org.example.fed" })
        keepAnAnswerTwoDaysOld(about: app, in: made.defaults)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AppcastProtocol.self]
        let isOnline = Mutex(false)
        let library = AppLibrary(
            defaults: made.defaults,
            updateChecker: UpdateChecker(
                session: URLSession(configuration: configuration), appStoreWindow: .appStore,
                isOnline: { isOnline.withLock { $0 } }
            ),
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: appFolders(listing: folder, in: folder),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        await library.load()

        await library.checkForUpdates([app])
        #expect(!library.hasUpdate(app))

        isOnline.withLock { $0 = true }
        await library.checkForUpdates([app])
        #expect(library.hasUpdate(app))
    }

    @Test func aLaterRoundLeavesAnAnswerADayOldToItsSchedule() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        let other = try caskApp("Calm", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = newerFeed }
        let earlier = library(with: made.defaults, notesIn: folder)
        #expect(await earlier.reveal([bundle]))
        let app = try #require(earlier.apps.first { $0.bundleIdentifier == "org.example.fed" })
        keepAnAnswerTwoDaysOld(about: app, in: made.defaults)

        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([other]))
        let calm = try #require(library.apps.first { $0.bundleIdentifier == "org.example.calm" })
        await library.checkForUpdates([calm])
        #expect(await library.reveal([bundle]))
        await library.checkForUpdates([app])
        #expect(!library.hasUpdate(app))
    }

    private func appcast(build: String, version: String) -> Data {
        Data("""
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
        <enclosure url="https://feed.example.com/u.zip" sparkle:version="\(build)" \
        sparkle:shortVersionString="\(version)" /></item></channel></rss>
        """.utf8)
    }

    @Test func withTheChecksOffNoUpdateShowsAndWhatWasKnownComesBackWithThem() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        _ = try caskApp("Fed", in: folder, feed: "https://feed.example.com/fed.xml")
        _ = try caskApp("Calm", in: folder, feed: "https://feed.example.com/calm.xml")
        _ = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock, listingAppsIn: folder)
        await library.load()
        let named = { (name: String) in library.apps.first { $0.bundleIdentifier == "org.example.\(name)" } }
        let (fed, calm, tool) = try (#require(named("fed")), #require(named("calm")), #require(named("tool")))
        library.loadHomebrewCasks([cask("Tool", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        AppcastProtocol.body.withLock { $0 = appcast(build: "200", version: "2.0") }
        await library.checkForUpdates([fed], force: true)
        AppcastProtocol.body.withLock { $0 = appcast(build: "100", version: "1.0") }
        await library.checkForUpdates([calm], force: true)
        #expect(Set(library.appsWithUpdates.map(\.id)) == [fed.id, tool.id])
        #expect(Set(library.visibleApps(matching: "").waiting.map(\.id)) == [fed.id, tool.id])
        #expect(library.shownUpdateStatus(of: calm) == .upToDate)

        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)

        for app in [fed, calm, tool] {
            #expect(!library.hasUpdate(app))
            #expect(library.shownUpdateStatus(of: app) == nil)
        }
        #expect(library.appsWithUpdates.isEmpty)
        #expect(library.menuBarUpdateCount == 0)
        #expect(library.visibleApps(matching: "").waiting.isEmpty)
        #expect(library.updatesToAnnounce(canTell: true).isEmpty)

        made.defaults.set(true, forKey: SettingsKey.checksForAppUpdates)
        #expect(library.menuBarUpdateCount == 2)
        #expect(Set(library.visibleApps(matching: "").waiting.map(\.id)) == [fed.id, tool.id])
        #expect(library.shownUpdateStatus(of: calm) == .upToDate)
    }

    @Test(.untilItIsAHang) func turningTheChecksOffReachesWhatShowsTheUpdatesAtOnce() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.loadHomebrewCasks([cask("Tool", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.hasUpdate(app))
        let (changes, change) = AsyncStream.makeStream(of: Void.self)
        withObservationTracking { _ = library.hasUpdate(app) } onChange: { change.yield() }

        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)

        for await _ in changes { break }
        #expect(!library.hasUpdate(app))
    }

    @Test func aRescanWithTheChecksOffStartsNoRound() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)
        let library = library(with: made.defaults, notesIn: folder)

        library.checkEveryAppAgain()

        #expect(!library.isCheckingEveryApp)
    }

    @Test func aRoundAsksNothingMoreOnceTheChecksAreOff() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundles = try (1...8).map { try caskApp("Fed\($0)", in: folder, feed: "https://feed.example.com/\($0).xml") }
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        HeldProtocol.body.withLock { $0 = appcast(build: "100", version: "1.0") }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        HeldProtocol.arrived.withLock { $0 = arrival }
        defer { HeldProtocol.arrived.withLock { $0 = nil } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: HeldProtocol.self)
        #expect(await library.reveal(bundles))
        let apps = library.apps.filter { $0.bundleIdentifier?.hasPrefix("org.example.fed") == true }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        #expect(apps.count == 8)
        let round = Task { await library.checkForUpdates(apps, force: true) }
        for await _ in arrivals { break }

        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)
        (0..<6).forEach { _ in HeldProtocol.gate.signal() }
        await round.value
        Self.takeBackTheGatesLeftOpen()

        #expect(apps.prefix(6).allSatisfy { library.updateStatuses[$0.id] != nil })
        #expect(apps.suffix(2).allSatisfy { library.updateStatuses[$0.id] == nil })
    }

    @Test func aRoundAsksForNoNotesOnceTheChecksAreOff() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/fed.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        HeldProtocol.body.withLock { $0 = Self.appcastWithANotesPage }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        HeldProtocol.arrived.withLock { $0 = arrival }
        defer { HeldProtocol.arrived.withLock { $0 = nil } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: HeldProtocol.self)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        var asked = arrivals.makeAsyncIterator()
        let round = Task { await library.checkForUpdates([app], force: true) }
        _ = await asked.next()

        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)
        HeldProtocol.gate.signal()
        await round.value
        arrival.finish()
        Self.takeBackTheGatesLeftOpen()

        try #require(library.updateStatuses[app.id]?.version == "1.1")
        var later = 0
        while await asked.next() != nil { later += 1 }
        #expect(later == 0)
        #expect(library.releaseNotesStanding(of: app) == .notAskedYet)
    }

    private static let appcastWithANotesPage = Data("""
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
        <enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" />\
        <sparkle:releaseNotesLink>https://notes.example.com/1.1.html</sparkle:releaseNotesLink></item></channel></rss>
        """.utf8)

    @Test func theRoundRescanStartsSaysWhenItEnds() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        HeldProtocol.body.withLock { $0 = Data() }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        HeldProtocol.arrived.withLock { $0 = arrival }
        defer { HeldProtocol.arrived.withLock { $0 = nil } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: HeldProtocol.self)
        #expect(await library.reveal([bundle]))
        var asked = arrivals.makeAsyncIterator()

        library.checkEveryAppAgain()
        #expect(library.isCheckingEveryApp)
        _ = await asked.next()
        let replaced = library.recheck
        library.checkEveryAppAgain()
        // Lets the replaced round's request go before the newer round sends its own, which stays held.
        HeldProtocol.gate.signal()
        await replaced?.value
        #expect(library.isCheckingEveryApp, "the end of a round a newer one replaced says nothing")
        HeldProtocol.gate.signal()
        await library.recheck?.value
        Self.takeBackTheGatesLeftOpen()
        #expect(!library.isCheckingEveryApp)
    }

    @Test func anAppShownFromElsewhereIsNeitherCountedNorExported() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock {
            $0 = Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
            <enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" />\
            </item></channel></rss>
            """.utf8)
        }
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })

        await library.checkForUpdates([app], force: true)

        #expect(library.hasUpdate(app))
        #expect(library.visibleApps(matching: "").waiting.map(\.id) == [app.id])
        #expect(library.installedApps.isEmpty)
        #expect(library.appsWithUpdates.isEmpty)
        #expect(library.menuBarUpdateCount == 0)
    }

    @Test func anExportMarksNoAppAsHomebrewsWhenHomebrewDidNotAnswer() {
        let earlier = [HomebrewPackage(name: "fed", kind: .cask, installedVersion: "1.0", appNames: ["Fed.app"])]

        let silent = InventoryExport.casks(isInstalled: true, hasAnswered: false, packages: earlier)
        let answered = InventoryExport.casks(isInstalled: true, hasAnswered: true, packages: earlier)
        let none = InventoryExport.casks(isInstalled: false, hasAnswered: false, packages: nil)
        #expect(silent.casks.isEmpty && silent.didNotAnswer)
        #expect(answered.casks == earlier && !answered.didNotAnswer)
        #expect(none.casks.isEmpty && !none.didNotAnswer)
    }

    @Test func anExportSaysHomebrewStoppedWhenItPrintedNothing() {
        #expect(
            InventoryExport.reason(for: Homebrew.CommandFailure(output: "\n"))
                == String(localized: "Homebrew stopped without saying why.")
        )
        #expect(InventoryExport.reason(for: Homebrew.CommandFailure(output: "Error: No such keg")) == "Error: No such keg")
    }

    @Test func anExportSaysPeelsOwnSentencesInTheReadersLanguage() throws {
        let romanian = try #require(Bundle.main.path(forResource: "ro", ofType: "lproj").flatMap(Bundle.init(path:)))
        let notInstalled = Homebrew.CommandFailure(output: "Homebrew isn’t installed.")
        #expect(InventoryExport.reason(for: notInstalled, in: romanian) == "Homebrew nu este instalat.")
        #expect(InventoryExport.reason(for: Homebrew.CommandFailure(output: "Error: No such keg\n"), in: romanian) == "Error: No such keg")
    }

    @Test func twoCopiesOfAnAppAtTwoBuildsKeepAnAnswerEach() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        func copy(_ name: String, version: String, build: String, feed: String?) throws -> URL {
            let bundle = folder.appending(path: "\(name).app", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(
                at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
            )
            var info: [String: Any] = [
                "CFBundleIdentifier": "org.example.twin", "CFBundleName": name, "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": version, "CFBundleVersion": build,
            ]
            info["SUFeedURL"] = feed
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: bundle.appending(path: "Contents/Info.plist"))
            return bundle
        }
        let released = try copy("Twin", version: "1.0", build: "100", feed: "https://feed.example.com/appcast.xml")
        let beta = try copy("Twin Beta", version: "2.0", build: "200", feed: nil)
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock {
            $0 = Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
            <enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" />\
            </item></channel></rss>
            """.utf8)
        }
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([released, beta]))
        let copies = library.apps.filter { $0.bundleIdentifier == "org.example.twin" }
        #expect(copies.count == 2)

        await library.checkForUpdates(copies, force: true)

        let data = made.defaults.data(forKey: SettingsKey.updateMemory)
        let saved = try #require(data.flatMap(UpdateMemories.init(data:)))
        let releasedCopy = try #require(copies.first { $0.version == "1.0" })
        let betaCopy = try #require(copies.first { $0.version == "2.0" })
        #expect(saved.entry(for: releasedCopy)?.status.version == "1.1")
        #expect(saved.entry(for: betaCopy)?.status == .unsupported)
    }

    @Test func theListMovesAnUpdateFoundDuringARoundOnceTheRoundEnds() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let quick = try caskApp("Quick", in: folder, feed: "https://quick.example.com/appcast.xml")
        let held = try caskApp("Held", in: folder, feed: "https://held.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        TwoFeedsProtocol.arrived.withLock { $0 = arrival }
        defer { TwoFeedsProtocol.arrived.withLock { $0 = nil } }
        let library = library(with: made.defaults, notesIn: folder, answeredBy: TwoFeedsProtocol.self)
        #expect(await library.reveal([quick, held]))
        let apps = library.apps.filter { ["org.example.quick", "org.example.held"].contains($0.bundleIdentifier) }
        let found = try #require(apps.first { $0.bundleIdentifier == "org.example.quick" })

        let round = Task { await library.checkForUpdates(apps, force: true) }
        for await _ in arrivals { break }
        try await until("the round finds the update", observing: { library.hasUpdate(found) }) { $0 }
        #expect(library.visibleApps(matching: "").waiting.isEmpty, "rows stay put while the round runs")

        TwoFeedsProtocol.answerHeld()
        await round.value
        #expect(library.visibleApps(matching: "").waiting.map(\.id) == [found.id])
    }

    /// With an hour between writes, nothing is written while the round runs.
    @Test func aRoundWritesTheAnswersThatCameTogether() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let bundles = try (1...3).flatMap { index in
            [
                try caskApp("Quick\(index)", in: folder, feed: "https://quick.example.com/\(index)/appcast.xml"),
                try caskApp("Held\(index)", in: folder, feed: "https://held.example.com/\(index)/appcast.xml"),
            ]
        }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        TwoFeedsProtocol.arrived.withLock { $0 = arrival }
        defer { TwoFeedsProtocol.arrived.withLock { $0 = nil } }
        let library = library(
            with: made.defaults, notesIn: folder, answeredBy: TwoFeedsProtocol.self, writingAnswersEvery: .seconds(3600)
        )
        #expect(await library.reveal(bundles))
        let apps = library.apps.filter { $0.bundleIdentifier?.hasPrefix("org.example.quick") == true
            || $0.bundleIdentifier?.hasPrefix("org.example.held") == true }

        let round = Task { await library.checkForUpdates(apps, force: true) }
        var held = 0
        for await _ in arrivals {
            held += 1
            if held == 3 { break }
        }
        try await until("three apps are being checked", observing: { library.appsCheckingForUpdates.count }) {
            $0 == 3
        }
        #expect(apps.allSatisfy { library.updateStatuses[$0.id] == nil })

        TwoFeedsProtocol.answerHeld()
        await round.value
        #expect(apps.allSatisfy { library.updateStatuses[$0.id] != nil })
    }

    @Test func anAnswerHeldByARoundNeverReplacesALaterOne() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let early = try caskApp("Early", in: folder, feed: "https://turns.example.com/appcast.xml")
        let late = try caskApp("Late", in: folder, feed: "https://held.example.com/appcast.xml")
        let made = try MadeUpDefaults()
        defer { made.forget() }
        TurnsProtocol.versions.withLock { $0 = ["1.0", "1.1"] }
        let library = library(
            with: made.defaults, notesIn: folder, answeredBy: TurnsProtocol.self, writingAnswersEvery: .seconds(3600)
        )
        #expect(await library.reveal([early, late]))
        let first = try #require(library.apps.first { $0.bundleIdentifier == "org.example.early" })
        let second = try #require(library.apps.first { $0.bundleIdentifier == "org.example.late" })

        let round = Task { await library.checkForUpdates([first, second], force: true) }
        try await until("only the second app is being checked", observing: { library.appsCheckingForUpdates }) {
            $0 == [second.id]
        }
        await library.checkForUpdates([first], force: true)
        #expect(library.updateStatuses[first.id]?.version == "1.1")

        TurnsProtocol.answerHeld()
        await round.value
        #expect(library.updateStatuses[first.id]?.version == "1.1")
        #expect(library.updateStatuses[second.id] == .upToDate)
    }

    @Test func anAppShownFromOutsideTheFoldersIsCheckedOnlyWhenThePersonAsks() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let bundle = try caskApp("Shown", in: folder, feed: "https://feed.example.com/appcast.xml")
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock {
            $0 = Data("""
            <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>\
            <enclosure url="https://feed.example.com/u.zip" sparkle:version="101" sparkle:shortVersionString="1.1" />\
            </item></channel></rss>
            """.utf8)
        }
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.shown" })

        await library.checkForUpdates(library.apps)
        #expect(library.updateStatuses[app.id] == nil)

        await library.checkForUpdates([app], force: true)
        #expect(library.hasUpdate(app))
    }

    @Test func anAppFromACaskThatInstallsTheNewestCanNotBeChecked() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        let newest = HomebrewPackage(
            name: "tool", kind: .cask, installedVersion: "latest", latestVersion: "latest", appNames: ["Tool.app"]
        ).noting(lastUpdateCheck: homebrewChecked)
        library.loadHomebrewCasks([newest], knowsItsOwnApps: true)

        #expect(library.shownUpdateStatus(of: app) == .unsupported)
        guard case .homebrewCannotTell(let silence) = library.whyItCannotCheck(app) else {
            Issue.record("Homebrew is the reason")
            return
        }
        #expect(silence.reason == .installsTheNewest)
    }

    @Test func aWebAppIsNotCheckedForUpdates() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = folder.appending(path: "Wiki.app", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(
            at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
        )
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.example.Browser.app.wiki", "CFBundleName": "Wiki",
            "CFBundlePackageType": "APPL", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
            "CrBundleIdentifier": "org.example.Browser", "CrAppModeShortcutID": "wiki",
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: bundle.appending(path: "Contents/Info.plist"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder)
        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.Browser.app.wiki" })
        #expect(app.webApp == .browser(identifier: "org.example.Browser"))

        await library.checkForUpdates([app], force: true)

        #expect(library.updateStatuses[app.id] == nil)
        #expect(library.shownUpdateStatus(of: app) == nil)
    }

    @Test func anAppPeelNeverChecksGetsNothingFromHomebrew() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.setIgnored(true, for: app)
        library.loadHomebrewCasks([cask("Tool", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.updateStatuses[app.id] == nil)
    }

    @Test func anAnswerThatCrossedANewReadingOfHomebrewGivesWayToItsCasks() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        HeldProtocol.body.withLock {
            $0 = Data(#"<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item><enclosure url="https://feed.example.com/u.zip" sparkle:version="100" sparkle:shortVersionString="1.0" /></item></channel></rss>"#.utf8)
        }
        let (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
        HeldProtocol.arrived.withLock { $0 = arrival }
        defer { HeldProtocol.arrived.withLock { $0 = nil } }
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock, answeredBy: HeldProtocol.self)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        let round = Task { await library.checkForUpdates([app], force: true) }
        for await _ in arrivals { break }
        library.loadHomebrewCasks([cask("Fed", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")

        HeldProtocol.gate.signal()
        await round.value
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0", "the feed was asked with what Homebrew said before")
    }

    @Test func withTheAppsOwnFeedPreferredHomebrewAnswersForAnAppWithNoFeed() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Tool", in: folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(UpdateSource.developer.rawValue, forKey: SettingsKey.updateSource)
        let clock = TestClock(homebrewChecked + 60 * 60)
        let library = library(with: made.defaults, notesIn: folder, clock: clock)

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.tool" })
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)

        library.loadHomebrewCasks([cask("Tool", latest: "2.0", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app)?.version == "2.0")

        clock.set(homebrewChecked + 2 * Homebrew.autoUpdateInterval)
        library.loadHomebrewCasks([cask("Tool", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .unsupported)
    }

    @Test func aFeedThatFailedGivesWayToWhatHomebrewKnowsOnceHomebrewIsRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let bundle = try caskApp("Fed", in: folder, feed: "https://feed.example.com/appcast.xml")
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(UpdateSource.developer.rawValue, forKey: SettingsKey.updateSource)
        AppcastProtocol.body.withLock { $0 = Data() }
        let library = library(with: made.defaults, notesIn: folder, clock: TestClock(homebrewChecked + 60 * 60))

        #expect(await library.reveal([bundle]))
        let app = try #require(library.apps.first { $0.bundleIdentifier == "org.example.fed" })
        await library.checkForUpdates([app], force: true)
        #expect(library.shownUpdateStatus(of: app) == .failed)

        library.loadHomebrewCasks([cask("Fed", checked: homebrewChecked)], knowsItsOwnApps: true)
        #expect(library.shownUpdateStatus(of: app) == .upToDate)
    }

    @Test func aListOfFoldersDamagedWhilePeelRunsIsSaidAlikeEverywhereAndStartedOver() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let list = AppFolders(url: folder.appending(path: "app-folders.json"))
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: list,
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        await library.load()
        #expect(library.folders == [] && !library.listOfFoldersUnreadable)

        try Data("not a list".utf8).write(to: list.url)
        await library.refresh()
        #expect(library.listOfFoldersUnreadable && library.folders == nil)
        #expect(library.whyListOfFoldersUnreadable == .damaged)
        library.addFolders([folder])
        #expect(library.couldNotSaveFolders && library.whyFoldersNotSaved == .damaged)

        #expect(await library.startFoldersOver() == .started)
        #expect(library.folders == [])
        #expect(!library.couldNotSaveFolders && library.whyFoldersNotSaved == nil)
        await library.refresh()
        #expect(library.folders == [] && !library.listOfFoldersUnreadable)
        #expect(library.whyListOfFoldersUnreadable == nil)
    }

    @Test func asksAgainWhoSignsTheAppsOnceTheRecordCanBeRead() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let record = TeamRegistry(url: folder.appending(path: "teams.json"))
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json")),
            teamRegistry: record
        )
        try Data("not a record".utf8).write(to: record.url)
        await library.checkSigningTeams()
        #expect(library.teamRecordProblem == .unreadable(.damaged))

        try Data("{}".utf8).write(to: record.url)
        await library.checkSigningTeamsAgainIfNotRecorded()

        #expect(library.teamRecordProblem == nil)
    }

    @Test func theChosenFoldersAreJudgedByTheReadingsAndNotWhenTheLibraryIsMade() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let tools = folder.appending(path: "Tools", directoryHint: .isDirectory)
        let other = folder.appending(path: "Other", directoryHint: .isDirectory)
        for chosen in [tools, other] {
            try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        }
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)
        let system = URL(filePath: "/System/Applications", directoryHint: .isDirectory)
        let list = AppFolders(url: folder.appending(path: "app-folders.json"))
        let wide = URL(filePath: "/Library/Application Support", directoryHint: .isDirectory)
        try JSONEncoder().encode([system, tools, wide].map { $0.path(percentEncoded: false) }).write(to: list.url)

        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: list,
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        #expect(library.folders?.map(\.lastPathComponent) == ["Applications", "Tools"], "it asked their disks")
        #expect(library.foldersLeftOut.map(\.folder) == [wide], "a path alone refuses it")

        await library.load()
        #expect(library.folders?.map(\.lastPathComponent) == ["Tools"])
        #expect(library.foldersLeftOut.map(\.folder) == [wide, system])
        #expect(library.foldersLeftOut.allSatisfy { $0.refusal == .tooBroad })
        #expect(library.foldersAdded == 3, "Report an Issue counts the folders the person added, those left out too")

        library.addFolders([other])
        #expect(library.folders?.map(\.lastPathComponent) == ["Tools", "Other"])
        #expect(library.foldersLeftOut.map(\.folder) == [wide, system], "an edit lost one without a word")
        library.removeFolders([system, wide])
        #expect(library.foldersLeftOut.isEmpty)
    }

    @Test func onlyTheReadingsThePersonAskedForAreToldToVoiceOver() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        AppcastProtocol.body.withLock { $0 = Data() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AppcastProtocol.self]
        let library = AppLibrary(
            defaults: made.defaults,
            updateChecker: UpdateChecker(session: URLSession(configuration: configuration)),
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        func toldWhile(_ reading: @escaping () async -> Void) async throws -> Bool {
            let task = Task { await reading() }
            try await until("the reading starts", yielding: true) { library.scanRun.isRunning }
            let told = library.isReadingAsAsked
            await task.value
            return told
        }

        #expect(try await toldWhile { await library.load() })
        #expect(try await !toldWhile { await library.refresh() })
        #expect(try await toldWhile { await library.rescan() })
        library.recheck?.cancel()
        await library.recheck?.value
        #expect(!library.isReadingAsAsked)
    }

    @Test(.untilItIsAHang) func whatDependsOnTheListFollowsEachChangeWhicheverReadingFoundIt() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        let chosen = folder.appending(path: "Chosen", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: chosen, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: AppFolders(url: folder.appending(path: "app-folders.json")),
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        library.addFolders([chosen])
        let (heard, tell) = AsyncStream.makeStream(of: [String].self)
        let following = Task { await library.followChanges { tell.yield($0.map(\.name)) } }
        defer { following.cancel() }
        var next = heard.makeAsyncIterator()
        func install(version: String) throws {
            let bundle = chosen.appending(path: "Followed.app", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(
                at: bundle.appending(path: "Contents"), withIntermediateDirectories: true
            )
            let info: [String: Any] = [
                "CFBundleIdentifier": "org.example.followed", "CFBundleName": "Followed",
                "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version, "CFBundleVersion": version,
            ]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: bundle.appending(path: "Contents/Info.plist"))
        }

        await library.load()
        try install(version: "1")
        await library.refresh()
        #expect(await next.next() == [], "the first reading is launch's, and a new app is at no other build")

        try install(version: "2")
        await library.rescan()
        #expect(await next.next() == ["Followed"], "Rescan's reading is followed like the folder watch's")

        await library.refresh()
        try install(version: "3")
        await library.refresh()
        #expect(await next.next() == ["Followed"], "a reading that found nothing new ran nothing")
    }

    @Test(.untilItIsAHang) func aReadingWaitsForTheListOfFoldersAwayFromTheMainActor() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let list = AppFolders(url: folder.appending(path: "app-folders.json"))
        let library = AppLibrary(
            defaults: made.defaults,
            releaseNotesStore: ReleaseNotesStore(url: folder.appending(path: "release-notes.json")),
            appFolders: list,
            appMemory: AppMemory(url: folder.appending(path: "apps.json"))
        )
        // Held as `peel` holds it while it reads the list, until the main actor has been free during the reading.
        let lock = open(list.url.path(percentEncoded: false) + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        try #require(lock >= 0 && flock(lock, LOCK_EX) == 0)
        let mainWasFree = DispatchSemaphore(value: 0)
        async let releasedInTime = withCheckedContinuation { continuation in
            Thread {
                let inTime = mainWasFree.wait(timeout: .now() + 60) == .success
                flock(lock, LOCK_UN)
                close(lock)
                continuation.resume(returning: inTime)
            }.start()
        }

        let reading = Task { await library.refresh() }
        // The main actor hears the reading start while the lock still holds it.
        try await until("the reading starts", observing: { library.scanRun.isRunning }) { $0 }
        mainWasFree.signal()
        _ = await reading.value
        #expect(await releasedInTime)
    }
}

/// What macOS lists of its system extensions, given to the first question only once the test lets it go, and as none
/// to every later one.
private actor HeldFirstAnswer {
    let installed: [AppExtension]
    private var calls = 0
    private var held: CheckedContinuation<Void, Never>?
    private var waitingForTheFirst: CheckedContinuation<Void, Never>?
    private var isHeld = false

    init(installed: [AppExtension]) {
        self.installed = installed
    }

    func answer() async -> [AppExtension]? {
        calls += 1
        guard calls == 1 else { return [] }
        await withCheckedContinuation { continuation in
            held = continuation
            isHeld = true
            waitingForTheFirst?.resume()
            waitingForTheFirst = nil
        }
        return installed
    }

    func untilTheFirstIsHeld() async {
        guard !isHeld else { return }
        await withCheckedContinuation { waitingForTheFirst = $0 }
    }

    func letTheFirstGo() {
        held?.resume()
        held = nil
    }
}

extension Trait where Self == ConditionTrait {
    static var microsoftAutoUpdateOnThisMac: Self {
        .enabled("Microsoft AutoUpdate is on this Mac") { await MicrosoftAutoUpdate.installedCopy() != nil }
    }
}
