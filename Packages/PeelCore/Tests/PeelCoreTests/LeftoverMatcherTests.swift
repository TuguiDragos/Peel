import Foundation
@testable import PeelCore
import Testing

struct LeftoverMatcherTests {
    private func app(
        _ bundleIdentifier: String,
        name: String,
        team: String? = nil,
        groups: [String] = [],
        embedded: [String] = []
    ) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/\(name).app"),
            bundleIdentifier: bundleIdentifier,
            name: name,
            teamIdentifier: team,
            applicationGroups: groups,
            embeddedBundleIdentifiers: embedded
        )
    }

    /// Uses `registered` in place of Launch Services, so the answers never depend on the machine running the tests.
    private func match(
        _ fileName: String,
        in kind: SearchLocation.Kind,
        for target: InstalledApp,
        with others: [InstalledApp] = [],
        registered: [String: URL] = [:]
    ) -> LeftoverMatch? {
        LeftoverMatcher(app: target, installedApps: [target] + others) { registered[$0.lowercased()] }
            .match(fileName: fileName, kind: kind)
    }

    @Test func aGroupTheAppDoesNotDeclareIsShownByTheIdentifierItCarries() {
        let tide = InstalledApp(
            url: URL(filePath: "/Applications/Tide.app"), bundleIdentifier: "org.example.tide", name: "Tide"
        )
        let other = InstalledApp(
            url: URL(filePath: "/Applications/Other.app"), bundleIdentifier: "org.example.tide.extra", name: "Other"
        )

        let undeclared = match("group.org.example.tide.extra", in: .groupContainers, for: tide)
        let scripts = match("group.org.example.tide", in: .applicationScripts, for: tide)

        #expect(undeclared?.confidence == .possible)
        #expect(undeclared?.isRecommended == false)
        #expect(scripts?.confidence == .possible)
        #expect(match("group.org.example.tide.extra", in: .groupContainers, for: tide, with: [other]) == nil)
        #expect(match("group.com.stranger.thing", in: .groupContainers, for: tide) == nil)
    }

    /// A Safari web app's identifier is Safari's template followed by the web app's own UUID, so the files named
    /// exactly that are the web app's, though the name begins with `com.apple.`. Nothing else of Apple's is.
    @Test func aSafariWebAppClaimsOnlyWhatSafariNamedForIt() throws {
        let identifier = "com.apple.Safari.WebApp.0E4F6A2C-1B3D-4E5F-8A9B-0C1D2E3F4A5B"
        let wiki = InstalledApp(
            url: URL(filePath: "/Users/x/Applications/Wiki.app"),
            bundleIdentifier: identifier,
            name: "Wiki",
            webApp: .safari
        )

        #expect(match("\(identifier).plist", in: .preferences, for: wiki)?.confidence == .certain)
        #expect(match(identifier, in: .safariWebApps, for: wiki)?.confidence == .certain)
        #expect(match("com.apple.Safari.WebApp", in: .containers, for: wiki) == nil)
        #expect(match("com.apple.Safari.WebApp.1A2B3C4D-0000-4000-8000-000000000000.plist", in: .preferences, for: wiki) == nil)
        #expect(match("com.apple.Safari.plist", in: .preferences, for: wiki) == nil)

        let pretender = InstalledApp(url: wiki.url, bundleIdentifier: identifier, name: "Wiki")
        #expect(match("\(identifier).plist", in: .preferences, for: pretender) == nil)
    }

    /// A label is only what the bundle says, so the file of another maker's job, and what is named like it, stay for
    /// review. The job of the app itself is known by its program (`LeftoverScannerTests`).
    @Test func aJobLabelABundleOnlyDeclaresNeverSelectsAnotherMakersJob() throws {
        let directory = try TemporaryDirectory()
        for (path, plist) in [
            ("Claimer.app/Contents/Info.plist", ["CFBundleIdentifier": "org.example.claimer", "CFBundleName": "Claimer"]),
            (
                "Claimer.app/Contents/Library/LaunchAgents/net.example.updater.agent.plist",
                ["Label": "net.example.updater.agent"]
            ),
        ] {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try directory.file(path, contents: data)
        }
        let claimer = try #require(AppInspector.inspect(directory.url.appending(path: "Claimer.app")))

        for kind in [SearchLocation.Kind.launchAgents, .launchDaemons, .preferences] {
            #expect(match("net.example.updater.agent.plist", in: kind, for: claimer)?.confidence == .possible, "\(kind)")
        }
        for kind in [SearchLocation.Kind.caches, .containers, .applicationSupport] {
            #expect(match("net.example.updater.agent", in: kind, for: claimer)?.confidence == .possible, "\(kind)")
        }
    }

    @Test func aJobRunningAnotherInstalledAppsProgramIsThatApps() throws {
        let directory = try TemporaryDirectory()
        let tide = app("org.example.tide", name: "Tide")
        let sync = app("org.example.tidesync", name: "Tide Sync")
        let relay = app("net.other.relay", name: "Relay")
        func job(_ name: String, running app: InstalledApp) throws -> URL {
            let program = app.url.appending(path: "Contents/MacOS/Agent").path(percentEncoded: false)
            let plist = ["Label": "org.example.job", "Program": program]
            return try directory.file(name, contents: PropertyListSerialization.data(
                fromPropertyList: plist, format: .xml, options: 0
            ))
        }
        let matcher = LeftoverMatcher(app: tide, installedApps: [tide, sync, relay]) { _ in nil }
        func claim(_ job: URL) -> LeftoverMatch? {
            matcher.match(fileName: job.lastPathComponent, kind: .launchAgents, at: job)
        }

        #expect(claim(try job("org.example.tide.sync.plist", running: sync)) == nil)
        #expect(claim(try job("Tide.plist", running: relay))?.sharedWith.contains("net.other.relay") == true)
        #expect(claim(try job("org.example.tide.helper.plist", running: tide))?.isRecommended == true)
    }

    /// The list of installed apps covers only `/Applications` and `~/Applications`. Chrome Canary kept on another
    /// disk is still installed, so Launch Services is asked about a longer identifier before it is taken for one
    /// of Chrome's own.
    @Test func aSiblingInstalledSomewhereElseStillSharesItsFiles() throws {
        let chrome = app("com.google.Chrome", name: "Google Chrome")
        let elsewhere = ["com.google.chrome.canary": URL(filePath: "/Volumes/Work/Apps/Google Chrome Canary.app")]

        let canarys = try #require(match("com.google.Chrome.canary.plist", in: .preferences, for: chrome, registered: elsewhere))
        #expect(canarys.sharedWith == ["com.google.Chrome.canary"])
        #expect(!canarys.isRecommended)
        let helpers = try #require(match("com.google.Chrome.canary.helper", in: .caches, for: chrome, registered: elsewhere))
        #expect(!helpers.isRecommended, "the helper of the app that is elsewhere")

        // Chrome's helpers are registered apps too, but they sit inside Chrome, so they are not rivals.
        let inside = ["com.google.chrome.helper": chrome.url.appending(path: "Contents/Frameworks/Google Chrome Helper.app")]
        #expect(try #require(match("com.google.Chrome.helper", in: .caches, for: chrome, registered: inside)).isRecommended)
        #expect(try #require(match("com.google.Chrome.helper", in: .caches, for: chrome)).isRecommended)
    }

    @Test func whatAnotherAppOfTheMakerThatMacOSKnowsElsewhereNamesIsNotListed() throws {
        let atlas = app("org.example.atlas", name: "Atlas", team: "AAAAAAAAAA")
        let build = URL(filePath: "/Users/x/Library/Developer/Xcode/DerivedData/Harbor/Build/Products/Debug/Harbor.app")
        let known = ["org.example.harbor": build]

        #expect(match("org.example.harbor", in: .containers, for: atlas)?.confidence == .possible)
        #expect(match("org.example.harbor", in: .containers, for: atlas, registered: known) == nil)
        #expect(match("org.example.harbor.plist", in: .preferences, for: atlas, registered: known) == nil)
        #expect(match("org.example.harbor.helper", in: .caches, for: atlas, registered: known) == nil)
        #expect(match("AAAAAAAAAA.org.example.harbor", in: .groupContainers, for: atlas, registered: known) == nil)
        let catalystBuild = "maccatalyst.org.example.harbor"
        #expect(match(catalystBuild, in: .containers, for: atlas, registered: [catalystBuild: build]) == nil)
        #expect(match(catalystBuild, in: .containers, for: atlas, registered: known)?.confidence == .possible)

        let inside = ["org.example.harbor": atlas.url.appending(path: "Contents/Library/LoginItems/Harbor.app")]
        #expect(match("org.example.harbor", in: .containers, for: atlas, registered: inside)?.confidence == .possible)
    }

    @Test func anItemThatIsAnAppIsJudgedFromItsBundleWhateverMacOSHasRegistered() throws {
        let directory = try TemporaryDirectory()
        func bundle(_ name: String, declaring identifier: String) throws -> URL {
            let info = try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier], format: .xml, options: 0
            )
            _ = try directory.file("Input Methods/\(name).app/Contents/Info.plist", contents: info)
            return directory.url.appending(path: "Input Methods/\(name).app", directoryHint: .isDirectory)
        }
        func claim(_ known: [String: URL], _ target: InstalledApp, _ key: String, at item: URL) -> LeftoverMatch? {
            LeftoverMatcher(app: target, installedApps: [target]) { known[$0.lowercased()] }
                .match(fileName: key, kind: .elsewhere, at: item)
        }

        let uninstaller = app("org.example.ime.Uninstaller", name: "Uninstall Example IME")
        let ime = try bundle("Example IME", declaring: "org.example.ime")
        #expect(claim([:], uninstaller, "org.example.ime", at: ime) == nil)
        #expect(claim(["org.example.ime": ime], uninstaller, "org.example.ime", at: ime) == nil)

        let main = app("org.example.ime", name: "Example IME")
        let converter = try bundle("Example Converter", declaring: "org.example.ime.converter")
        for known in [[:], ["org.example.ime.converter": converter]] {
            let own = try #require(claim(known, main, "org.example.ime.converter", at: converter))
            #expect(own.sharedWith.isEmpty && own.isRecommended)
        }

        let folder = try directory.directory("Caches/org.example.ime")
        #expect(claim([:], uninstaller, "org.example.ime", at: folder)?.confidence == .possible)
        #expect(claim(["org.example.ime": ime], uninstaller, "org.example.ime", at: folder) == nil)
    }

    @Test func aJobThatRunsTheProgramOfAnotherAppIsThatAppsWhateverMacOSHasRegistered() throws {
        let directory = try TemporaryDirectory()
        func plist(_ path: String, _ contents: [String: String]) throws -> URL {
            let data = try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0)
            return try directory.file(path, contents: data)
        }
        let ime = "Input Methods/Example IME.app"
        _ = try plist("\(ime)/Contents/Info.plist", ["CFBundleIdentifier": "org.example.ime"])
        let converter = "\(ime)/Contents/Resources/Example Converter.app"
        _ = try plist("\(converter)/Contents/Info.plist", ["CFBundleIdentifier": "org.example.ime.converter"])
        let program = directory.url.appending(path: "\(converter)/Contents/MacOS/converter").path(percentEncoded: false)
        let job = try plist(
            "LaunchAgents/org.example.ime.converter.plist", ["Label": "org.example.ime.converter", "Program": program]
        )
        let tool = try plist(
            "LaunchAgents/org.example.ime.tool.plist", ["Label": "org.example.ime.tool", "Program": "/usr/libexec/tool"]
        )
        let uninstaller = app("org.example.ime.Uninstaller", name: "Uninstall Example IME")
        func claim(_ known: [String: URL], at item: URL) -> LeftoverMatch? {
            LeftoverMatcher(app: uninstaller, installedApps: [uninstaller]) { known[$0.lowercased()] }
                .match(fileName: item.lastPathComponent, kind: .launchAgents, at: item)
        }

        let known = ["org.example.ime": directory.url.appending(path: ime, directoryHint: .isDirectory)]
        #expect(claim([:], at: job) == nil)
        #expect(claim(known, at: job) == nil)
        #expect(claim([:], at: tool)?.confidence == .possible)

        let goneProgram = directory.url.appending(path: "Input Methods/Gone IME.app/Contents/MacOS/gone")
        let gone = try plist(
            "LaunchAgents/org.example.ime.gone.plist",
            ["Label": "org.example.ime.gone", "Program": goneProgram.path(percentEncoded: false)]
        )
        #expect(claim([:], at: gone)?.confidence == .possible)
    }

    /// Another copy of the app uses the same files wherever it is, so a file both claim is shared with that copy,
    /// known by its place, since the identifier cannot tell the two apart. What only this copy embeds stays its own.
    @Test func anotherCopyOfTheAppSharesWhatItUsesAndNothingMore() throws {
        let sample = app("org.example.Sample", name: "Sample", embedded: ["org.example.Sample.Updater"])
        let older = InstalledApp(url: URL(filePath: "/Volumes/Disk/Sample.app"), bundleIdentifier: sample.bundleIdentifier, name: "Sample")

        let preferences = try #require(match("org.example.Sample.plist", in: .preferences, for: sample, with: [older]))
        #expect(preferences.sharedWith.isEmpty)
        #expect(preferences.otherCopies == [older.url])
        #expect(!preferences.isRecommended)
        let updater = try #require(match("org.example.Sample.Updater", in: .caches, for: sample, with: [older]))
        #expect(updater.otherCopies.isEmpty)
        #expect(updater.isRecommended)
    }

    @Test func appsWithNoIdentifierAreNotCopiesOfEachOther() throws {
        let editor = InstalledApp(url: URL(filePath: "/Applications/Plain Editor.app"), bundleIdentifier: nil, name: "Plain Editor")
        let other = InstalledApp(url: URL(filePath: "/Users/me/Applications/Plain Editor.app"), bundleIdentifier: nil, name: "Plain Editor")

        let alone = try #require(match("Plain Editor", in: .applicationSupport, for: editor))
        let both = try #require(match("Plain Editor", in: .applicationSupport, for: editor, with: [other]))

        #expect(alone.reason == .name)
        #expect(alone.isRecommended)
        #expect(both.otherCopies.isEmpty)
        #expect(both.sharedWith == [other.reference])
    }

    /// An app that sits inside the item goes with it, so it keeps none of it: an agent or an update the app keeps in
    /// its own support folder does not make that folder shared. The same apps kept anywhere else do.
    @Test func anAppInsideTheItemKeepsNoneOfIt() throws {
        let sketchpad = app("org.example.Sketchpad", name: "Sketchpad")
        let folder = URL(filePath: "/Users/x/Library/Application Support/Sketchpad")
        func claim(besides rivals: [InstalledApp]) throws -> LeftoverMatch {
            try #require(
                LeftoverMatcher(app: sketchpad, installedApps: [sketchpad] + rivals).match(
                    fileName: "Sketchpad",
                    kind: .applicationSupport,
                    at: folder
                )
            )
        }
        func agent(at url: URL) -> InstalledApp {
            InstalledApp(url: url, bundleIdentifier: "org.example.agent", name: "SketchpadAgent")
        }
        func update(at url: URL) -> InstalledApp {
            InstalledApp(url: url, bundleIdentifier: sketchpad.bundleIdentifier, name: "Sketchpad")
        }

        #expect(
            try claim(besides: [
                agent(at: folder.appending(path: "SketchpadAgent.app")),
                update(at: folder.appending(path: "Updates/Sketchpad.app")),
            ]).isRecommended
        )
        #expect(try claim(besides: [agent(at: URL(filePath: "/Volumes/Disk/SketchpadAgent.app"))]).sharedWith == ["org.example.agent"])
        #expect(try claim(besides: [update(at: URL(filePath: "/Users/x/Downloads/Sketchpad.app"))]).otherCopies.count == 1)
    }

    @Test(arguments: [
        ("com.spotify.client.plist", SearchLocation.Kind.preferences),
        ("COM.SPOTIFY.CLIENT", .caches),
        ("com.spotify.client.savedState", .savedApplicationState),
        ("com.spotify.client.binarycookies", .cookies),
        ("com.spotify.client.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist", .preferencesByHost),
    ])
    func exactBundleIdentifierIsCertain(fileName: String, kind: SearchLocation.Kind) throws {
        let result = try #require(match(fileName, in: kind, for: app("com.spotify.client", name: "Spotify")))
        #expect(result.reason == .bundleIdentifier)
        #expect(result.confidence == .certain)
        #expect(result.isRecommended)
    }

    /// The agent of a sandboxed app is named with the app's group, whose name `group.` or the app's team begins.
    @Test func anAgentNamedWithTheGroupOfItsAppIsOfTheSameMaker() throws {
        let labels = ["group.com.example-maker.tide.helper", "AAAAAAAAAA.com.example-maker.sync", "group.net.other.sync"]
        let tide = app("com.example-maker.tide", name: "Tide", embedded: labels)
        let short = app("example.tide", name: "Tide", embedded: ["group.example.tide", "group.example.tide.helper"])
        func confidence(_ label: String, for app: InstalledApp) -> [MatchConfidence?] {
            let matcher = LeftoverMatcher(app: app, installedApps: [app])
            return [label + ".plist", label + ".tools.plist"].map { matcher.match(fileName: $0, kind: .launchAgents)?.confidence }
        }

        for label in labels.dropLast() { #expect(confidence(label, for: tide) == [.certain, .likely], "\(label)") }
        #expect(confidence("group.net.other.sync", for: tide) == [.possible, .possible])
        for label in short.embeddedBundleIdentifiers { #expect(confidence(label, for: short) == [.certain, .likely], "\(label)") }
    }

    @Test func embeddedIdentifierConfidenceDependsOnVendor() throws {
        let docker = app("com.docker.docker", name: "Docker", embedded: ["com.docker.helper", "com.github.Electron.helper"])

        let helper = try #require(match("com.docker.helper", in: .caches, for: docker))
        #expect(helper.reason == .embeddedBundleIdentifier)
        #expect(helper.confidence == .certain)

        let electron = try #require(match("com.github.Electron.helper", in: .caches, for: docker))
        #expect(electron.confidence == .possible)
    }

    @Test func whatAnAppEmbedsUnderItsOwnIdentifierIsCertainlyItsOwn() throws {
        let short = app("example.atlas", name: "Atlas", embedded: ["example.atlas.helper"])
        let hosted = app("io.github.atlas", name: "Atlas", embedded: ["io.github.atlas.helper", "org.example.updater"])

        #expect(try #require(match("example.atlas.helper", in: .caches, for: short)).confidence == .certain)
        #expect(try #require(match("io.github.atlas.helper", in: .caches, for: hosted)).confidence == .certain)
        #expect(try #require(match("org.example.updater", in: .caches, for: hosted)).confidence == .possible)
    }

    @Test func anIdentifierContinuedWithADashOrAnUnderscoreIsItsOwn() throws {
        let folio = app("org.examplesoft.Folio", name: "Folio")
        let express = app("org.examplesoft.Folio.Express", name: "Folio Express")

        for name in ["org.examplesoft.Folio.Express-custom.plist", "org.examplesoft.Folio.Express_settings.plist"] {
            #expect(match(name, in: .preferences, for: folio, with: [express]) == nil, "\(name)")
            #expect(match(name, in: .preferences, for: express, with: [folio])?.reason == .bundleIdentifierPrefix)
        }
    }

    @Test func whatAnAppSaysItEmbedsNeverTakesAnotherInstalledAppsFiles() throws {
        let owner = app("com.example.owner", name: "Owner")
        let claimer = app("org.example.claimer", name: "Claimer", embedded: ["com.example.owner.helper"])
        let sibling = app("com.example.suite", name: "Suite", embedded: ["com.example.owner.agent"])

        let taken = try #require(match("com.example.owner.helper.plist", in: .preferences, for: claimer, with: [owner]))
        #expect(taken.sharedWith == ["com.example.owner"])
        #expect(!taken.isRecommended)
        let fromTheMaker = try #require(
            match("com.example.owner.agent.plist", in: .preferences, for: sibling, with: [owner])
        )
        #expect(fromTheMaker.sharedWith == ["com.example.owner"])
        #expect(!fromTheMaker.isRecommended)
        for (name, other) in [("com.example.owner.helper.plist", claimer), ("com.example.owner.agent.plist", sibling)] {
            let owned = try #require(match(name, in: .preferences, for: owner, with: [other]), "gone from its own page")
            #expect(owned.sharedWith == [other.reference])
        }
    }

    @Test func whatContinuesAnIdentifierAnAppOnlyEmbedsNeverTakesAnotherInstalledAppsFiles() throws {
        let owner = app("com.example.owner", name: "Owner")
        let claimer = app("org.example.claimer", name: "Claimer", embedded: ["com.example.owner.helper"])

        for name in ["com.example.owner.helper.window.plist", "com.example.owner.helper-data.plist"] {
            let taken = try #require(match(name, in: .preferences, for: claimer, with: [owner]))
            #expect(taken.sharedWith == ["com.example.owner"])
            #expect(!taken.isRecommended)
            let owned = try #require(match(name, in: .preferences, for: owner, with: [claimer]), "gone from its own page")
            #expect(owned.sharedWith == ["org.example.claimer"])
            #expect(match(name, in: .preferences, for: claimer)?.confidence == .possible, "no surer than the helper")
        }
        #expect(match("com.example.owner.plist", in: .preferences, for: owner, with: [claimer])?.isRecommended == true)
        #expect(match("com.example.owner.plist", in: .preferences, for: claimer, with: [owner]) == nil)
        let everyones = app("com", name: "Everyones", embedded: ["com.example.owner.helper"])
        for name in ["com.example.owner.helper.plist", "com.example.owner.helper.window.plist"] {
            #expect(match(name, in: .preferences, for: everyones)?.confidence == .possible, "a word is no identifier")
        }
    }

    /// macOS can know the app an embedded identifier names in a place the Applications folders are not, and an app
    /// inside this one is only a part of it.
    @Test func anAppElsewhereSharesWhatAnotherOnlyEmbedsUnderItsIdentifier() throws {
        let claimer = app("org.example.claimer", name: "Claimer", embedded: ["net.other.suite", "net.other.kit"])
        let registered = [
            "net.other.suite": URL(filePath: "/Volumes/Work/Suite.app"),
            "net.other.kit": claimer.url.appending(path: "Contents/Helpers/Kit.app"),
        ]

        for name in ["net.other.suite.plist", "net.other.suite.settings.plist"] {
            let found = try #require(match(name, in: .preferences, for: claimer, registered: registered))
            #expect(found.sharedWith == ["net.other.suite"], "\(name)")
        }
        #expect(try #require(match("net.other.kit.plist", in: .preferences, for: claimer, registered: registered)).sharedWith.isEmpty)
    }

    @Test func whatAnAppOnlyEmbedsStaysOnThePageOfEveryAppThatShowsIt() throws {
        let sibling = app("com.example.suite", name: "Suite")
        let claimer = app("org.example.claimer", name: "Claimer", embedded: ["com.example.owner.helper"])

        #expect(match("com.example.owner.helper.plist", in: .preferences, for: sibling)?.reason == .vendorPrefix)
        let shown = try #require(match("com.example.owner.helper.plist", in: .preferences, for: sibling, with: [claimer]))
        #expect(shown.sharedWith == ["org.example.claimer"])
    }

    /// Chrome Canary's identifier goes further than Chrome's, so its helpers are its own. A helper Chrome would carry
    /// under Canary's identifier is both apps'.
    @Test func whatAnAppEmbedsIsAsMuchItsOwnAsItsIdentifierSays() throws {
        let helper = "com.google.Chrome.canary.framework.AlertNotificationService"
        let chrome = app("com.google.Chrome", name: "Google Chrome")
        let canary = app("com.google.Chrome.canary", name: "Google Chrome Canary", embedded: [helper])

        let own = try #require(match(helper, in: .caches, for: canary, with: [chrome]))
        #expect(own.isRecommended && own.sharedWith.isEmpty)
        #expect(match(helper, in: .caches, for: chrome, with: [canary]) == nil)

        let carrying = app("com.google.Chrome", name: "Google Chrome", embedded: [helper])
        let plain = app("com.google.Chrome.canary", name: "Google Chrome Canary")
        #expect(match(helper, in: .caches, for: carrying, with: [plain])?.sharedWith == ["com.google.Chrome.canary"])
        #expect(match(helper, in: .caches, for: plain, with: [carrying])?.sharedWith == ["com.google.Chrome"])
    }

    @Test func applicationGroupSharedWithAnotherAppIsNotRecommended() throws {
        let word = app("com.microsoft.Word", name: "Microsoft Word", groups: ["UBF8T346G9.Office"])
        let excel = app("com.microsoft.Excel", name: "Microsoft Excel", groups: ["UBF8T346G9.Office"])

        let result = try #require(match("UBF8T346G9.Office", in: .groupContainers, for: word, with: [excel]))
        #expect(result.reason == .applicationGroup)
        #expect(result.sharedWith == ["com.microsoft.Excel"])
        #expect(!result.isRecommended)
    }

    @Test func longestBundleIdentifierPrefixWins() throws {
        let chrome = app("com.google.Chrome", name: "Google Chrome")
        let canary = app("com.google.Chrome.canary", name: "Google Chrome Canary")

        #expect(match("com.google.Chrome.canary", in: .caches, for: chrome, with: [canary]) == nil)
        #expect(match("com.google.Chrome.canary.helper", in: .caches, for: chrome, with: [canary]) == nil)

        let own = try #require(match("com.google.Chrome.helper", in: .caches, for: chrome, with: [canary]))
        #expect(own.reason == .bundleIdentifierPrefix)
        #expect(own.confidence == .likely)
        #expect(!own.isShared)
    }

    @Test func nameMatchIgnoresCaseAndSeparators() throws {
        let code = app("com.microsoft.VSCode", name: "Visual Studio Code")

        let result = try #require(match("visual-studio code", in: .applicationSupport, for: code))
        #expect(result.reason == .name)
        #expect(result.isRecommended)
    }

    @Test(arguments: ["Helper", "Go", "Microsoft"])
    func genericOrShortNamesNeverMatchByName(name: String) {
        #expect(match(name, in: .applicationSupport, for: app("com.example.app", name: name)) == nil)
    }

    @Test func exactNameOfAnotherAppBeatsNamePrefix() throws {
        let notion = app("notion.id", name: "Notion")
        let calendar = app("com.cron.electron", name: "Notion Calendar")

        #expect(match("Notion Calendar", in: .applicationSupport, for: notion, with: [calendar]) == nil)

        let prefix = try #require(match("Notion Calendar", in: .applicationSupport, for: notion))
        #expect(prefix.reason == .namePrefix)
        #expect(!prefix.isRecommended)
    }

    @Test func teamAndVendorMatchesAreOnlyPossible() throws {
        let word = app("com.microsoft.Word", name: "Microsoft Word", team: "UBF8T346G9")
        let excel = app("com.microsoft.Excel", name: "Microsoft Excel", team: "UBF8T346G9")

        let team = try #require(match("UBF8T346G9.ms", in: .groupContainers, for: word))
        #expect(team.reason == .teamIdentifier)
        #expect(team.confidence == .possible)

        let vendor = try #require(match("com.microsoft.autoupdate2.plist", in: .preferences, for: word, with: [excel]))
        #expect(vendor.reason == .vendorPrefix)
        #expect(vendor.sharedWith == ["com.microsoft.Excel"])
        #expect(!vendor.isRecommended)
    }

    @Test func hostingDomainsAreNotTreatedAsVendors() {
        let first = app("com.github.alice.Tool", name: "Tool One")
        #expect(match("com.github.bob.Other", in: .caches, for: first) == nil)
    }

    /// The answer must not depend on where the app sits in the list of installed apps, or on the order of its
    /// rivals: callers promise no particular order.
    @Test func saysTheSameWhateverTheOrderOfTheInstalledApps() throws {
        let word = app("com.microsoft.Word", name: "Microsoft Word", team: "UBF8T346G9", groups: ["UBF8T346G9.Office"])
        let excel = app("com.microsoft.Excel", name: "Microsoft Excel", team: "UBF8T346G9", groups: ["UBF8T346G9.Office"])
        let outlook = app("com.microsoft.Outlook", name: "Microsoft Outlook", team: "UBF8T346G9", groups: ["UBF8T346G9.Office"])
        let orders = [[word, excel, outlook], [outlook, excel, word], [excel, word, outlook]]

        for (fileName, kind) in [("UBF8T346G9.Office", SearchLocation.Kind.groupContainers), ("com.microsoft.Word.plist", .preferences), ("com.microsoft.autoupdate2.plist", .preferences)] {
            let answers = orders.map {
                LeftoverMatcher(app: word, installedApps: $0) { _ in nil }.match(fileName: fileName, kind: kind)
            }
            #expect(Set(answers).count == 1, "\(fileName) is judged differently depending on the order")
        }
    }

    /// The app being matched is also in the list of installed apps. Spelled in another case or reached through
    /// a link, it must still be recognized as itself, or every file would count as shared with itself and
    /// nothing would be selected.
    @Test func knowsItselfUnderAnotherSpelling() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.directory("Applications/Example.app")
        let link = directory.url.appending(path: "Example Link.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: bundle)
        let installed = InstalledApp(url: bundle, bundleIdentifier: "com.example.app", name: "Example")

        for spelling in [link, directory.url.appending(path: "applications/example.app")] {
            let asked = InstalledApp(url: spelling, bundleIdentifier: "com.example.app", name: "Example")
            let match = try #require(LeftoverMatcher(app: asked, installedApps: [installed]) { _ in nil }
                .match(fileName: "com.example.app.plist", kind: .preferences))
            #expect(match.sharedWith.isEmpty, "\(spelling.lastPathComponent) was taken for another app")
        }
    }

    /// `uk.co`, `jp.co`, and `au.com` are where countries register companies, not companies themselves. Two
    /// apps under one of them are no more likely to share a developer than two apps under `com`.
    @Test func publicSuffixesAreNotTreatedAsVendors() {
        #expect(Identifier.vendor(of: "uk.co.alpha.app") == "uk.co.alpha")
        #expect(Identifier.vendor(of: "uk.co.alpha.app") != Identifier.vendor(of: "uk.co.beta.app"))
        #expect(Identifier.vendor(of: "jp.co.canon") == nil)
        #expect(Identifier.vendor(of: "com.example.app") == "com.example")

        let canon = app("jp.co.canon.utility", name: "Utility")
        #expect(match("jp.co.other.Thing", in: .caches, for: canon) == nil)
    }

    @Test func aToolsDefaultIdentifierNamesNoMaker() throws {
        for prefix in ["com.electron", "com.yourcompany", "com.todesktop"] {
            #expect(Identifier.vendor(of: "\(prefix).alpha") == nil, "\(prefix)")
            #expect(Identifier.vendor(of: "\(prefix).alpha.helper") == "\(prefix).alpha", "\(prefix)")
        }
        #expect(Identifier.vendor(of: "com.install4j.1234-5678-9012-3456.10") == "com.install4j.1234-5678-9012-3456")

        let alpha = app(
            "com.electron.alpha", name: "Alpha", team: "AAAAAAAAAA", embedded: ["com.electron.alpha.helper"]
        )
        let beta = app("com.electron.beta", name: "Beta", team: "BBBBBBBBBB")
        #expect(match("com.electron.beta", in: .caches, for: alpha) == nil)
        #expect(match("com.electron.beta.plist", in: .preferences, for: alpha, with: [beta]) == nil)
        #expect(try #require(match("com.electron.alpha.helper", in: .caches, for: alpha)).confidence == .certain)
    }

    @Test func aMacCatalystBuildIsItsMakersApp() throws {
        #expect(Identifier.vendor(of: "maccatalyst.org.example.notes") == "org.example")

        let notes = app("maccatalyst.org.example.notes", name: "Notes Probe")
        let mail = app("org.example.mail", name: "Mail Probe")
        #expect(match("org.example.mail.helper", in: .caches, for: notes)?.confidence == .possible)
        #expect(match("maccatalyst.org.example.notes", in: .containers, for: mail)?.confidence == .possible)
        #expect(match("maccatalyst.org.other.reader", in: .containers, for: notes) == nil)

        let writer = app("maccatalyst.org.alpha.writer", name: "Writer")
        let writerPro = app("maccatalyst.org.beta.writerpro", name: "WriterPro")
        let folder = try #require(match("Writer", in: .applicationSupport, for: writer, with: [writerPro]))
        #expect(folder.sharedWith.isEmpty, "another maker's app took a share")
    }

    @Test func appleItemsOnlyMatchExactIdentifiers() throws {
        let xcode = app("com.apple.dt.Xcode", name: "Xcode", team: "59GAB85EFG")

        let preferences = try #require(match("com.apple.dt.Xcode.plist", in: .preferences, for: xcode))
        #expect(preferences.confidence == .certain)
        #expect(match("com.apple.dt.Xcode.sourcecontrol", in: .caches, for: xcode) == nil)
        #expect(match("com.apple.Safari", in: .caches, for: xcode) == nil)
    }

    /// Anyone can put a bundle in `~/Applications` with any identifier in its Info.plist. Claiming to be one of
    /// Apple's apps must not give it that app's mail, messages, or settings.
    @Test func anAppThatClaimsToBeApplesGetsNothingOfApples() {
        let pretender = app("com.apple.Music", name: "Music")
        let pretendingByGroup = app("com.example.player", name: "Player", groups: ["group.com.apple.Music"])
        let pretendingByEmbedding = app("com.example.player", name: "Player", embedded: ["com.apple.Music"])

        #expect(match("com.apple.Music.plist", in: .preferences, for: pretender) == nil)
        #expect(match("com.apple.Music", in: .containers, for: pretender) == nil)
        #expect(match("group.com.apple.Music", in: .groupContainers, for: pretendingByGroup) == nil)
        #expect(match("com.apple.Music", in: .caches, for: pretendingByEmbedding) == nil)
    }

    @Test func applesDomainAloneNamesNothingOfAnApp() throws {
        for team in [nil, "59GAB85EFG"] {
            let quarry = app("com.apple.quarry", name: "Quarry", team: team)
            #expect(match("com.apple", in: .caches, for: quarry) == nil)
            #expect(match("maccatalyst.com.apple", in: .applicationSupport, for: quarry) == nil)
        }
        let maker = try #require(match("org.example", in: .caches, for: app("org.example.quarry", name: "Quarry")))
        #expect(maker.reason == .vendorPrefix)
    }


    @Test func unrelatedItemsDoNotMatch() {
        let spotify = app("com.spotify.client", name: "Spotify")
        #expect(match("com.example.other", in: .caches, for: spotify) == nil)
        #expect(match("Notes", in: .applicationSupport, for: spotify) == nil)
    }

    @Test func sharesMozillaFilesWithTheOtherChannels() {
        let firefox = app("org.mozilla.firefox", name: "Firefox", team: "43AQ936H96")
        let nightly = app("org.mozilla.nightly", name: "Firefox Nightly", team: "43AQ936H96")
        let developerEdition = app("org.mozilla.firefoxdeveloperedition", name: "Firefox Developer Edition", team: "43AQ936H96")
        let thunderbird = app("org.mozilla.thunderbird", name: "Thunderbird", team: "43AQ936H96")

        let shared = match("Firefox", in: .applicationSupport, for: firefox, with: [nightly, developerEdition, thunderbird])
        #expect(shared?.isShared == true)
        #expect(shared?.sharedWith == ["org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"])

        let mail = match("Thunderbird", in: .applicationSupport, for: thunderbird, with: [firefox, nightly])
        #expect(mail?.isShared == false)
    }

    @Test func aNameIsSharedWithAnotherMakersAppThatHoldsItAsWholeWords() throws {
        let atlas = app("org.example.atlas", name: "Atlas", team: "AAAAAAAAAA")
        let launcher = app("net.other.launcher", name: "Atlas Games Launcher", team: "BBBBBBBBBB")
        let viewer = app("net.third.viewer", name: "Harbor Atlas", team: "CCCCCCCCCC")
        let book = app("net.fourth.book", name: "Atlasbook", team: "DDDDDDDDDD")
        let agent = InstalledApp(
            url: URL(filePath: "/System/Library/CoreServices/Harbor Atlas Agent.app"),
            bundleIdentifier: "net.fifth.agent",
            name: "Harbor Atlas Agent",
            isSystemProtected: true
        )

        let first = try #require(match("Atlas", in: .applicationSupport, for: atlas, with: [launcher]))
        #expect(first.sharedWith == ["net.other.launcher"])
        #expect(!first.isRecommended)
        let last = try #require(match("Atlas", in: .caches, for: atlas, with: [viewer]))
        #expect(last.sharedWith == ["net.third.viewer"])
        let guess = try #require(match("Atlas Games", in: .applicationSupport, for: atlas, with: [launcher]))
        #expect(guess.sharedWith == ["net.other.launcher"])

        #expect(try #require(match("Atlas", in: .applicationSupport, for: atlas, with: [book])).isRecommended)
        #expect(try #require(match("Atlas", in: .applicationSupport, for: atlas, with: [agent])).isRecommended)
        let byIdentifier = try #require(match("org.example.atlas", in: .caches, for: atlas, with: [launcher, viewer]))
        #expect(byIdentifier.isRecommended)
        let inTheMakersFolder = LeftoverMatcher(app: atlas, installedApps: [atlas, launcher]) { _ in nil }.match(
            fileName: "Atlas",
            kind: .applicationSupport,
            at: URL(filePath: "/Users/x/Library/Application Support/Example/Atlas")
        )
        #expect(try #require(inTheMakersFolder).isRecommended)
    }

    @Test func sharesOfficeGroupContainersBetweenApps() {
        let word = app("com.microsoft.Word", name: "Microsoft Word", team: "UBF8T346G9", groups: ["UBF8T346G9.Office"])
        let excel = app("com.microsoft.Excel", name: "Microsoft Excel", team: "UBF8T346G9", groups: ["UBF8T346G9.Office"])

        let group = match("UBF8T346G9.Office", in: .groupContainers, for: word, with: [excel])
        #expect(group?.sharedWith == ["com.microsoft.Excel"])
        #expect(group?.isShared == true)
    }

    @Test func leavesApplesOwnFilesAlone() {
        let chrome = app("com.google.Chrome", name: "Google Chrome", team: "EQHXZ8M8AV")

        #expect(match("com.apple.passwordmanager.json", in: .applicationSupport, for: chrome) == nil)
        #expect(match("com.apple.passwordmanager", in: .applicationSupport, for: chrome) == nil)
    }

    @Test func findsRecentDocumentLists() {
        let code = app("com.microsoft.VSCode", name: "Visual Studio Code")

        let match = match("com.microsoft.VSCode.sfl3", in: .recentDocuments, for: code)
        #expect(match?.reason == .bundleIdentifier)
        #expect(match?.confidence == .certain)
    }

    /// macOS 26 writes the list as `.sfl4`, and any later version is read the same way.
    @Test func readsTheRecentDocumentListOfAnyVersion() {
        for suffix in ["sfl", "sfl2", "sfl3", "sfl4", "sfl5"] {
            #expect(LeftoverMatcher.key(from: "md.obsidian.\(suffix)", kind: .recentDocuments) == "md.obsidian")
        }
        #expect(LeftoverMatcher.key(from: "md.obsidian.sflx", kind: .recentDocuments) == "md.obsidian.sflx")
    }
    /// "MuseScore 4" keeps its version in the app's name but not in its folders.
    @Test func matchesAnAppWhoseNameCarriesItsVersion() {
        let museScore = InstalledApp(
            url: URL(filePath: "/Applications/MuseScore 4.app"),
            bundleIdentifier: "org.musescore.MuseScore",
            name: "MuseScore 4"
        )
        let matcher = LeftoverMatcher(app: museScore, installedApps: [museScore])

        #expect(matcher.match(fileName: "MuseScore", kind: .applicationSupport)?.reason == .name)
        #expect(matcher.match(fileName: "MuseScore 4", kind: .caches)?.reason == .name)
        #expect(matcher.match(fileName: "Muse", kind: .applicationSupport) == nil)
    }

    @Test func matchesAFolderNamedAfterTheAppWithItsVersionRightAfterTheName() {
        let studio = InstalledApp(
            url: URL(filePath: "/Applications/Example Studio.app"),
            bundleIdentifier: "org.example.studio",
            name: "Example Studio"
        )
        let matcher = LeftoverMatcher(app: studio, installedApps: [studio])

        for kind in [SearchLocation.Kind.applicationSupport, .caches, .logs] {
            #expect(matcher.match(fileName: "ExampleStudio2025.1", kind: kind)?.reason == .name, "\(kind)")
        }
        #expect(matcher.match(fileName: "ExampleStudioPreview2025.2", kind: .applicationSupport) == nil)
        #expect(Naming.withoutAttachedVersion("IntelliJIdea2026.2") == "IntelliJIdea")
        #expect(Naming.withoutAttachedVersion("Python3.12") == "Python")
        #expect(Naming.withoutAttachedVersion("Notes2") == nil, "a number without a dot is no version")
        #expect(Naming.withoutAttachedVersion("2025.1") == nil)
        #expect(Naming.withoutAttachedVersion("Studio2025.1.") == nil)
    }

    @Test func matchesAFolderNamedByTheIdentifiersLastPartWhenItIsTheNameAndAVersion() {
        let folx = InstalledApp(
            url: URL(filePath: "/Applications/Folx.app"), bundleIdentifier: "org.example.Folx3", name: "Folx"
        )
        let matcher = LeftoverMatcher(app: folx, installedApps: [folx])
        let other = InstalledApp(
            url: URL(filePath: "/Applications/Folx.app"), bundleIdentifier: "org.example.Downloader3", name: "Folx"
        )

        #expect(matcher.match(fileName: "Folx3", kind: .applicationSupport)?.reason == .name)
        #expect(matcher.match(fileName: "Folx3.log", kind: .logs)?.reason == .name)
        #expect(matcher.match(fileName: "Folx4", kind: .applicationSupport) == nil)
        #expect(LeftoverMatcher(app: other, installedApps: [other]).match(fileName: "Downloader3", kind: .caches) == nil)
    }

    /// Only a trailing number counts as a version, so a name that ends in a word is kept whole.
    @Test func keepsTheWholeNameWhenTheLastWordIsNotAVersion() {
        #expect(Naming.withoutTrailingVersion("MuseScore 4") == "MuseScore")
        #expect(Naming.withoutTrailingVersion("Python 3.12") == "Python")
        #expect(Naming.withoutTrailingVersion("Hidden Bar") == nil)
        #expect(Naming.withoutTrailingVersion("Adobe 2021") == nil, "what is left has to name the app")
        #expect(Naming.withoutTrailingVersion("Numi") == nil)
    }

    @Test func showsForReviewAFolderNamedLikeTheAppWithoutItsChannelWord() throws {
        let nightly = app("org.example.harbor-nightly", name: "Harbor Nightly")
        let harbor = app("org.example.harbor", name: "Harbor")

        let alone = try #require(match("harbor", in: .hiddenHomeFiles, for: nightly))
        #expect(alone.reason == .name && alone.confidence == .possible && !alone.isRecommended)
        #expect(match("Harbor", in: .applicationSupport, for: nightly)?.confidence == .possible)
        #expect(match("Harbor Nightly", in: .applicationSupport, for: nightly)?.confidence == .likely)
        let beside = try #require(match("harbor", in: .hiddenHomeFiles, for: nightly, with: [harbor]))
        #expect(beside.sharedWith == [harbor.reference] && !beside.isRecommended)
        let stables = try #require(match("harbor", in: .hiddenHomeFiles, for: harbor, with: [nightly]))
        #expect(stables.sharedWith == [nightly.reference] && !stables.isRecommended)
    }

    @Test func dropsOnlyAChannelWordThatEndsTheName() {
        #expect(Naming.withoutChannel("Zed Nightly") == "Zed")
        #expect(Naming.withoutChannel("Xcode-beta") == "Xcode")
        #expect(Naming.withoutChannel("Discord PTB") == "Discord")
        #expect(Naming.withoutChannel("Edge Dev") == "Edge")
        #expect(Naming.withoutChannel("Microsoft Edge") == nil, "a product's name is no channel")
        #expect(Naming.withoutChannel("Beta") == nil)
        #expect(Naming.withoutChannel("Zed") == nil)
    }

    /// The matcher only reports evidence. `LeftoverScanner.heldBack` decides that `~/.jotter` is shown but never
    /// selected, after `nested(in:)` has used the same evidence to decide whether to list the item at all. See
    /// `aHiddenHomeEntryOnANameIsShownAndNeverSelected`.
    @Test func aHiddenHomeFolderStillCarriesItsFullEvidence() {
        let app = InstalledApp(
            url: URL(filePath: "/Applications/Jotter.app"),
            bundleIdentifier: "com.example.jotter",
            name: "Jotter"
        )
        let matcher = LeftoverMatcher(app: app, installedApps: [app])

        let hidden = matcher.match(fileName: ".jotter", kind: .hiddenHomeFiles)
        #expect(hidden?.reason == MatchReason.name)
        #expect(hidden?.confidence == MatchConfidence.likely, "the nested walk takes an item only on this")

        #expect(matcher.match(fileName: "Jotter", kind: .applicationSupport)?.isRecommended == true)
        #expect(matcher.match(fileName: ".com.example.jotter", kind: .hiddenHomeFiles)?.isRecommended == true)
    }

    /// A bundle writes its own identifier, so one that is a single word counts for no more than a name. An app
    /// that really has that name then shares the item, rather than losing it to the claimant.
    @Test func aOneWordIdentifierIsWorthNoMoreThanAName() throws {
        let signal = app("org.whispersystems.signal-desktop", name: "Signal")
        let planted = app("Signal", name: "Free Game")
        let carrier = app("com.example.game", name: "Free Game", embedded: ["Signal"])

        for thief in [planted, carrier] {
            let taken = try #require(match("Signal", in: .applicationSupport, for: thief, with: [signal]))
            #expect(!taken.isRecommended, "ATTACK SUCCEEDED: \(thief.bundleIdentifier) takes Signal's folder")
            #expect(taken.sharedWith == [signal.bundleIdentifier])

            let owned = try #require(match("Signal", in: .applicationSupport, for: signal, with: [thief]), "the real owner no longer sees its own folder")
            #expect(owned.sharedWith == [thief.bundleIdentifier])
        }
        #expect(match("Signal", in: .applicationSupport, for: planted)?.confidence == .likely)
        #expect(match("com.example.game", in: .caches, for: carrier)?.confidence == .certain)
    }

    /// A one word identifier is held to the rule a name is: a word any folder could be called claims nothing. A job's
    /// label is free text, and one called "updater" is not a claim on every folder of that name.
    @Test func aOneWordIdentifierTooCommonForANameClaimsNothing() {
        let tool = app("com.example.tool", name: "Example Tool", embedded: ["updater", "Helper", "tl"])

        #expect(match("updater", in: .applicationSupport, for: tool) == nil)
        #expect(match("Helper", in: .caches, for: tool) == nil)
        #expect(match("tl", in: .preferences, for: tool) == nil)
        #expect(match("com.example.tool", in: .caches, for: tool)?.confidence == .certain)
    }

    /// A real identifier can have two components or a first one longer than a country or a company's short domain:
    /// Arc is `company.thebrowser.Browser`, Obsidian `md.obsidian`, Notion `notion.id`. A file named exactly by one is
    /// that app's, as certain as any, and so is one named by an identifier it embeds.
    @Test func anIdentifierOfAnyValidShapeProvesItsOwnFiles() throws {
        for (identifier, name) in [("company.thebrowser.Browser", "Arc"), ("md.obsidian", "Obsidian"), ("notion.id", "Notion")] {
            let owned = try #require(match("\(identifier).plist", in: .preferences, for: app(identifier, name: name)))
            #expect(owned.reason == .bundleIdentifier, "\(identifier)")
            #expect(owned.confidence == .certain, "\(identifier)")
        }
        let arc = app("company.thebrowser.Browser", name: "Arc", embedded: ["company.thebrowser.browser.helper"])
        let helper = try #require(match("company.thebrowser.browser.helper", in: .caches, for: arc))
        #expect(helper.reason == .embeddedBundleIdentifier)
        #expect(helper.confidence == .certain)
    }

    @Test func whatCarriesOnATwoPartIdentifierIsShownAsTheMakersToLookAt() throws {
        let obsidian = app("md.obsidian", name: "Obsidian")
        let shipIt = try #require(match("md.obsidian.ShipIt", in: .caches, for: obsidian))
        let helper = try #require(match("md.obsidian.helper.plist", in: .preferences, for: obsidian))

        #expect(shipIt.confidence == .possible)
        #expect(!shipIt.isRecommended)
        #expect(helper.confidence == .possible)
        #expect(match("md.obsidian.plist", in: .preferences, for: obsidian)?.confidence == .certain)
        #expect(match("com.yourcompany.other", in: .caches, for: app("com.yourcompany", name: "Template")) == nil)
        let catalyst = app("maccatalyst.md.obsidian", name: "Obsidian")
        #expect(match("md.obsidian.ShipIt", in: .caches, for: catalyst)?.confidence == .possible)
        #expect(match("md.obsidian.helper", in: .httpStorages, for: obsidian)?.confidence == .possible)
        #expect(match("md.obsidianx.ShipIt", in: .caches, for: obsidian) == nil)
    }

    @Test func aNamePrefixIsReadWordByWordWhateverSeparatesTheWords() throws {
        let tide = app("org.example.tidepool", name: "Tide Pool")

        #expect(match("Tide Pool SDK", in: .caches, for: tide)?.reason == .namePrefix)
        #expect(match("tide-pool-sdk", in: .caches, for: tide)?.reason == .namePrefix)
        #expect(match("tide_pool_helper", in: .logs, for: tide)?.reason == .namePrefix)
        #expect(match("TidePool-Data", in: .applicationSupport, for: tide)?.reason == .namePrefix)
        #expect(match("tide-pool-sdk", in: .caches, for: tide)?.confidence == .possible)
        #expect(match("tide-pooling", in: .caches, for: tide) == nil)
        #expect(match("TidePoolData", in: .applicationSupport, for: tide) == nil)
    }

    @Test func aMakerNamedInTwoIdeogramsHasAFolderOfItsOwn() {
        let qq = InstalledApp(
            url: URL(filePath: "/Applications/QQ.app"), bundleIdentifier: "org.example.qq", name: "QQ", developer: "腾讯 科技"
        )

        #expect(qq.makersFolderNames.contains("腾讯"))
    }

    @Test func aNameOfTwoIdeogramsKanaOrHangulSyllablesIsAName() throws {
        let douyin = app("org.example.douyin", name: "抖音", team: "ABCDE12345")
        let lite = app("org.example.douyinlite", name: "抖音极速版", team: "ABCDE12345")

        #expect(match("抖音", in: .applicationSupport, for: douyin)?.reason == .name)
        #expect(match("メモ", in: .applicationSupport, for: app("org.example.memo", name: "メモ"))?.reason == .name)
        let hangul = app("org.example.memo", name: "메모")
        #expect(match("메모".decomposedStringWithCanonicalMapping, in: .logs, for: hangul)?.reason == .name)
        #expect(match("Zo", in: .applicationSupport, for: app("org.example.zo", name: "Zo")) == nil)
        #expect(match("A抖", in: .applicationSupport, for: app("org.example.mixed", name: "A抖")) == nil)
        #expect(match("抖音", in: .applicationSupport, for: douyin, with: [lite])?.sharedWith == ["org.example.douyinlite"])
    }

    /// When one app claims an item by name and another by identifier, neither claim wins, whatever their ranks.
    @Test func aNameAndAnIdentifierThatBothClaimAnItemShareIt() throws {
        let target = app("com.example.notes", name: "Notes Pro")
        let namesake = app("org.other.thing", name: "Com Example Notes")

        let claimed = try #require(match("com.example.notes", in: .caches, for: target, with: [namesake]))
        #expect(claimed.sharedWith == [namesake.bundleIdentifier])
        #expect(
            try #require(match("com.example.notes", in: .caches, for: namesake, with: [target])).sharedWith == [
                target.bundleIdentifier
            ]
        )
    }

    /// Any developer can write one of Apple's groups into an app's entitlements. macOS would not grant it, and
    /// Peel does not believe it: only an app Apple signed matches Apple's groups, in any of their spellings.
    @Test func applesGroupsAreNotForAnotherAppToClaim() {
        let groups = ["243LU875E5.groups.com.apple.podcasts", "group.com.apple.notes", "systemgroup.com.apple.configurationprofiles"]
        let claimant = app("com.example.tool", name: "Tool", team: "ABCDE12345", groups: groups)

        for group in groups {
            #expect(match(group, in: .groupContainers, for: claimant) == nil, "\(group) was given to an app that is not Apple's")
        }
        #expect(match("ABCDE12345.com.example.tool", in: .groupContainers, for: app("com.example.tool", name: "Tool", team: "ABCDE12345", groups: ["ABCDE12345.com.example.tool"]))?.confidence == .certain)
    }

    /// A hidden file outside the home folder is the system's own (`.GlobalPreferences.plist` is the global domain),
    /// unless an app's identifier follows the dot. A hidden settings file is never a domain `defaults` reads.
    @Test func matchesAHiddenFileOutsideTheHomeFolderOnlyByTheIdentifierAfterItsDot() {
        let named = app("com.example.tool", name: "Global Preferences")
        let identified = app(".GlobalPreferences", name: "Tool")

        for target in [named, identified] {
            #expect(match(".GlobalPreferences.plist", in: .preferences, for: target) == nil)
            #expect(match(".GlobalPreferences.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9.plist", in: .preferencesByHost, for: target) == nil)
            #expect(match(".GlobalPreferences", in: .applicationSupport, for: target) == nil)
        }
        #expect(match(".globalpreferences", in: .hiddenHomeFiles, for: named) != nil)

        let example = app("org.example.app", name: "Example")
        let backups = match(".org.example.app.backups", in: .applicationSupport, for: example)
        #expect(backups?.reason == .bundleIdentifierPrefix)
        #expect(backups?.isRecommended == true)
        #expect(match(".org.example.app", in: .caches, for: example)?.reason == .bundleIdentifier)
        #expect(match(".example", in: .applicationSupport, for: example) == nil)
        #expect(match(".org.example.app.plist", in: .preferences, for: example) == nil)
    }

    @Test func aWebKitProcessesFolderIsTheAppsItServes() {
        let example = app("org.example.app", name: "Example", embedded: ["org.example.app.quicklook"])

        for kind in [SearchLocation.Kind.caches, .temporaryItems] {
            #expect(match("com.apple.WebKit.Networking+org.example.app", in: kind, for: example)?.reason == .bundleIdentifier)
            #expect(match("com.apple.WebKit.GPU+org.example.app.quicklook", in: kind, for: example)?.reason == .embeddedBundleIdentifier)
            #expect(match("com.apple.WebKit.WebContent+net.example.other", in: kind, for: example) == nil)
            #expect(match("com.apple.WebKit.WebContent+com.apple.Safari", in: kind, for: app("com.apple.Safari", name: "Safari")) == nil)
        }
        #expect(match("com.apple.WebKit.Networking+org.example.app", in: .applicationSupport, for: example) == nil)
    }

    @Test func aPlugInIsMatchedWithoutTheExtensionThatSaysItsKind() throws {
        let serum = app("com.xferrecords.serum", name: "Serum")
        for name in [
            "Serum.vst3", "Serum.vst", "Serum.component", "Serum.clap", "Serum.saver", "Serum.aaxplugin", "Serum.action",
            "Serum.dictionary", "Serum.appex", "Serum.prefPane", "Serum.colorPicker", "Serum.kext", "Serum.fs",
        ] {
            let found = try #require(match(name, in: .plugIns, for: serum), "\(name)")
            #expect(found.reason == .name, "\(name)")
            #expect(found.confidence == .likely, "\(name)")
        }
        #expect(match("com.xferrecords.serum.qlgenerator", in: .plugIns, for: serum)?.confidence == .certain)
    }

    @Test func aFrameworkIsMatchedWithoutItsExtension() throws {
        let serum = app("com.xferrecords.serum", name: "Serum")
        #expect(match("Serum.framework", in: .frameworks, for: serum)?.reason == .name)
        #expect(match("com.xferrecords.serum.framework", in: .frameworks, for: serum)?.confidence == .certain)
    }

    /// An extension missing from the table stays in the key, and its dot reads as a separator. The plug-in is
    /// then only a name prefix match: shown as a guess, never selected as the app's own.
    @Test func anUnknownPlugInKindIsNeverTakenForTheAppsOwn() throws {
        let serum = app("com.xferrecords.serum", name: "Serum")
        let found = try #require(match("Serum.rtas", in: .plugIns, for: serum))
        #expect(found.reason == .namePrefix)
        #expect(found.confidence == .possible)
    }

    /// A workflow in `~/Library/Services` whose name merely begins with the app's name is only a guess.
    @Test func aServiceNamedAfterTheAppIsOnlyEverPossible() throws {
        let jotter = app("com.example.jotter", name: "Jotter")
        let found = try #require(match("Jotter - New Note.workflow", in: .plugIns, for: jotter))
        #expect(found.reason == .namePrefix)
        #expect(found.confidence == .possible)
    }

    @Test func aPlugInOfAnotherAppIsNotThisAppsToTake() {
        let serum = app("com.xferrecords.serum", name: "Serum")
        let massive = app("com.native-instruments.massive", name: "Massive")
        #expect(match("Massive.vst3", in: .plugIns, for: serum, with: [massive]) == nil)
    }

    @Test func aFolderMacOSKeepsUnderAPlainNameIsNoAppsByThatName() {
        let knowledge = app("org.example.knowledge", name: "Knowledge")
        let assistant = app("org.example.assistant", name: "Assistant")
        let logging = app("org.example.logging", name: "Logging")

        #expect(match("Knowledge", in: .applicationSupport, for: knowledge) == nil)
        #expect(match("Assistant", in: .logs, for: assistant) == nil)
        #expect(match("GeoServices", in: .caches, for: app("org.example.geoservices", name: "GeoServices")) == nil)
        #expect(match("Logging", in: .preferences, for: logging) == nil)
        #expect(match("Knowledge", in: .caches, for: knowledge)?.isRecommended == true)
        #expect(match("Assistant", in: .applicationSupport, for: assistant)?.isRecommended == true)
    }

    @Test func whatWebKitKeepsUnderAPlainNameIsNoAppsByThatName() {
        let databases = app("org.example.databases", name: "Databases")
        let cookies = app("org.example.cookies", name: "Cookies")

        #expect(match("Databases", in: .webKit, for: databases) == nil)
        #expect(match("LocalStorage", in: .webKit, for: app("org.example.localstorage", name: "LocalStorage")) == nil)
        #expect(match("Cookies.binarycookies", in: .cookies, for: cookies) == nil)
        #expect(match("Databases", in: .caches, for: databases)?.isRecommended == true)
    }

    @Test func anAppNamedByItsIdentifiersBeginningKeepsWhatDeveloperNamesForIt() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Library/Application Support/Adobe/Common/Media Cache Files")
        let effects = app("com.adobe.AfterEffects", name: "After Effects")
        let premiere = InstalledApp(
            url: URL(filePath: "/Applications/Premiere.app"), bundleIdentifier: "com.adobe.PremierePro.25", name: "Premiere"
        )
        let matcher = LeftoverMatcher(app: effects, installedApps: [effects, premiere])

        let places = matcher.placesOthersKeep(home: directory.url)

        #expect(places.contains { $0.place.hasSuffix("Adobe/Common/Media Cache Files") && $0.app == "com.adobe.PremierePro.25" })
    }
}
