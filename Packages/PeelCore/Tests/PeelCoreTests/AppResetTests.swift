import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct AppResetTests {
    private func home(_ directory: borrowing TemporaryDirectory) -> SearchEnvironment {
        SearchEnvironment(homeDirectory: directory.url, rootDirectory: directory.url.appending(path: "root"))
    }

    /// An installed app for the tests. Every scan counts the apps macOS ships as other installed apps, so a
    /// fixture for one of them sits where the real app does, or the real app would share every file with it.
    private func app(_ bundleIdentifier: String = "com.example.app", name: String = "Example", at path: String? = nil) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: path ?? "/Applications/\(name).app"),
            bundleIdentifier: bundleIdentifier,
            name: name,
            // Only an app Apple signed can claim Apple's files, and these fixtures stand in for Apple's own apps.
            teamIdentifier: bundleIdentifier.hasPrefix("com.apple.") ? "59GAB85EFG" : nil
        )
    }

    @Test func offersACodeEditorsDataFolderOnlyWhileNoUnsavedFileOrLocalHistoryIsInside() async throws {
        let directory = try TemporaryDirectory()
        for name in ["Inkwell", "Slate"] {
            try directory.file("Library/Application Support/\(name)/User/globalStorage/storage.json", bytes: 4096)
        }
        try directory.file("Library/Application Support/Inkwell/User/History/-5c6d/entries.json", bytes: 4096)
        let editor = { (name: String) in
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app"), bundleIdentifier: "com.example.\(name.lowercased())",
                name: name,
                productFolders: ProductFolders.vsCodeFolders(in: ["nameShort": name, "dataFolderName": ".\(name.lowercased())"])
            )
        }
        let apps = [editor("Inkwell"), editor("Slate")]

        let held = await AppReset.prepare(apps[0], installedApps: apps, environment: home(directory))
        let free = await AppReset.prepare(apps[1], installedApps: apps, environment: home(directory))

        #expect(held.items(in: .appData).isEmpty)
        #expect(free.items(in: .appData).map(\.url.lastPathComponent) == ["Slate"])
        #expect(!free.suggestedSelection.contains { $0.lastPathComponent == "Slate" })
    }

    @Test func sortsWhatItFindsIntoSettingsWebDataAndAppData() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Saved Application State/com.example.app.savedState/data", bytes: 4096)
        try directory.file("Library/Caches/com.example.app/cache", bytes: 4096)
        try directory.file("Library/Cookies/com.example.app.binarycookies", bytes: 4096)
        try directory.file("Library/WebKit/com.example.app/site", bytes: 4096)
        try directory.file("Library/Application Support/com.example.app/notes.db", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(Set(reset.items(in: .settings).map(\.kind)) == [.preferences, .savedApplicationState, .caches])
        #expect(Set(reset.items(in: .webData).map(\.kind)) == [.cookies, .webKit])
        #expect(Set(reset.items(in: .appData).map(\.kind)) == [.applicationSupport])
        #expect(reset.suggestedSelection == Set(reset.items(in: .settings).map(\.url)))
        #expect(!reset.keepsAppData)
    }

    @Test func listsASettingsFileLockedInFinderAndNeverSelectsIt() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Caches/com.example.app/cache", bytes: 4096)
        let path = settings.path(percentEncoded: false)
        #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        defer { chflags(path, 0) }

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        let reasons = Dictionary(uniqueKeysWithValues: reset.items.map { ($0.kind, $0.whyNobodyCanMove) })
        #expect(reasons == [.preferences: .locked, .caches: nil])
        #expect(reset.suggestedSelection.map(\.lastPathComponent) == ["com.example.app"])
    }

    /// The confirmation names what a group costs only when something of that group is selected.
    @Test func tellsWhichGroupsASelectionReaches() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Cookies/com.example.app.binarycookies", bytes: 4096)
        try directory.file("Library/Application Support/com.example.app/notes.db", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let cookies = try #require(reset.items(in: .webData).first).url

        #expect(reset.groups(in: reset.suggestedSelection) == [.settings])
        #expect(reset.groups(in: reset.suggestedSelection.union([cookies])) == [.settings, .webData])
        #expect(reset.groups(in: []).isEmpty)
    }

    @Test func offersNothingForAnExcludedApp() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        let exclusions = Exclusions(bundleIdentifiers: ["com.example.app"])

        let reset = await AppReset.prepare(
            app(),
            installedApps: [app()],
            exclusions: exclusions,
            environment: home(directory)
        )

        #expect(reset.items.isEmpty)
        #expect(reset.suggestedSelection.isEmpty)
    }

    /// A reset makes an app forget its settings. Removing its launch agents or helpers would break it instead.
    @Test func leavesLaunchAgentsAndHelpersAlone() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/LaunchAgents/com.example.app.plist", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(reset.items.map(\.kind) == [.preferences])
        #expect(AppReset.group(for: .launchAgents) == nil)
        #expect(AppReset.group(for: .launchDaemons) == nil)
        #expect(AppReset.group(for: .privilegedHelperTools) == nil)
    }

    @Test func neverOffersTheDataOfMailMessagesNotesOrPhotos() async throws {
        let apps = ["com.apple.mail": "Mail", "com.apple.MobileSMS": "Messages", "com.apple.Notes": "Notes", "com.apple.Photos": "Photos"]
        for (identifier, name) in apps {
            let directory = try TemporaryDirectory()
            try directory.file("Library/Preferences/\(identifier).plist", bytes: 4096)
            try directory.file("Library/Application Support/\(identifier)/store.db", bytes: 4096)
            try directory.file("Library/Containers/\(identifier)/Data/everything", bytes: 4096)
            let subject = app(identifier, name: name, at: "/System/Applications/\(name).app")

            let reset = await AppReset.prepare(subject, installedApps: [subject], environment: home(directory))

            #expect(reset.keepsAppData)
            #expect(reset.items(in: .appData).isEmpty, "\(identifier) offered its data")
            #expect(reset.leftWhole.isEmpty, "What Stays says it already")
            #expect(reset.items(in: .settings).map(\.kind) == [.preferences])
        }
    }

    /// A file shared with another installed app is never part of this app's reset.
    @Test func skipsAnythingSharedWithAnotherInstalledApp() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Application Support/Vendor/shared.db", bytes: 4096)
        let first = InstalledApp(
            url: URL(filePath: "/Applications/First.app"),
            bundleIdentifier: "com.vendor.first",
            name: "Vendor",
            teamIdentifier: "ABCDE12345"
        )
        let second = InstalledApp(
            url: URL(filePath: "/Applications/Second.app"),
            bundleIdentifier: "com.vendor.second",
            name: "Vendor",
            teamIdentifier: "ABCDE12345"
        )

        let reset = await AppReset.prepare(first, installedApps: [first, second], environment: home(directory))
        #expect(reset.items.isEmpty)
    }

    /// Every copy of an app writes the same settings, and a reset quits them all first, so another copy keeps
    /// nothing out of it. Another app's claim does.
    @Test func anotherCopyOfTheAppKeepsNothingOutOfAReset() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        let copy = app(at: "/Users/x/Downloads/Example.app")

        let reset = await AppReset.prepare(app(), installedApps: [app(), copy], environment: home(directory))

        #expect(reset.items.map(\.kind) == [.preferences])
    }

    /// A container holds settings next to the user's documents, so it is opened up rather than offered whole.
    @Test func opensAContainerUpAndLeavesTheUsersWorkInsideItAlone() async throws {
        let directory = try TemporaryDirectory()
        let container = try directory.directory("Library/Containers/com.example.app")
        try directory.file("Library/Containers/com.example.app/Data/Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Library/Caches/cache", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Library/Cookies/jar", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Library/Application Support/store.db", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Library/Autosave Information/draft", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Documents/report.pages", bytes: 4096)
        try directory.file("Library/Preferences/com.apple.security.plist", bytes: 4096)
        try FileManager.default.createSymbolicLink(
            at: container.appending(path: "Data/Library/Preferences/com.apple.security.plist"),
            withDestinationURL: directory.url.appending(path: "Library/Preferences/com.apple.security.plist")
        )
        // A folder `containerFolders` lists, as a link back out to the home folder, which is how a container holds
        // what it shares. It has to be a listed folder, or the test would pass without checking the link.
        try directory.directory("Library/Logs")
        try FileManager.default.createSymbolicLink(
            at: container.appending(path: "Data/Library/Logs"),
            withDestinationURL: directory.url.appending(path: "Library/Logs")
        )
        try directory.file("Library/Containers/com.example.app/Data/Library/Preferences/com.example.appother.plist", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Library/SyncedPreferences/com.example.app.plist", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let names = Set(reset.items.map(\.url.lastPathComponent))

        #expect(names.contains("com.example.app.plist"))
        #expect(names.contains("Caches"))
        #expect(names.contains("Cookies"))
        #expect(!names.contains("Application Support"), "the app's own store inside the container was offered")
        #expect(!names.contains("Documents"), "the user's documents were offered")
        #expect(!names.contains("Autosave Information"), "unsaved work was offered")
        #expect(!names.contains("Logs"), "a symlink out of the container was offered")
        #expect(!names.contains("com.example.appother.plist"), "a name that only starts the same was offered")
        #expect(!reset.items.contains { $0.url.path(percentEncoded: false).contains("SyncedPreferences") }, "the local side of iCloud's key-value store was offered")
        #expect(!names.contains("com.apple.security.plist"), "a shared system preference was offered")
        #expect(!names.contains("com.example.app"), "the whole container was offered")
        #expect(reset.items.allSatisfy { $0.kind != .containers })
        #expect(!reset.needsFullDiskAccess)
    }

    @Test(.permissionsHold) func aContainerWhoseDocumentsItCouldNotSeeStillHasItsSettingsOffered() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Containers/com.example.app/Data/Library/Caches/cache", bytes: 4096)
        try directory.directory("Library/Containers/com.example.app/Data/Documents")
        try directory.setPermissions(0, of: "Library/Containers/com.example.app/Data/Documents")
        defer { try? directory.setPermissions(0o755, of: "Library/Containers/com.example.app/Data/Documents") }

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(reset.items.map(\.url.lastPathComponent) == ["Caches"])
    }

    @Test(.permissionsHold) func saysThatMacOSKeptPeelOutOfWhatItWouldOffer() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Group Containers/com.example.app/state.db")
        let closed = try directory.directory("Library/Group Containers/com.example.app")
        try directory.setPermissions(0, of: "Library/Group Containers/com.example.app")
        defer { try? directory.setPermissions(0o755, of: "Library/Group Containers/com.example.app") }
        func reset(with access: AccessState) async -> AppReset {
            await FullDiskAccess.$listing.withValue(FullDiskAccess.keeping([closed], closedWith: access)) {
                await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
            }
        }

        let (missing, granted) = await (reset(with: .missing), reset(with: .granted))
        #expect(missing.needsFullDiskAccess && missing.items.map(\.kind) == [.preferences])
        #expect(!granted.needsFullDiskAccess && granted.staysClosedWithFullDiskAccess)
        let onlyByPermissions = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        #expect(!onlyByPermissions.needsFullDiskAccess && !onlyByPermissions.staysClosedWithFullDiskAccess)
    }

    /// A wallet can keep its keys in its container's `Caches`, as BlueWallet does. A reset still clears the settings
    /// beside them, with documents in the container or without, and never offers the folder that holds the keys.
    @Test func neverOffersAFolderInAContainerThatHoldsAWallet() async throws {
        for hasDocuments in [false, true] {
            let directory = try TemporaryDirectory()
            let blueWallet = app("io.bluewallet.bluewallet", name: "BlueWallet")
            try directory.file("Library/Containers/io.bluewallet.bluewallet/Data/Library/Caches/keyvalue.realm", bytes: 4096)
            try directory.file("Library/Containers/io.bluewallet.bluewallet/Data/Library/Cookies/jar", bytes: 4096)
            if hasDocuments {
                try directory.file("Library/Containers/io.bluewallet.bluewallet/Data/Documents/export.pdf", bytes: 4096)
            }

            let reset = await AppReset.prepare(blueWallet, installedApps: [blueWallet], environment: home(directory))
            let names = Set(reset.items.map(\.url.lastPathComponent))

            #expect(names.contains("Cookies"), "the settings beside the wallet were not offered")
            #expect(!names.contains("Caches"), "the folder holding the wallet was offered")
        }
    }

    @Test func keepsTheDataInsideAContainerWhenTheAppIsOneOfTheFour() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Containers/com.apple.Notes/Data/Library/Preferences/com.apple.Notes.plist", bytes: 4096)
        try directory.file("Library/Containers/com.apple.Notes/Data/Library/Application Support/NoteStore.sqlite", bytes: 4096)
        let notes = app("com.apple.Notes", name: "Notes", at: "/System/Applications/Notes.app")

        let reset = await AppReset.prepare(notes, installedApps: [notes], environment: home(directory))

        #expect(reset.items(in: .appData).isEmpty)
        #expect(reset.items(in: .settings).map(\.url.lastPathComponent) == ["com.apple.Notes.plist"])
        #expect(reset.keepsAppData)
    }

    @Test func movesOnlyWhatIsSelected() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Caches/com.example.app/cache", bytes: 4096)
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let settings = try #require(reset.items.first { $0.kind == .preferences }).url

        #expect(reset.selected(reset.suggestedSelection).count == 2)
        #expect(reset.selected([settings, URL(filePath: "/somewhere/else")]) == [settings])
        #expect(reset.size(of: reset.suggestedSelection) == reset.size(of: Set(reset.items.map(\.url))))
    }

    /// A reset ends in `defaults delete`, so it takes only what is certainly this app's. A name is not enough,
    /// since "Yarn" or "Pip" can also be a tool's, and neither is an identifier that only starts with the app's.
    @Test func aNameIsNotEnoughForAReset() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Preferences/Example.plist", bytes: 4096)
        try directory.file("Library/Caches/Example/blob", bytes: 4096)
        try directory.file("Library/Caches/com.example.app.unlisted/blob", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(Set(reset.items.map(\.url.lastPathComponent)) == ["com.example.app.plist"])
    }

    /// A reset clears what the app makes again and nothing that may exist nowhere else: a folder in a container that
    /// holds a wallet or a repository is never offered, as the uninstall holds such a folder back. The container is
    /// looked into because it is held back only for the documents in it.
    @Test func aFolderInAContainerHoldingAWalletOrARepositoryIsNotOffered() async throws {
        let directory = try TemporaryDirectory()
        let library = "Library/Containers/com.example.app/Data/Library"
        try directory.file("Library/Containers/com.example.app/Data/Documents/letter.txt", bytes: 4096)
        try directory.file("\(library)/Caches/coin/wallet.dat", bytes: 4096)
        try directory.file("\(library)/Logs/mirror/.git/HEAD", bytes: 4096)
        try directory.file("\(library)/WebKit/site", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(reset.items.map(\.url.lastPathComponent) == ["WebKit"])
    }

    /// A folder in a container that did not answer in time is not known to hold only what the app makes again, so a
    /// reset does not offer it: it is not read as empty, and nothing unknown is selected.
    @Test func aFolderInAContainerThatDidNotAnswerInTimeIsNotOffered() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Containers/com.example.app/Data/Library/Caches/cache", bytes: 400_000)
        try directory.file("Library/Containers/com.example.app/Data/Library/Logs/app.log", bytes: 4096)

        let reset = await AppReset.prepare(
            app(),
            installedApps: [app()],
            exclusions: .none,
            environment: home(directory)
        ) { url in
            url.lastPathComponent == "Caches" ? nil : await FileSize.contents(of: url)
        }

        #expect(reset.items.map(\.url.lastPathComponent) == ["Logs"])
        #expect(reset.size(of: reset.suggestedSelection).isComplete)
        #expect(reset.size(of: reset.suggestedSelection).known >= 4096)
    }

    /// BBEdit keeps its notes and unsaved documents somewhere in its container, so nothing in it is offered, whatever
    /// else holds the container back.
    @Test func nothingInAContainerKeptWholeForTheWorkInItIsOfferedBesideDocuments() async throws {
        let directory = try TemporaryDirectory()
        let bbedit = app("com.barebones.bbedit", name: "BBEdit")
        let library = "Library/Containers/com.barebones.bbedit/Data/Library"
        try directory.file("Library/Containers/com.barebones.bbedit/Data/Documents/notes.txt", bytes: 4096)
        try directory.file("\(library)/Caches/cache", bytes: 4096)
        try directory.file("\(library)/Preferences/com.barebones.bbedit.plist", bytes: 4096)

        let reset = await AppReset.prepare(bbedit, installedApps: [bbedit], environment: home(directory))

        #expect(reset.items.map(\.url.lastPathComponent).isEmpty)
        #expect(reset.leftWhole.map(\.url.lastPathComponent) == ["com.barebones.bbedit"])
        #expect(reset.leftWhole.first?.why == .holdsWorkMadeWithTheApp)
        #expect(reset.leftWhole.first?.size ?? 0 > 0)
    }

    @Test func aContainerLeftWholeCanNeverBeSelected() async throws {
        let directory = try TemporaryDirectory()
        let chat = app("com.tencent.xinWeChat", name: "WeChat")
        try directory.file("Library/Containers/com.tencent.xinWeChat/Data/Documents/messages.db", bytes: 4096)
        try directory.file("Library/Preferences/com.tencent.xinWeChat.plist", bytes: 4096)

        let reset = await AppReset.prepare(chat, installedApps: [chat], environment: home(directory))
        let container = try #require(reset.leftWhole.first)

        #expect(container.why == .holdsMessageHistory)
        #expect(!reset.selectable.contains(container.url) && !reset.suggestedSelection.contains(container.url))
        #expect(reset.selected([container.url]).isEmpty, "a reset never moves a whole container")
        #expect(reset.items.map(\.kind) == [.preferences])
    }

    @Test func aFolderInAContainerHoldingBackupsOrAVirtualMachineIsNotOffered() async throws {
        let directory = try TemporaryDirectory()
        let library = "Library/Containers/com.example.app/Data/Library"
        try directory.file("Library/Containers/com.example.app/Data/Documents/letter.txt", bytes: 4096)
        try directory.file("\(library)/Caches/Backups/save.dat", bytes: 4096)
        try directory.file("\(library)/Logs/machine.utm/disk.img", bytes: 4096)
        try directory.file("\(library)/WebKit/site", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(reset.items.map(\.url.lastPathComponent) == ["WebKit"])
    }

    /// `KeptOnlyHere.reason(for:)` answers for what is at or inside a place, so a place deeper inside a folder a reset
    /// takes from a container would go with that folder.
    @Test func noPlaceKeptOnlyHereSitsDeeperInsideAFolderAResetTakesFromAContainer() {
        let taken = AppReset.containerFolders.map { $0.path.lowercased().split(separator: "/") }
        for place in KeptOnlyHere.places where place.folder.hasPrefix("Library/Containers/") {
            let inside = (place.inside ?? "").lowercased().split(separator: "/")
            let holder = taken.first { inside.count > $0.count && inside.starts(with: $0) }
            #expect(holder == nil, "\(place.folder) keeps \(place.inside ?? "") inside what a reset takes")
        }
    }

    @Test func neverOffersAFolderWhereABrowserItDoesNotKnowSavedPasswords() async throws {
        let directory = try TemporaryDirectory()
        for name in ["reef", "shoal"] {
            let library = "Library/Containers/org.example.\(name)/Data/Library"
            try directory.file("Library/Application Support/org.example.\(name)/Default/Login Data", bytes: 4096)
            try directory.file("Library/Preferences/org.example.\(name).plist", bytes: 4096)
            try directory.file("\(library)/Caches/Default/Login Data", bytes: 4096)
            try directory.file("\(library)/Logs/app.log", bytes: 4096)
        }
        let app = { (name: String, opensWebPages: Bool) in
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app"), bundleIdentifier: "org.example.\(name)", name: name,
                opensWebPages: opensWebPages
            )
        }
        let apps = [app("reef", true), app("shoal", false)]

        let browser = await AppReset.prepare(apps[0], installedApps: apps, environment: home(directory))
        let player = await AppReset.prepare(apps[1], installedApps: apps, environment: home(directory))

        #expect(Set(browser.items.map(\.kind)) == [.preferences, .logs])
        #expect(Set(player.items.map(\.kind)) == [.preferences, .logs, .applicationSupport, .caches])
    }

    @Test func aResetLooksInsideNoContainerTheWholeOfWhichMayKeepWhatExistsOnlyHere() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let root = URL(filePath: "/", directoryHint: .isDirectory)
        func looksInside(_ identifier: String) -> Bool {
            AppReset.whyLeftWhole(
                home.appending(path: "Library/Containers/\(identifier)"), home: home, root: root
            ) == nil
        }
        #expect(!looksInside("io.ente.auth.mac"))
        #expect(!looksInside("com.barebones.bbedit"))
        #expect(!looksInside("com.tencent.xinWeChat"))
        #expect(looksInside("com.goodsnooze.MacWhisper"))
        #expect(looksInside("com.wearezeta.zclient.mac"))
        #expect(looksInside("chat.delta.desktop.electron"))
        #expect(looksInside("com.moneymoney-app.retail"))
        #expect(looksInside("com.example.app"))
    }

    /// MacWhisper keeps its transcripts in its container's Application Support, so a reset still clears the settings
    /// and caches beside them.
    @Test func aContainerHeldBackForWhatItKeepsOnlyHereStillHasItsSettingsOffered() async throws {
        let directory = try TemporaryDirectory()
        let macWhisper = app("com.goodsnooze.MacWhisper", name: "MacWhisper")
        let library = "Library/Containers/com.goodsnooze.MacWhisper/Data/Library"
        try directory.file("\(library)/Application Support/MacWhisper/transcripts.db", bytes: 4096)
        try directory.file("\(library)/Caches/cache", bytes: 4096)
        try directory.file("\(library)/Preferences/com.goodsnooze.MacWhisper.plist", bytes: 4096)

        let reset = await AppReset.prepare(macWhisper, installedApps: [macWhisper], environment: home(directory))

        #expect(Set(reset.items.map(\.url.lastPathComponent)) == ["Caches", "com.goodsnooze.MacWhisper.plist"])
    }

    /// A reset never takes code macOS loads, even a plug-in that is certainly the app's.
    @Test func neverClearsAPlugIn() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/QuickLook/Example.qlgenerator/Contents/Info.plist", bytes: 4096)
        try directory.file("Library/Audio/Plug-Ins/VST3/Example.vst3/Contents/Info.plist", bytes: 4096)

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(reset.items.map(\.url.lastPathComponent) == ["com.example.app.plist"])
        #expect(AppReset.group(for: .plugIns) == nil)
    }

    private func service(in directory: borrowing TemporaryDirectory) throws -> TrashService {
        let trash = try directory.directory("Trash")
        return TrashService(environment: home(directory)) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
    }

    @Test func aResetCopiesTheSettingsThenMovesTheSelectionAndResetsThePermissionsAsked() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Caches/com.example.app/cache", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let copy = try directory.directory("Copy")
        let asked = Mutex<[String]>([])

        let outcome = await reset.run(
            reset.suggestedSelection,
            resettingPrivacy: true,
            through: try service(in: directory),
            isOpen: { false },
            save: { _ in .saved(copy) },
            resetPrivacy: { app in
                asked.withLock { $0.append(app.bundleIdentifier ?? "") }
                return .reset
            }
        )

        #expect(outcome.stop == nil)
        #expect(outcome.result.trashed.count == 2)
        #expect(outcome.askedToMove == 2)
        #expect(outcome.clearedSettings)
        #expect(outcome.settingsToPutBack == copy)
        #expect(outcome.privacy == .reset)
        #expect(asked.withLock { $0 } == ["com.example.app"])
        #expect(settings.isMissing)
    }

    @Test func aResetLeavesWhatAFolderOnItsWayNowLeadsElsewhereFor() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Application Support/Holder/com.example.app/notes.db", bytes: 4096)
        try directory.file("Library/Containers/com.example.app/Data/Library/Caches/cache", bytes: 4096)
        let elsewhere = try directory.file("Elsewhere/Holder/com.example.app/other.db", bytes: 4096)
        let otherCache = try directory.file("Elsewhere/Data/Library/Caches/cache", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let moving = Set(reset.items.map(\.url).filter { ["com.example.app", "Caches"].contains($0.lastPathComponent) })
        try #require(moving.count == 2)
        for name in ["Library/Application Support/Holder", "Library/Containers/com.example.app/Data"] {
            let folder = directory.url.appending(path: name)
            try FileManager.default.moveItem(at: folder, to: directory.url.appending(path: "Aside \(folder.lastPathComponent)"))
            try FileManager.default.createSymbolicLink(
                at: folder, withDestinationURL: directory.url.appending(path: "Elsewhere/\(folder.lastPathComponent)")
            )
        }

        let outcome = await reset.run(
            moving, resettingPrivacy: false, through: try service(in: directory), isOpen: { false },
            save: { _ in .nothingToSave }, resetPrivacy: { _ in .reset }
        )

        #expect(outcome.result.trashed.isEmpty)
        #expect(outcome.result.failures.map(\.reason) == [.linkOnTheWay, .linkOnTheWay])
        #expect(elsewhere.isThere && otherCache.isThere)
    }

    @Test func offersNothingInAContainerReachedThroughALink() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Library/Containers/com.example.app")
        try directory.file("Elsewhere/Data/Library/Caches/cache", bytes: 4096)
        try directory.file("Elsewhere/Data/Library/Preferences/com.example.app.plist", bytes: 4096)
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "Library/Containers/com.example.app/Data"),
            withDestinationURL: directory.url.appending(path: "Elsewhere/Data")
        )

        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))

        #expect(reset.items.isEmpty)
    }

    @Test func aResetMovesNothingWhenTheSettingsCouldNotBeCopied() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let asked = Mutex(false)

        let outcome = await reset.run(
            reset.suggestedSelection,
            resettingPrivacy: true,
            through: try service(in: directory),
            isOpen: { false },
            save: { _ in .failed(.noAnswer(domain: "com.example.app")) },
            resetPrivacy: { _ in
                asked.withLock { $0 = true }
                return .reset
            }
        )

        #expect(outcome.stop == .settingsNotSaved(.noAnswer(domain: "com.example.app")))
        #expect(outcome.result.trashed.isEmpty)
        #expect(!asked.withLock { $0 })
        #expect(settings.isThere)
    }

    @Test func aResetMovesNothingWhenTheAppOpenedWhileItsSettingsWereCopied() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let copy = try directory.directory("Copy")
        let asked = Mutex(false)

        let outcome = await reset.run(
            reset.suggestedSelection,
            resettingPrivacy: true,
            through: try service(in: directory),
            isOpen: { true },
            save: { _ in .saved(copy) },
            resetPrivacy: { _ in
                asked.withLock { $0 = true }
                return .reset
            }
        )

        #expect(outcome.stop == .appOpened)
        #expect(outcome.backup == nil && !copy.isThere, "a copy stood in Saved Settings for a reset that didn't happen")
        #expect(outcome.result.trashed.isEmpty)
        #expect(!asked.withLock { $0 })
        #expect(settings.isThere)
    }

    @Test func aResetLeavesThePermissionsAloneUnlessAsked() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("Library/Caches/com.example.app/cache", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let asked = Mutex(false)

        let outcome = await reset.run(
            reset.suggestedSelection,
            resettingPrivacy: false,
            through: try service(in: directory),
            isOpen: { false },
            save: { _ in .nothingToSave },
            resetPrivacy: { _ in
                asked.withLock { $0 = true }
                return .reset
            }
        )

        #expect(outcome.result.trashed.count == 1)
        #expect(outcome.privacy == nil)
        #expect(!asked.withLock { $0 })
        #expect(!outcome.clearedSettings)
        #expect(outcome.settingsToPutBack == nil)
    }

    @Test func aResetStartsNothingWhileEveryMoveWouldBeRefused() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let history = try directory.directory("Library/Application Support/Peel/removals.json")
        let environment = home(directory)
        let trash = try directory.directory("Trash")
        let services: [(TrashService, TrashFailure.Reason)] = [
            (.unreadable(because: nil), nil, .guarded(.exclusionsNotKnown)),
            (.notYetRead, nil, .guarded(.exclusionsNotKnown)),
            (.none, RemovalJournal(beside: history), .historyUnreadable),
        ].map { exclusions, journal, reason in
            let service = TrashService(environment: environment, exclusions: exclusions, journal: journal) { url in
                let destination = trash.appending(path: url.lastPathComponent)
                try FileManager.default.moveItem(at: url, to: destination)
                return destination
            }
            return (service, reason)
        }

        for (service, reason) in services {
            let steps = Mutex<[String]>([])
            let outcome = await reset.run(
                reset.suggestedSelection,
                resettingPrivacy: true,
                through: service,
                isOpen: { false },
                save: { _ in
                    steps.withLock { $0.append("copy") }
                    return .nothingToSave
                },
                resetPrivacy: { _ in
                    steps.withLock { $0.append("privacy") }
                    return .reset
                }
            )

            #expect(outcome.stop == .removalsHeld(reason))
            #expect(steps.withLock { $0 }.isEmpty)
        }
        #expect(settings.isThere)
    }

    @Test func aResetOfAnAppExcludedSinceItsScanTakesNoStep() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let trash = try directory.directory("Trash")
        let service = TrashService(
            environment: home(directory),
            exclusions: Exclusions(bundleIdentifiers: ["com.example.app"])
        ) { url in
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }
        let steps = Mutex<[String]>([])

        let outcome = await reset.run(
            reset.suggestedSelection,
            resettingPrivacy: true,
            through: service,
            isOpen: { false },
            save: { _ in
                steps.withLock { $0.append("copy") }
                return .nothingToSave
            },
            resetPrivacy: { _ in
                steps.withLock { $0.append("privacy") }
                return .reset
            }
        )

        #expect(outcome.stop == .removalsHeld(.guarded(.excluded)))
        #expect(steps.withLock { $0 }.isEmpty)
        #expect(settings.isThere)
    }

    @Test func aResetOffersItsCopyBackOnlyOnceItClearedTheSettings() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("Library/Preferences/com.example.app.plist", bytes: 4096)
        try directory.file("Library/Caches/com.example.app/cache", bytes: 4096)
        let reset = await AppReset.prepare(app(), installedApps: [app()], environment: home(directory))
        let copy = try directory.directory("Copy")
        let trash = try directory.directory("Trash")
        let refusingTheSettings = TrashService(environment: home(directory)) { url in
            guard url.pathExtension != "plist" else { throw CocoaError(.fileWriteNoPermission) }
            let destination = trash.appending(path: url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: destination)
            return destination
        }

        let outcome = await reset.run(
            reset.suggestedSelection,
            resettingPrivacy: false,
            through: refusingTheSettings,
            isOpen: { false },
            save: { _ in .saved(copy) },
            resetPrivacy: { _ in .reset }
        )

        #expect(outcome.result.trashed.count == 1)
        #expect(outcome.backup == copy)
        #expect(!outcome.clearedSettings)
        #expect(outcome.settingsToPutBack == nil)
        #expect(settings.isThere)
    }
}
