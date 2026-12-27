import AppKit
@testable import PeelCore
import Synchronization
import Testing

struct RunningCopiesTests {
    /// macOS 27.3 starts Siri AI at login from `/System/Applications`, with no Dock icon, while Mail there is opened by
    /// people.
    @Test func anAppOfMacOSWithNoDockIconIsPartOfMacOS() {
        let siri = RunningCopies.Process(
            identifier: 1, bundleIdentifier: "com.apple.campo",
            bundleURL: URL(filePath: "/System/Applications/Siri AI.app", directoryHint: .isDirectory), isRegularApp: false
        )
        let mail = RunningCopies.Process(
            identifier: 2, bundleIdentifier: "com.apple.mail",
            bundleURL: URL(filePath: "/System/Applications/Mail.app", directoryHint: .isDirectory)
        )

        #expect(siri.isPartOfMacOS)
        #expect(!mail.isPartOfMacOS)
    }

    @Test func aServiceOfMacOSIsPartOfItWhereverItRunsFrom() {
        let isPartOfMacOS = { (identifier: String?, place: String?) in
            RunningCopies.Process(
                identifier: 1, bundleIdentifier: identifier, bundleURL: place.map { URL(filePath: $0) },
                isRegularApp: false
            ).isPartOfMacOS
        }

        #expect(isPartOfMacOS("com.apple.sharingd", "/usr/libexec/sharingd"))
        #expect(isPartOfMacOS(nil, "/usr/sbin/universalaccessd"))
        #expect(isPartOfMacOS("com.apple.WebKit.WebContent", nil))
        #expect(!isPartOfMacOS("org.example.tide", nil))
        #expect(!isPartOfMacOS("com.apple.dt.Xcode", "/Applications/Xcode.app"))
        #expect(!isPartOfMacOS("org.example.tide", "/System/Volumes/Data/Applications/Tide.app"))
    }

    @Test func aProcessInsideAnotherAppQuitsWithIt() {
        let firefox = URL(filePath: "/Applications/Firefox.app")
        let content = firefox.appending(path: "Contents/MacOS/plugin-container.app")
        let other = URL(filePath: "/Applications/Firefox.app.old/Contents/MacOS/plugin-container.app")
        let places = [firefox, content, other]

        #expect(RunningCopies.quitsWithAnother(content, among: places))
        #expect(!RunningCopies.quitsWithAnother(firefox, among: places))
        #expect(!RunningCopies.quitsWithAnother(other, among: places))
        #expect(!RunningCopies.quitsWithAnother(content, among: [content]))
    }

    @Test func anExtensionInsideTheAppIsNoProcessToQuit() {
        let app = URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory)
        func process(_ path: String) -> RunningCopies.Process {
            RunningCopies.Process(
                identifier: 1, bundleIdentifier: "org.example.app", bundleURL: URL(filePath: path, directoryHint: .isDirectory)
            )
        }

        #expect(process("/Applications/Example.app/Contents/PlugIns/Finder.appex").isAnExtension(inside: app))
        #expect(!process("/Applications/Example.app").isAnExtension(inside: app))
        #expect(!process("/Applications/Example.app/Contents/Library/LoginItems/Helper.app").isAnExtension(inside: app))
        #expect(!process("/Applications/Other.app/Contents/PlugIns/Finder.appex").isAnExtension(inside: app))
    }

    @Test func aResetWaitsForEveryCopyOfTheAppButNoExtension() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app",
            name: "Example"
        )
        func process(_ identifier: pid_t, _ bundleIdentifier: String, at path: String) -> RunningCopies.Process {
            RunningCopies.Process(
                identifier: identifier, bundleIdentifier: bundleIdentifier,
                bundleURL: URL(filePath: path, directoryHint: .isDirectory)
            )
        }
        let running = [
            process(1, "org.example.app", at: "/Applications/Example.app"),
            process(2, "org.example.app", at: "/Users/someone/Applications/Example.app"),
            process(3, "org.example.app.share", at: "/Applications/Example.app/Contents/PlugIns/Share.appex"),
            process(4, "org.example.app.sync", at: "/Users/someone/Applications/Example.app/Contents/PlugIns/Sync.appex"),
        ]

        let waitedFor = RunningCopies.toQuitBeforeAReset(of: app, among: running, installedApps: [app])

        #expect(waitedFor.map(\.identifier) == [1, 2])
    }

    @Test func whatQuitsBeforeAnAppMovesLeavesOutItsExtensionsAndItsJobs() async {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.app",
            name: "Example"
        )
        func process(_ identifier: pid_t, at path: String) -> RunningCopies.Process {
            RunningCopies.Process(
                identifier: identifier, bundleIdentifier: "org.example.app",
                bundleURL: app.url.appending(path: path, directoryHint: .isDirectory)
            )
        }
        let (theApp, finder, agent) = (
            process(1, at: ""), process(2, at: "Contents/PlugIns/Finder.appex"),
            process(3, at: "Contents/Library/LoginItems/Agent.app")
        )
        let asked = Mutex(0)
        let jobs: @Sendable ([URL]) async -> Set<pid_t> = { _ in
            asked.withLock { $0 += 1 }
            return [agent.identifier]
        }

        let all = await RunningCopies.toQuit(
            beforeMoving: app, among: [theApp, finder, agent], installedApps: [app], keptByJobs: jobs
        )
        let onlyTheExtension = await RunningCopies.toQuit(
            beforeMoving: app, among: [finder], installedApps: [app], keptByJobs: jobs
        )

        #expect(all.map(\.identifier) == [theApp.identifier])
        #expect(onlyTheExtension.isEmpty)
        #expect(asked.withLock { $0 } == 1)
    }

    @Test func anInputMethodIsLeftToTheMoveButNotItsWindowsNorItsHelpersElsewhere() async {
        let app = InstalledApp(
            url: URL(filePath: "/Library/Input Methods/Kana.app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example.kana",
            name: "Kana"
        )
        func process(_ identifier: pid_t, at path: String, isRegularApp: Bool = false) -> RunningCopies.Process {
            RunningCopies.Process(
                identifier: identifier, bundleIdentifier: "org.example.kana.\(identifier)",
                bundleURL: URL(filePath: path, directoryHint: .isDirectory), isRegularApp: isRegularApp
            )
        }
        let running = [
            process(1, at: "/Library/Input Methods/Kana.app"),
            process(2, at: "/Library/Input Methods/Kana.app/Contents/Resources/Words.app", isRegularApp: true),
            process(3, at: "/Library/Application Support/Kana/Updater.app"),
        ]

        let asked = await RunningCopies.toQuit(
            beforeMoving: app, among: running, installedApps: [app], keptByJobs: { _ in [] }
        )

        #expect(asked.map(\.identifier) == [2, 3])
    }

    private let chrome = InstalledApp(
        url: URL(filePath: "/Applications/Google Chrome.app", directoryHint: .isDirectory),
        bundleIdentifier: "com.google.Chrome",
        name: "Google Chrome",
        embeddedBundleIdentifiers: ["com.google.Keystone.Agent"]
    )
    private let canary = InstalledApp(
        url: URL(filePath: "/Applications/Google Chrome Canary.app", directoryHint: .isDirectory),
        bundleIdentifier: "com.google.Chrome.canary",
        name: "Google Chrome Canary"
    )

    private func process(_ identifier: String, at path: String?, pid: pid_t = 1) -> RunningCopies.Process {
        RunningCopies.Process(identifier: pid, bundleIdentifier: identifier, bundleURL: path.map { URL(filePath: $0) })
    }

    private func belonging(_ running: [RunningCopies.Process]) -> [String] {
        RunningCopies.belonging(to: chrome, among: running, installedApps: [chrome, canary])
            .compactMap(\.bundleIdentifier)
    }

    @Test func aCasksAppsAndWhatItNamesToQuitAreQuitFirst() {
        let cask = HomebrewPackage(name: "google-chrome", kind: .cask, quitIdentifiers: ["org.example.Updater"])
        let running = [
            process("com.google.Chrome", at: "/Applications/Google Chrome.app", pid: 1),
            process("com.google.Chrome.helper", at: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app", pid: 2),
            process("org.example.updater", at: "/Library/Example/Updater.app", pid: 3),
            process("com.google.Chrome.canary", at: "/Applications/Google Chrome Canary.app", pid: 4),
            RunningCopies.Process(identifier: 5, bundleIdentifier: "org.example.Updater", bundleURL: nil, mayBeQuit: false),
        ]

        let quit = RunningCopies.belonging(
            toCask: cask, apps: [chrome], among: running, installedApps: [chrome, canary]
        )

        #expect(quit.map(\.identifier) == [1, 2, 3])
    }

    @Test func whateverRunsFromTheFolderOfASuiteIsQuitFirst() throws {
        let json = """
            {"formulae": [], "casks": [{"token": "atlas", "installed": "1.0", "version": "1.0", "artifacts": [
              {"suite": ["Atlas"], "target": "/Applications/Atlas"},
              {"artifact": ["Tide.app"], "target": "/Applications/Tide.app"}]}]}
            """
        let cask = try #require(Homebrew.parseInstalled(Data(json.utf8))?.first)
        let tide = InstalledApp(
            url: URL(filePath: "/Applications/Tide.app", directoryHint: .isDirectory), bundleIdentifier: "org.example.tide", name: "Tide"
        )
        let running = [
            process("org.example.atlas", at: "/Applications/Atlas/Atlas.app", pid: 1),
            process("org.example.plotter", at: "/Applications/Atlas/Tools/Plotter.app", pid: 2),
            process("org.example.other", at: "/Applications/Atlas Pro.app", pid: 3),
        ]

        #expect(cask.appTargets == ["/Applications/Tide.app"] && cask.appNames == ["Tide.app"])
        #expect(CaskEvidence.installedCask(for: tide, in: [cask]) != nil)
        let quit = RunningCopies.belonging(toCask: cask, apps: [], among: running, installedApps: [])
        #expect(quit.map(\.identifier) == [1, 2])
    }

    @Test func whatACaskQuitsByAWildcardIsQuitFirstAndItsAppsOpenAgain() {
        let cask = HomebrewPackage(name: "atlas", kind: .cask, quitIdentifiers: ["org.example.atlas*"])
        let places = ["Atlas 3", "Atlas 4", "Tide"].map { "/Applications/\($0).app" }
        let apps = zip(places, ["org.example.atlas3", "org.example.atlas4", "org.example.tide"]).map {
            InstalledApp(url: URL(filePath: $0, directoryHint: .isDirectory), bundleIdentifier: $1, name: $0)
        }
        let running = [
            process("org.example.Atlas3", at: places[0], pid: 1),
            process("org.example.atlas4.helper", at: places[1] + "/Contents/Helper.app", pid: 2),
            process("org.example.tide", at: places[2], pid: 3),
        ]

        let quit = RunningCopies.belonging(toCask: cask, apps: [], among: running, installedApps: apps)

        #expect(quit.map(\.identifier) == [1, 2])
        #expect(RunningCopies.toReopen(afterQuitting: quit, apps: apps) == [apps[0].url], "a helper opens with its app")
    }

    /// What runs from inside the app counts whatever its name begins with. A slash and a combining mark after it
    /// are one `Character`, so to a comparison of characters a helper named that way ran from nowhere, and the
    /// app's files could move while it ran.
    @Test func whatRunsFromInsideTheAppCountsWhateverItsNameBeginsWith() {
        #expect(belonging([process("org.example.unrelated", at: "/Applications/Google Chrome.app/\u{301}Helper.app")]) == ["org.example.unrelated"])
    }

    /// The app, what runs from inside it, what it embeds, and what continues its identifier all count, so
    /// nothing rewrites the app's files while they move.
    @Test func takesTheAppAndWhatItShips() {
        #expect(belonging([
            process("com.google.Chrome", at: "/Applications/Google Chrome.app"),
            process("com.google.Chrome.helper", at: "/Applications/Google Chrome.app/Contents/Frameworks/Helper.app"),
            process("com.google.Keystone.Agent", at: "/Library/Google/GoogleSoftwareUpdate/Agent.app"),
            process("com.google.Chrome.framework.AlertNotificationService", at: nil),
        ]) == ["com.google.Chrome", "com.google.Chrome.helper", "com.google.Keystone.Agent", "com.google.Chrome.framework.AlertNotificationService"])
    }

    /// A component many apps carry, such as an updater's downloader, runs from inside each of them, and what runs
    /// from inside another installed app is that app's.
    @Test func aComponentRunningFromInsideAnotherInstalledAppIsThatApps() {
        func app(_ name: String) -> InstalledApp {
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: "org.example.\(name.lowercased())", name: name,
                embeddedBundleIdentifiers: ["org.example.updater.Downloader"]
            )
        }
        let first = app("First"), second = app("Second")
        let downloader = "Contents/Frameworks/Updater.framework/Versions/B/XPCServices/Downloader.xpc"
        let running = [
            process("org.example.updater.Downloader", at: "/Applications/Second.app/\(downloader)", pid: 2),
            process("org.example.updater.Downloader", at: "/Applications/First.app/\(downloader)", pid: 3),
            process("org.example.updater.Downloader", at: nil, pid: 4),
        ]

        let toQuit = RunningCopies.belonging(to: first, among: running, installedApps: [first, second])

        #expect(toQuit.map(\.identifier) == [3, 4])
    }

    @MainActor @Test(.anotherAccountRunsAnApp) func leavesOutWhatThisAccountCannotQuit() {
        let running = RunningCopies.current
        let unquittable = running.filter { kill($0.identifier, 0) != 0 && errno == EPERM }
        for case let (process, bundle?) in unquittable.map({ ($0, $0.bundleURL) }) {
            let app = InstalledApp(url: bundle, bundleIdentifier: process.bundleIdentifier, name: "")

            let toQuit = RunningCopies.belonging(to: app, among: running, installedApps: [app])

            #expect(!toQuit.contains { $0.identifier == process.identifier })
        }
    }

    @Test func anAppWithNoIdentifierIsKnownByWhereItRuns() {
        let editor = InstalledApp(url: URL(filePath: "/Applications/Plain Editor.app"), bundleIdentifier: nil, name: "Plain Editor")
        let running = [
            RunningCopies.Process(identifier: 1, bundleIdentifier: nil, bundleURL: URL(filePath: "/Applications/Plain Editor.app")),
            RunningCopies.Process(identifier: 2, bundleIdentifier: nil, bundleURL: URL(filePath: "/Applications/Other.app")),
            RunningCopies.Process(identifier: 3, bundleIdentifier: "org.example.other", bundleURL: nil),
        ]

        #expect(RunningCopies.belonging(to: editor, among: running, installedApps: [editor]).map(\.identifier) == [1])
    }

    /// Chrome Canary continues Chrome's identifier and is another installed app, not a helper of Chrome's.
    @Test func leavesAnotherInstalledAppWhoseNameContinuesThisOne() {
        #expect(belonging([
            process("com.google.Chrome.canary", at: "/Applications/Google Chrome Canary.app"),
            process("com.google.Chrome.canary.helper", at: "/Applications/Google Chrome Canary.app/Contents/Frameworks/Helper.app"),
        ]).isEmpty)
    }

    /// The app with the longer identifier wins: Canary's helper also continues Chrome's identifier, but is Canary's.
    @Test func givesAHelperToTheAppWithTheLongerName() {
        let helper = process("com.google.Chrome.canary.helper", at: nil)

        #expect(RunningCopies.belonging(to: canary, among: [helper], installedApps: [chrome, canary]) == [helper])
        #expect(RunningCopies.belonging(to: chrome, among: [helper], installedApps: [chrome, canary]).isEmpty)
    }

    /// An identifier the bundle embeds can also be an installed app of its own, and then that app owns the process.
    @Test func leavesAnEmbeddedNameThatIsAnotherInstalledApp() {
        let agent = InstalledApp(url: URL(filePath: "/Applications/Keystone.app", directoryHint: .isDirectory), bundleIdentifier: "com.google.Keystone.Agent", name: "Keystone")
        let running = [process("com.google.Keystone.Agent", at: "/Applications/Keystone.app")]

        #expect(RunningCopies.belonging(to: chrome, among: running, installedApps: [chrome, agent]).isEmpty)
    }

    /// A process running from `/Applications` does not belong to an old copy in Downloads: quitting it would
    /// close the copy in use.
    @Test func leavesACopyOfTheAppRunningFromSomewhereElse() {
        let old = InstalledApp(url: URL(filePath: "/Users/x/Downloads/Google Chrome.app", directoryHint: .isDirectory), bundleIdentifier: "com.google.Chrome", name: "Google Chrome")
        let running = [process("com.google.Chrome", at: "/Applications/Google Chrome.app/")]

        #expect(RunningCopies.belonging(to: old, among: running, installedApps: [chrome, old]).isEmpty)
        #expect(RunningCopies.belonging(to: chrome, among: running, installedApps: [chrome, old]).count == 1)
        // A reset clears settings both copies write, so for a reset the other copy counts.
        #expect(
            RunningCopies.belonging(to: old, among: running, installedApps: [chrome, old], sharingItsSettings: true)
                .count == 1
        )
    }

    /// An app that continues the identifier and runs from somewhere Peel does not list apps, such as Chrome Canary
    /// on another disk, is an app of its own. What runs from inside a Library, as an agent does, is the app's.
    @Test func leavesAnAppOfItsOwnThatContinuesTheIdentifierWhereverItRuns() {
        let running = [
            process("com.google.Chrome.canary", at: "/Volumes/Disk/Google Chrome Canary.app"),
            process("com.google.Chrome.agent", at: "/Users/x/Library/Application Support/Google/Agent.app"),
        ]

        let mac = SearchEnvironment(
            homeDirectory: URL(filePath: "/Users/x", directoryHint: .isDirectory),
            rootDirectory: URL(filePath: "/", directoryHint: .isDirectory)
        )

        let belonging = RunningCopies.belonging(to: chrome, among: running, installedApps: [chrome], environment: mac)

        #expect(belonging.map(\.bundleIdentifier) == ["com.google.Chrome.agent"])
    }

    /// Bundle identifiers are case insensitive, so a process written in other capitals is still the app's.
    @Test func readsIdentifiersWithoutCase() {
        let chromeInCapitals = process("COM.GOOGLE.CHROME", at: "/Applications/Google Chrome.app")
        #expect(belonging([chromeInCapitals]) == ["COM.GOOGLE.CHROME"])
        #expect(belonging([process("com.google.chrome.helper", at: nil)]) == ["com.google.chrome.helper"])
        #expect(belonging([process("com.google.keystone.agent", at: nil)]) == ["com.google.keystone.agent"])
        #expect(belonging([process("COM.GOOGLE.CHROME.CANARY", at: nil)]).isEmpty)
    }

    /// If it is not known where a process runs from, a matching identifier counts it as the app, to be safe.
    @Test func countsTheAppWhenWhereItRunsFromIsNotKnown() {
        #expect(belonging([process("com.google.Chrome", at: nil)]) == ["com.google.Chrome"])
    }
}
