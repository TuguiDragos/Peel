import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct AppExtensionsTests {
    @Test func knowsAnExtensionMacOSRunsForAnAppInsideAnother() {
        func installed(for place: String?) -> AppExtension {
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: .on, teamIdentifier: nil, reportedState: nil, installedFor: place
            )
        }

        #expect(installed(for: "/Applications/Example.app/Contents/Resources/Inner.app").isForAnAppInsideAnother)
        #expect(!installed(for: "/Applications/Example.app").isForAnAppInsideAnother)
        #expect(!installed(for: nil).isForAnAppInsideAnother)
    }

    @Test func eachExtensionIsTurnedOnAndOffWhereItsPointSays() {
        func extensionOf(_ point: String?, kind: AppExtension.Kind = .appExtension) -> AppExtension {
            AppExtension(
                identifier: "org.example.app.part", name: "Part", kind: kind, point: point, owner: "App", url: nil,
                election: .asItCame, teamIdentifier: nil, reportedState: nil
            )
        }

        #expect(extensionOf("com.apple.FinderSync").turnedOnAndOffIn == .systemSettings)
        #expect(extensionOf(nil, kind: .systemExtension).turnedOnAndOffIn == .systemSettings)
        #expect(extensionOf("com.apple.Safari.extension").turnedOnAndOffIn == .safari)
        #expect(extensionOf("com.apple.Safari.web-extension").turnedOnAndOffIn == .safari)
        #expect(extensionOf("com.apple.Safari.content-blocker").turnedOnAndOffIn == .safari)
        #expect(extensionOf("com.apple.widgetkit-extension").turnedOnAndOffIn == .widgetGallery)
        #expect(extensionOf("com.apple.intents-service").turnedOnAndOffIn == .nowhere)
        #expect(extensionOf("com.apple.appintents-extension").turnedOnAndOffIn == .nowhere)
        #expect(extensionOf("com.apple.intents-ui-service").turnedOnAndOffIn == .nowhere)
        #expect(
            extensionOf("com.apple.authentication-services-credential-provider-ui").turnedOnAndOffIn
                == .autoFillSettings
        )
        #expect(extensionOf("com.apple.email.extension").turnedOnAndOffIn == .mail)
        #expect(extensionOf("com.apple.usernotifications.service").turnedOnAndOffIn == .unlisted)
        #expect(extensionOf("org.example.point").turnedOnAndOffIn == .unlisted)
        #expect(extensionOf(nil).turnedOnAndOffIn == .unlisted)
    }

    @Test func readsAnExtensionsNameAgainAfterAnUpdate() throws {
        let directory = try TemporaryDirectory()
        let appex = try directory.directory("Example.app/Contents/PlugIns/Share.appex")
        let info: [String: Any] = ["CFBundleIdentifier": "org.example.share", "CFBundleName": "Share"]
        func write(_ value: [String: Any], to path: String) throws {
            try directory.file(
                "Example.app/Contents/PlugIns/Share.appex/Contents/\(path)",
                contents: PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0)
            )
        }
        func named(_ name: String) throws -> String {
            try write(["CFBundleDisplayName": name], to: "Resources/en.lproj/InfoPlist.strings")
            return AppExtensions.name(of: appex, info: info)
        }
        try write(info, to: "Info.plist")

        #expect(try named("Old Share") == "Old Share")
        #expect(try named("New Share") == "New Share")
        #expect(try named(" ") == "Share")
    }

    @Test func knowsTheAppAnExtensionCameWith() {
        func part(_ path: String) -> AppExtension {
            AppExtension(
                identifier: "org.example.app.part", name: "Part", kind: .appExtension, point: "com.apple.FinderSync",
                owner: "Example", url: URL(filePath: path), election: .on, teamIdentifier: nil, reportedState: nil
            )
        }
        func systemExtension(gone: Bool) -> AppExtension {
            AppExtension(
                identifier: "org.example.filter", name: "Filter", kind: .systemExtension, point: nil, owner: "Example",
                url: URL(filePath: "/Library/SystemExtensions/1/org.example.filter.systemextension"), election: .on,
                teamIdentifier: nil, reportedState: "activated enabled", installedFor: "/Applications/Example.app",
                goneApp: gone ? "/Applications/Example.app" : nil
            )
        }
        let example = URL(filePath: "/Applications/Example.app", directoryHint: .isDirectory)

        #expect(part("/Applications/Example.app/Contents/PlugIns/Part.appex").appURL == example)
        #expect(part("/Applications/Example.app/Contents/Library/LoginItems/Helper.app/Contents/PlugIns/Part.appex").appURL == example)
        #expect(part("/Library/Application Support/Part.appex").appURL == nil)
        #expect(systemExtension(gone: false).appURL == example)
        #expect(systemExtension(gone: true).appURL == nil, "an app that is gone has no page to open")
    }

    @Test func readsWhatPluginkitSaysAboutEachExtension() {
        let line = "     net.whatsapp.WhatsApp.Intents(26.37.22)\t99D7BB9C-5DFD\t2026-09-17 18:44:09 +0000\t/Applications/WhatsApp.app/Contents/PlugIns/Intents.appex"
        let parsed = AppExtensions.parse(line)

        #expect(parsed?.identifier == "net.whatsapp.WhatsApp.Intents")
        #expect(parsed?.election == .asItCame)
        #expect(parsed?.path == "/Applications/WhatsApp.app/Contents/PlugIns/Intents.appex")
    }

    /// `pluginkit` writes `((null))` for a bundle with no version. Cutting at the last `(` would leave the first
    /// one stuck to the identifier.
    @Test func keepsTheIdentifierWhenPluginkitPrintsNoVersion() {
        let line = "     com.apple.Keyboard-Settings.extension((null))\t6BF7FA43-C328-5B72-BF7B-99923B7E8F70\t2026-09-15 18:22:16 +0000\t/System/Library/ExtensionKit/Extensions/KeyboardSettings.appex"

        #expect(AppExtensions.parse(line)?.identifier == "com.apple.Keyboard-Settings.extension")
        #expect(AppExtensions.identifier(before: "net.example.thing((null))") == "net.example.thing")
        #expect(AppExtensions.identifier(before: "net.example.thing(1.0 (23))") == "net.example.thing")
        #expect(AppExtensions.identifier(before: "net.example.thing") == "net.example.thing")
    }

    /// `man pluginkit` names five tags in the first column, and each one is one character.
    @Test func readsTheChoiceSomeoneMadeAboutAnExtension() {
        func parse(_ tag: String) -> (identifier: String, election: AppExtension.Election, path: String)? {
            AppExtensions.parse("\(tag)    com.example.thing(1.0)\tUUID\tdate\t/Applications/Thing.app/Contents/PlugIns/A.appex")
        }

        #expect(parse("+")?.election == .on)
        #expect(parse("-")?.election == .off)
        #expect(parse("!")?.election == .on)
        #expect(parse("=")?.election == .superseded)
        #expect(parse("?")?.election == .unknown)
        #expect(parse(" ")?.election == .asItCame)
        // The tag is not part of the name, whichever one it is.
        for tag in ["+", "-", "!", "=", "?", " "] {
            #expect(parse(tag)?.identifier == "com.example.thing")
        }
    }

    @Test func ignoresLinesThatArentAnExtension() {
        #expect(AppExtensions.parse(" (442 plug-ins)") == nil)
        #expect(AppExtensions.parse("") == nil)
        #expect(AppExtensions.parse("com.example(1.0)\tUUID\tdate\tnot-a-path") == nil)
    }

    /// An extension inside Instruments inside Xcode belongs to Xcode, the app the user installed.
    @Test func creditsTheAppSomeoneWouldRecognize() {
        #expect(AppExtensions.owner(ofExtensionAt: "/Applications/WhatsApp.app/Contents/PlugIns/Intents.appex") == "WhatsApp")
        #expect(AppExtensions.owner(ofExtensionAt: "/Applications/Xcode.app/Contents/Applications/Instruments.app/Contents/PlugIns/A.appex") == "Xcode")
        #expect(AppExtensions.owner(ofExtensionAt: "/Library/SystemExtensions/x/y.systemextension") == nil)
    }

    /// macOS runs one copy of an extension per identifier. When it runs another Peel's copy, or one that is gone,
    /// the running Peel reads its own Finder extension as off while System Settings shows it on.
    @Test func tellsWhenMacOSRunsAnotherCopyOfAnExtension() throws {
        let directory = try TemporaryDirectory()
        let own = try directory.directory("Peel.app/Contents/PlugIns/PeelFinder.appex")
        let other = try directory.directory("Downloads/Peel.app/Contents/PlugIns/PeelFinder.appex")
        let identifier = "com.tuguidragos.Peel.FinderExtension"
        func listing(_ tag: String, _ path: String) -> String {
            "\(tag)    \(identifier)(1.0.1)\t6299ACC7-6EDA-4A38-9BD4-89444C604682\t2026-09-20 17:23:02 +0000\t\(path)\n (1 plug-in)"
        }
        func runsAnother(_ listing: String) -> Bool {
            AppExtensions.runsAnotherCopy(of: identifier, than: own, in: listing)
        }

        let gone = "/Users/me/Library/Developer/Xcode/DerivedData/Peel-dxhbpnznlojqqafmobkqhxqsivhm/Build/Products/Debug/Peel.app/Contents/PlugIns/PeelFinder.appex"
        #expect(runsAnother(listing("+", gone)))
        #expect(runsAnother(listing("+", other.path(percentEncoded: false))))
        #expect(!runsAnother(listing("+", own.path(percentEncoded: false))))
        // The same folder reached through a link is still this copy.
        let link = directory.url.appending(path: "Link.appex")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: own)
        #expect(
            !AppExtensions.runsAnotherCopy(
                of: identifier,
                than: link,
                in: listing("+", own.path(percentEncoded: false))
            )
        )
        // Unless the user turned the extension on, the answer is no, even when the listed copy is another one.
        #expect(!runsAnother(listing("-", other.path(percentEncoded: false))))
        #expect(!runsAnother(listing(" ", other.path(percentEncoded: false))))
        #expect(!runsAnother("  (no matches)"))
        #expect(!AppExtensions.runsAnotherCopy(of: "com.example.else", than: own, in: listing("+", other.path(percentEncoded: false))))
    }

    /// macOS ships hundreds of its own; showing them would bury the ones an app brought.
    @Test func leavesTheSystemsOwnExtensionsOut() {
        #expect(AppExtensions.isTheSystemsOwn("/System/Library/ExtensionKit/Extensions/A.appex"))
        #expect(AppExtensions.isTheSystemsOwn("/usr/libexec/A.appex"))
        #expect(!AppExtensions.isTheSystemsOwn("/Applications/WhatsApp.app/Contents/PlugIns/Intents.appex"))
        // System Integrity Protection leaves `/usr/local` to administrators and Homebrew, and the data volume,
        // which macOS also names under `/System/Volumes/Data`, holds what anybody installed.
        #expect(!AppExtensions.isTheSystemsOwn("/usr/local/lib/Tool.app/Contents/PlugIns/A.appex"))
        #expect(!AppExtensions.isTheSystemsOwn("/System/Volumes/Data/Applications/WhatsApp.app/Contents/PlugIns/Intents.appex"))
    }

    @Test func readsASystemExtensionFromItsRow() {
        let rows = """
        2 extension(s)
        --- com.apple.system_extension.network_extension (Go to 'System Settings' to modify)
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        *\t*\tTC3Q7MAJXF\tcom.adguard.mac.adguard.network-extension (2.19.0/2258)\tAdGuard Network Extension\t[activated enabled]
        \t*\t2MMRE5MTB8\tcom.obsproject.obs-studio.mac-camera-extension (32.2.2/31845296735)\tOBS Virtual Camera\t[activated waiting for user]
        """
        let parsed = rows.split(whereSeparator: \.isNewline).compactMap {
            AppExtensions.parseSystemExtension(String($0))
        }

        #expect(parsed.count == 2, "the header row was read as an extension")
        #expect(parsed.first?.identifier == "com.adguard.mac.adguard.network-extension")
        #expect(parsed.first?.name == "AdGuard Network Extension")
        #expect(parsed.first?.teamIdentifier == "TC3Q7MAJXF")
        #expect(parsed.first?.state == "activated enabled")
        #expect(parsed.first?.version == "2.19.0/2258")
        #expect(parsed.last?.state == "activated waiting for user")
    }

    /// While an app updates its extension, macOS lists the old and the new version under one identifier. Each row
    /// needs an id of its own, because a list picks a row by its id.
    @Test func keepsTwoVersionsOfOneSystemExtensionApart() throws {
        let rows = """
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        *\t*\tTC3Q7MAJXF\tcom.example.filter (1.0/100)\tExample Filter\t[activated waiting to upgrade]
        \t\tTC3Q7MAJXF\tcom.example.filter (2.0/200)\tExample Filter\t[activated enabled]
        """
        let parsed = rows.split(whereSeparator: \.isNewline).compactMap {
            AppExtensions.parseSystemExtension(String($0))
        }
        #expect(parsed.map(\.version) == ["1.0/100", "2.0/200"])

        let made = parsed.map { row in
            AppExtension(
                id: [row.identifier, row.version].compactMap(\.self).joined(separator: " "),
                identifier: row.identifier, name: row.name, kind: .systemExtension, point: nil, owner: nil,
                url: nil, election: .on, teamIdentifier: row.teamIdentifier, reportedState: row.state
            )
        }
        #expect(Set(made.map(\.id)).count == 2)
    }

    /// macOS's own record, `/Library/SystemExtensions/db.plist`, says where it staged each system extension and
    /// which app asked for it.
    @Test func readsWhereMacOSStagedASystemExtension() throws {
        let directory = try TemporaryDirectory()
        let database: [String: Any] = ["extensions": [
            [
                "identifier": "com.example.filter",
                "bundleVersion": ["CFBundleShortVersionString": "2.0", "CFBundleVersion": "200"],
                "stagedBundleURL": ["relative": "file:///Library/SystemExtensions/UUID/com.example.filter.systemextension/"],
                "container": ["bundlePath": "/Applications/Example.app"],
            ],
            ["identifier": "com.example.broken"],
        ]]
        let url = try directory.file(
            "db.plist",
            contents: PropertyListSerialization.data(fromPropertyList: database, format: .xml, options: 0)
        )

        let records = AppExtensions.systemExtensionRecords(at: url)

        #expect(records.map(\.identifier) == ["com.example.filter", "com.example.broken"])
        #expect(records.first?.version == "2.0/200")
        #expect(records.first?.staged?.lastPathComponent == "com.example.filter.systemextension")
        #expect(records.first?.container == "/Applications/Example.app")
        #expect(records.last?.staged == nil)
    }

    @Test func namesEveryCategoryMacOSKeepsASystemExtensionUnder() async throws {
        let directory = try TemporaryDirectory()
        let entry: [String: Any] = [
            "identifier": "org.example.guard", "bundleVersion": ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "1"],
            "categories": ["com.apple.system_extension.network_extension", "com.apple.system_extension.endpoint_security"],
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: ["extensions": [entry]], format: .xml, options: 0)
        let database = try directory.file("db.plist", contents: data)
        let listing = """
            1 extension(s)
            --- com.apple.system_extension.endpoint_security
            enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
            *\t*\tTC3Q7MAJXF\torg.example.guard (1.0/1)\tGuard\t[activated enabled]
            """

        let records = AppExtensions.systemExtensionRecords(at: database)
        let found = try #require(await AppExtensions.systemExtensions(run: { _, _ in listing }, records: records))

        #expect(records.first?.categories.count == 2)
        #expect(found.first?.categories == [
            "com.apple.system_extension.network_extension", "com.apple.system_extension.endpoint_security",
        ])
        #expect(found.first?.category == "com.apple.system_extension.endpoint_security")
    }

    /// Once an app was moved and put back, macOS's record holds no app until the app asks for the extension again.
    @Test func namesTheAppOfASystemExtensionWhoseRecordHoldsNone() async throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Example.app")
        let gone = directory.url.appending(path: "Applications/Gone.app", directoryHint: .isDirectory)
        let listing = """
            2 extension(s)
            --- com.apple.system_extension.cmio (Go to 'System Settings > General > Login Items & Extensions > Camera Extensions' to modify these system extension(s))
            enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
            \t*\tABCDE12345\torg.example.camera (1.0/1)\tExample Camera\t[activated waiting for user]
            \t*\tABCDE12345\torg.example.gone (1.0/1)\tGone Camera\t[activated waiting for user]
            """
        let records = [("org.example.camera", app), ("org.example.gone", gone)].map { identifier, app in
            AppExtensions.SystemExtensionRecord(
                identifier: identifier, version: "1.0/1", staged: nil, container: nil,
                origin: app.appending(path: "Contents/Library/SystemExtensions/\(identifier).systemextension")
                    .path(percentEncoded: false)
            )
        }

        let found = try #require(await AppExtensions.systemExtensions(run: { _, _ in listing }, records: records))

        #expect(found.map(\.owner) == ["Example", "Gone"])
        #expect(found.map { $0.goneApp == nil } == [true, false])
    }

    /// macOS keeps, for each extension, the apps that asked for it: Finder's move takes the moved app off, and only
    /// its next request puts it back.
    @Test func knowsASystemExtensionItsAppHasNotAskedForAgain() async throws {
        let directory = try TemporaryDirectory()
        let references: [(String, [Any]?)] = [("asked", [["teamID": "ABCDE12345"]]), ("idle", []), ("unsaid", nil)]
        let entries = references.map { name, references in
            var entry: [String: Any] = [
                "identifier": "org.example.\(name)",
                "bundleVersion": ["CFBundleShortVersionString": "1.0", "CFBundleVersion": "1"],
            ]
            entry["references"] = references
            return entry
        }
        let data = try PropertyListSerialization.data(fromPropertyList: ["extensions": entries], format: .xml, options: 0)
        let records = AppExtensions.systemExtensionRecords(at: try directory.file("db.plist", contents: data))
        let listing = """
            3 extension(s)
            --- com.apple.system_extension.cmio
            enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
            *\t*\tABCDE12345\torg.example.asked (1.0/1)\tAsked\t[activated enabled]
            *\t*\tABCDE12345\torg.example.idle (1.0/1)\tIdle\t[activated enabled]
            *\t*\tABCDE12345\torg.example.unsaid (1.0/1)\tUnsaid\t[activated enabled]
            """

        let found = try #require(await AppExtensions.systemExtensions(run: { _, _ in listing }, records: records))

        #expect(found.map(\.isAskedFor) == [true, false, true])
    }

    @Test func saysWhenASystemExtensionsAppIsGone() async throws {
        let directory = try TemporaryDirectory()
        let installed = try directory.directory("Applications/Example.app").path(percentEncoded: false)
        let gone = directory.url.appending(path: "Applications/Gone.app").path(percentEncoded: false)
        let listing = """
            2 extension(s)
            --- com.apple.system_extension.network_extension (Go to 'System Settings > General > Login Items & Extensions > Network Extensions' to modify these system extension(s))
            enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
            *\t*\tTC3Q7MAJXF\torg.example.filter (1.0/1)\tExample Filter\t[activated enabled]
            \t\tTC3Q7MAJXF\torg.example.gone (1.0/1)\tGone Filter\t[activated waiting for user]
            """
        let records = [
            AppExtensions.SystemExtensionRecord(
                identifier: "org.example.filter", version: "1.0/1", staged: nil, container: installed, origin: nil
            ),
            AppExtensions.SystemExtensionRecord(
                identifier: "org.example.gone", version: "1.0/1", staged: nil, container: gone, origin: nil
            ),
        ]
        let leaving = AppExtension(
            identifier: "org.example.leaving", name: "Leaving", kind: .systemExtension, point: nil, owner: nil, url: nil,
            election: .beingRemoved, teamIdentifier: nil, reportedState: nil
        )

        let found = try #require(await AppExtensions.systemExtensions(run: { _, _ in listing }, records: records))
        let filter = try #require(found.first { $0.identifier == "org.example.filter" })
        let left = try #require(found.first { $0.identifier == "org.example.gone" })

        #expect(filter.goneApp == nil)
        #expect(left.goneApp == gone)
        #expect(left.owner == "Gone")
        if #available(macOS 27, *) {
            #expect(left.leftAlone == .deletableSystemExtension)
        } else {
            #expect(left.leftAlone == .systemExtension)
        }
        #expect(leaving.leftAlone == .systemExtensionGoingAtRestart)
    }

    @Test func aSystemExtensionOfAnAppInsideAnotherBelongsToTheOutermostApp() {
        let outer = InstalledApp(url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: "org.example.app", name: "Example")
        let inner = "/Applications/Example.app/Contents/MacOS/Inner.app"
        let part = { (gone: String?) in
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: .on, teamIdentifier: nil, reportedState: "activated enabled", installedFor: inner,
                goneApp: gone
            )
        }

        #expect(part(nil).containingApp(among: [outer])?.url == outer.url)
        #expect(part(inner).containingApp(among: [outer]) == nil)
    }

    @Test func aGoneInnerAppsSystemExtensionIsNeverSaidToGoWithFindersMove() {
        let inner = "/Applications/Example.app/Contents/MacOS/Inner.app"
        let extensionOf = { (category: String) in
            AppExtension(
                identifier: "org.example.part", name: "Part", kind: .systemExtension, point: nil, owner: "Example",
                url: nil, election: .off, teamIdentifier: nil, reportedState: "activated disabled",
                installedFor: inner, goneApp: inner, category: category
            )
        }

        #expect(extensionOf("com.apple.system_extension.endpoint_security").leftAlone == .systemExtensionOfAnAppInside)
        if #available(macOS 27, *) {
            #expect(extensionOf("com.apple.system_extension.network_extension").leftAlone == .deletableSystemExtension)
        }
    }

    @Test func knowsTheAppAnExtensionWasInstalledForOnceFinderMovedIt() {
        let record = { (container: String?, origin: String?) in
            AppExtensions.SystemExtensionRecord(
                identifier: "org.example.ext", version: nil, staged: nil, container: container, origin: origin
            )
        }
        let inside = "/Contents/Library/SystemExtensions/org.example.ext.systemextension"

        #expect(AppExtensions.installedFor(record("/Applications/Example.app", "/Applications/Example.app\(inside)"))
            == "/Applications/Example.app")
        #expect(AppExtensions.installedFor(record(nil, "/Applications/Suite/Guard.app\(inside)"))
            == "/Applications/Suite/Guard.app")
        #expect(AppExtensions.installedFor(record(nil, "/Library/org.example.ext.systemextension")) == nil)
        #expect(AppExtensions.installedFor(record(nil, nil)) == nil)
    }

    /// During an update one identifier has two records, one per version. A row is paired with its own version's
    /// record, and with another version's never: no path is better than the path of the other copy. With only
    /// one record, the identifier is enough.
    @Test func pairsARowOnlyWithItsOwnVersionsRecord() {
        func record(_ version: String) -> AppExtensions.SystemExtensionRecord {
            .init(identifier: "com.example.filter", version: version, staged: URL(filePath: "/Library/SystemExtensions/\(version)/filter.systemextension"), container: nil)
        }
        let old = record("1.0/100")
        let new = record("2.0/200")

        #expect(AppExtensions.record(for: "com.example.filter", version: "2.0/200", among: [old, new])?.version == "2.0/200")
        #expect(AppExtensions.record(for: "com.example.filter", version: "2.0", among: [old, new]) == nil, "paired with another version's copy")
        #expect(AppExtensions.record(for: "com.example.filter", version: "2.0", among: [new])?.version == "2.0/200")
        #expect(AppExtensions.record(for: "com.example.other", version: nil, among: [old, new]) == nil)
    }

    @Test func keepsTwoCopiesOfOneVersionApart() async throws {
        func record(_ state: String, _ unique: String) -> AppExtensions.SystemExtensionRecord {
            .init(
                identifier: "com.example.filter", version: "2.0/200",
                staged: URL(filePath: "/Library/SystemExtensions/\(unique)/com.example.filter.systemextension"),
                container: "/Applications/Example.app", state: state, uniqueID: unique
            )
        }
        let records = [record("terminated_waiting_to_uninstall_on_reboot", "OLD"), record("activated_enabled", "NEW")]
        let listing = """
        2 extension(s)
        --- com.apple.system_extension.network_extension (Go to 'System Settings' to modify these system extension(s))
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        *\t*\tABCDE12345\tcom.example.filter (2.0/200)\tExample Filter\t[activated enabled]
        \t\tABCDE12345\tcom.example.filter (2.0/200)\tExample Filter\t[terminated waiting to uninstall on reboot]
        """

        let found = try #require(await AppExtensions.systemExtensions(run: { _, _ in listing }, records: records))

        #expect(Set(found.map(\.id)).count == 2, "two rows of a list share an id")
        #expect(found.first?.url?.pathComponents.contains("NEW") == true)
        #expect(found.last?.url?.pathComponents.contains("OLD") == true)
    }

    /// An extension that waits for the user's approval has not been turned off. Calling it off would send the user
    /// looking for a switch to turn back on.
    @Test func tellsWaitingForApprovalApartFromTurnedOff() {
        #expect(AppExtensions.election(forSystemExtensionState: "activated enabled") == .on)
        #expect(AppExtensions.election(forSystemExtensionState: "activated disabled") == .off)
        #expect(AppExtensions.election(forSystemExtensionState: "activated waiting for user") == .waitingForApproval)
        #expect(AppExtensions.election(forSystemExtensionState: "terminated waiting to uninstall on reboot") == .beingRemoved)
        #expect(AppExtensions.election(forSystemExtensionState: "uninstalling") == .beingRemoved)
        #expect(AppExtensions.election(forSystemExtensionState: "activated enabling") == .changing)
        #expect(AppExtensions.election(forSystemExtensionState: "activated waiting to upgrade") == .changing)
        #expect(AppExtensions.election(forSystemExtensionState: "something macOS added later") == .unrecognized)
    }

    /// Reads the system extensions of the Mac the test runs on, so it runs only when asked for
    /// (`PEEL_TEST_THIS_MAC=1`). A Mac with no system extension fails it, since there would be nothing to check.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["PEEL_TEST_THIS_MAC"] != nil))
    func pointsAtTheStagedCopyAndNamesTheAppThatBroughtIt() async throws {
        let scan = await AppExtensions.scan()
        try #require(!scan.unanswered.contains(.systemExtension), "systemextensionsctl gave no answer")
        let found = scan.extensions.filter { $0.kind == .systemExtension }
        try #require(!found.isEmpty, "this Mac has no system extension to read")

        for item in found {
            let path = try #require(item.url, "\(item.identifier) reported no path").path(percentEncoded: false)
            #expect(path.hasPrefix("/Library/SystemExtensions/"), "\(item.identifier) is at \(path)")
            #expect(path.hasSuffix(".systemextension/") || path.hasSuffix(".dext/"), "\(item.identifier) is at \(path)")
            #expect(FileManager.default.fileExists(atPath: path), "\(item.identifier) is at \(path), which isn't there")
            #expect(item.reportedState?.isEmpty == false, "\(item.identifier) reported no state")
            #expect(
                item.owner != nil || item.election == .beingRemoved,
                "nothing says which app brought \(item.identifier)"
            )
        }
    }

    /// An ExtensionKit bundle says what it plugs into under its own key, and has no `NSExtension` at all.
    @Test func readsTheExtensionPointOfBothKindsOfBundle() {
        let old: [String: Any] = ["NSExtension": ["NSExtensionPointIdentifier": "com.apple.share-services"]]
        let new: [String: Any] = ["EXAppExtensionAttributes": ["EXExtensionPointIdentifier": "com.apple.appintents-extension"]]

        #expect(AppExtensions.extensionPoint(in: old) == "com.apple.share-services")
        #expect(AppExtensions.extensionPoint(in: new) == "com.apple.appintents-extension")
        #expect(AppExtensions.extensionPoint(in: ["CFBundleName": "Thing"]) == nil)
        #expect(AppExtensions.extensionPoint(in: nil) == nil)
    }

    @Test func aSystemExtensionKeptForAnAppInsideAnotherIsTheOuterApps() throws {
        let directory = try TemporaryDirectory()
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.guard"], format: .xml, options: 0
        )
        try directory.file("Guard.app/Contents/Info.plist", contents: info)
        let outer = directory.url.appending(path: "Guard.app", directoryHint: .isDirectory)
        let filter = AppExtension(
            identifier: "org.example.guard.filter", name: "Filter", kind: .systemExtension, point: nil, owner: "Guard",
            url: nil, election: .on, teamIdentifier: nil, reportedState: "activated enabled",
            installedFor: outer.appending(path: "Contents/MacOS/Daemon.app").path(percentEncoded: false)
        )
        let excluded = Exclusions(bundleIdentifiers: ["org.example.guard"])

        #expect(filter.appURL.map(PathPattern.comparablePath(of:)) == PathPattern.comparablePath(of: outer))
        #expect(AppExtensions.withoutTheExcluded([filter], exclusions: excluded).isEmpty)
        #expect(AppExtensions.withoutTheExcluded([filter], exclusions: .none).count == 1)
    }

    @Test func leavesOutTheExtensionsOfAnExcludedApp() async throws {
        let directory = try TemporaryDirectory()
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.chat"], format: .xml, options: 0
        )
        try directory.file("Chat.app/Contents/Info.plist", contents: info)
        let appex = try directory.directory("Chat.app/Contents/PlugIns/Share.appex")
        let listing = """
             org.example.chat.share(1.0)\t6299ACC7-6EDA-4A38-9BD4-89444C604682\t2026-09-20 17:23:02 +0000\t\
        \(appex.path(percentEncoded: false))
         (1 plug-in)
        """
        let run: AppExtensions.Runner = { tool, _ in tool.hasSuffix("/pluginkit") ? listing : "0 extension(s)" }
        let byIdentifier = Exclusions(bundleIdentifiers: ["org.example.chat"])

        let listed = await AppExtensions.scan(exclusions: .none, run: run).extensions
        let excluded = await AppExtensions.scan(exclusions: byIdentifier, run: run).extensions

        #expect(listed.map(\.identifier) == ["org.example.chat.share"])
        #expect(excluded.isEmpty)
    }

    /// Each kind comes from its own tool, so a tool that gives no answer leaves out its own kind and nothing
    /// else, and the scan says which kind is missing: what it lists is then only part of what is installed.
    @Test func saysWhichKindMacOSGaveNoAnswerAbout() async {
        let none = "0 extension(s)"
        let appsOnly: AppExtensions.Runner = { tool, _ in tool.hasSuffix("/pluginkit") ? Self.pluginkit : nil }
        let systemOnly: AppExtensions.Runner = { tool, _ in tool.hasSuffix("/systemextensionsctl") ? none : nil }
        let both: AppExtensions.Runner = { tool, _ in tool.hasSuffix("/pluginkit") ? Self.pluginkit : none }

        #expect(await AppExtensions.scan(exclusions: .none, run: appsOnly).unanswered == [.systemExtension])
        #expect(await AppExtensions.scan(exclusions: .none, run: systemOnly).unanswered == [.appExtension])
        #expect(
            await AppExtensions.scan(exclusions: .none, run: { _, _ in nil }).unanswered
                == Set(AppExtension.Kind.allCases)
        )
        #expect(await AppExtensions.scan(exclusions: .none, run: both).unanswered.isEmpty)
    }

    @Test func leavesOutAnExtensionWhoseBundleIsNoLongerThere() async throws {
        let directory = try TemporaryDirectory()
        let appex = try directory.directory("Chat.app/Contents/PlugIns/Share.appex")
        let gone = directory.url.appending(path: "Gone.app/Contents/PlugIns/Share.appex")
        let listing = """
             org.example.chat.share(1.0)\t6299ACC7-6EDA-4A38-9BD4-89444C604682\t2026-09-20 17:23:02 +0000\t\
        \(appex.path(percentEncoded: false))
             org.example.gone.share(1.0)\t6299ACC7-6EDA-4A38-9BD4-89444C604683\t2026-09-20 17:23:02 +0000\t\
        \(gone.path(percentEncoded: false))
         (2 plug-ins)
        """

        let found = try #require(await AppExtensions.appExtensions { _, _ in listing })

        #expect(found.map(\.identifier) == ["org.example.chat.share"])
    }

    private static let pluginkit = """
             com.apple.example.Sample(1.0)\t6299ACC7-6EDA-4A38-9BD4-89444C604682\t2026-09-20 17:23:02 +0000\t\
        /System/Library/Sample.appex
         (1 plug-in)
        """

    @Test func namesTheMakerASystemExtensionsCopyIsSignedBy() {
        #expect(AppExtensions.developer(ofCopyAt: URL(filePath: "/System/Applications/Calculator.app")) == "Apple")
        #expect(AppExtensions.developer(ofCopyAt: URL(filePath: "/org.example/nowhere.systemextension")) == nil)
        #expect(AppExtensions.developer(ofCopyAt: nil) == nil)
    }

    /// `pluginkit` always lists macOS's own extensions and ends by counting them, and `systemextensionsctl` starts
    /// by counting its rows. A listing read short of its count is one Peel no longer understands, not a Mac with none.
    @Test func aListingReadShortOfItsCountIsNoAnswer() async {
        let rows = """
        2 extension(s)
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        *\t*\tTC3Q7MAJXF\torg.example.filter (1.0/100)\tExample Filter\t[activated enabled]
        """
        let spaced = Self.pluginkit.replacing("\t", with: "   ")

        #expect(await AppExtensions.appExtensions { _, _ in Self.pluginkit } == [])
        #expect(await AppExtensions.appExtensions { _, _ in spaced } == nil)
        #expect(await AppExtensions.appExtensions { _, _ in "" } == nil)
        let uncounted = Self.pluginkit.split(whereSeparator: \.isNewline).filter { !$0.contains("plug-in") }
            .joined(separator: "\n")
        #expect(await AppExtensions.appExtensions { _, _ in uncounted } == nil)
        #expect(await AppExtensions.systemExtensions { _, _ in "0 extension(s)" } == [])
        #expect(await AppExtensions.systemExtensions { _, _ in rows } == nil)
        let one = rows.replacing("2 extension(s)", with: "1 extension(s)")
        #expect(await AppExtensions.systemExtensions { _, _ in one }?.count == 1)
        #expect(await AppExtensions.systemExtensions { _, _ in "" } == nil)
    }

    /// Scans the Mac the test runs on, waiting for each tool's whole answer rather than the page's ten seconds, which a
    /// busy Mac can run out of. The scan only reads, so the test runs every time.
    @Test func readsThisMacWithoutTouchingIt() async {
        let scan = await AppExtensions.scan(exclusions: .none) { tool, arguments in
            guard case .success(let output) = await Subprocess.run(tool, arguments, timeout: nil) else { return nil }
            return output.status == 0 ? output.text : nil
        }
        let found = scan.extensions
        #expect(scan.unanswered.isEmpty, "this Mac's listing was not read whole")
        #expect(
            found.allSatisfy { $0.url.map { !AppExtensions.isTheSystemsOwn($0.path(percentEncoded: false)) } ?? true }
        )
        #expect(Set(found.map(\.id)).count == found.count, "the same extension was listed twice")
    }

    @Test func readsTheCategoryEachSystemExtensionIsListedUnder() async throws {
        let listing = """
        2 extension(s)
        --- com.apple.system_extension.network_extension (Go to 'System Settings > General > Login Items & Extensions > Network Extensions' to modify these system extension(s))
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        *\t*\tABCDE12345\torg.example.filter (1.0/1)\tExample Filter\t[activated enabled]
        --- com.apple.system_extension.cmio (Go to 'System Settings > General > Login Items & Extensions > Camera Extensions' to modify these system extension(s))
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        \t*\tABCDE12345\torg.example.camera (1.0/1)\tExample Camera\t[activated waiting for user]
        """

        let found = try #require(await AppExtensions.systemExtensions { _, _ in listing })

        let categories = Dictionary(uniqueKeysWithValues: found.map { ($0.identifier, $0.category) })
        #expect(categories["org.example.filter"] == "com.apple.system_extension.network_extension")
        #expect(categories["org.example.camera"] == "com.apple.system_extension.cmio")
    }

    @Test func saysWhichVersionReplacesASystemExtensionBeingRemoved() async throws {
        let listing = """
        3 extension(s)
        --- com.apple.system_extension.network_extension (Go to 'System Settings > General > Login Items & Extensions > Network Extensions' to modify these system extension(s))
        enabled\tactive\tteamID\tbundleID (version)\tname\t[state]
        \t\tABCDE12345\torg.example.filter (2.20/2626)\tExample Filter\t[terminated waiting to uninstall on reboot]
        *\t*\tABCDE12345\torg.example.filter (2.20.2/2629)\tExample Filter\t[activated enabled]
        \t\tABCDE12345\torg.example.proxy (1.0)\tExample Proxy\t[terminated waiting to uninstall on reboot]
        """

        let found = try #require(await AppExtensions.systemExtensions { _, _ in listing })

        let old = try #require(found.first { $0.version == "2.20/2626" })
        let new = try #require(found.first { $0.version == "2.20.2/2629" })
        let alone = try #require(found.first { $0.identifier == "org.example.proxy" })
        #expect(old.replacedBy == "2.20.2 (2629)")
        #expect(new.replacedBy == nil && new.shownVersion == "2.20.2 (2629)")
        #expect(alone.replacedBy == nil && alone.shownVersion == "1.0")
    }

    @Test func systemSettingsDeletesOnlyANetworkExtensionAndOnlyOnMacOS27() {
        func item(_ category: String?, kind: AppExtension.Kind = .systemExtension) -> AppExtension {
            AppExtension(
                identifier: "org.example.x", name: "X", kind: kind, point: nil, owner: nil, url: nil, election: .on,
                teamIdentifier: nil, reportedState: nil, category: category
            )
        }
        let network = "com.apple.system_extension.network_extension"

        if #available(macOS 27, *) {
            #expect(item(network).systemSettingsDeletesIt)
        } else {
            #expect(!item(network).systemSettingsDeletesIt)
        }
        #expect(!item("com.apple.system_extension.cmio").systemSettingsDeletesIt)
        #expect(!item(nil).systemSettingsDeletesIt)
        #expect(!item(network, kind: .appExtension).systemSettingsDeletesIt)
    }

    @Test func readsTheSystemExtensionsAnAppCarries() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Example.app")
        let extensions = "Example.app/Contents/Library/SystemExtensions"
        func info(_ identifier: String, _ name: String) throws -> Data {
            try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundleName": name], format: .xml, options: 0
            )
        }
        try directory.file(
            "\(extensions)/org.example.filter.systemextension/Contents/Info.plist",
            contents: info("org.example.filter", "Example Filter")
        )
        try directory.file("\(extensions)/org.example.driver.dext/Info.plist", contents: info("org.example.driver", "Example Driver"))
        try directory.file("\(extensions)/notes.txt")

        let carried = try #require(AppExtensions.systemExtensions(carriedBy: app))

        #expect(carried.map(\.identifier) == ["org.example.driver", "org.example.filter"])
        #expect(carried.map(\.name) == ["Example Driver", "Example Filter"])
    }
}
