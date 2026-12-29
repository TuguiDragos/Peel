import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct PackageReceiptsTests {
    @Test func aReceiptProvesOnlyAnIdentifierAsSpecificAsOneApps() {
        #expect(!PackageReceipts.proves("com.vendor.suite.pkg", isThe: "com"))
        #expect(!PackageReceipts.proves("com.microsoft.package.microsoft_excel.app", isThe: "com.microsoft"))
        #expect(PackageReceipts.proves("com.microsoft", isThe: "com.microsoft"))
        #expect(PackageReceipts.proves("com.adguard.mac.adguard.pkg", isThe: "com.adguard.mac.adguard"))
        #expect(PackageReceipts.owner(of: "com.vendor.suite.pkg", among: ["com.vendor", "com"]) == nil)
    }

    @Test func everyFolderPeelSearchesInTheLibraryIsShared() {
        for folder in LibraryFolder.local + LibraryFolder.plugIns {
            #expect(PackageReceipts.sharedDirectories.contains("/Library/" + folder.rawValue), "\(folder)")
        }
        for folder in SearchEnvironment.systemCodeFolders {
            #expect(PackageReceipts.sharedDirectories.contains("/Library/" + folder), "\(folder)")
        }
        let plugIns = "Library/Application Support/Avid/Audio/Plug-Ins"
        let files = ["Library", "Library/Application Support", "Library/Application Support/Avid",
                     "Library/Application Support/Avid/Audio", plugIns, "\(plugIns)/SonoBus.aaxplugin",
                     "\(plugIns)/SonoBus.aaxplugin/Contents"]

        let found = PackageReceipts.topLevel(
            files: files, installLocation: "/", namesInside: { _ in [] }, exists: { _ in true }
        )

        #expect(found.offered == ["/\(plugIns)/SonoBus.aaxplugin"])
    }

    @Test func offersTheSignInPlugInAndNeverTheFolderItSitsAloneIn() {
        let plugIns = "Library/Security/SecurityAgentPlugins"
        let files = ["Library", "Library/Security", plugIns, "\(plugIns)/Example.bundle", "\(plugIns)/Example.bundle/Contents",
                     "\(plugIns)/Example.bundle/Contents/Info.plist"]
        let inside = [
            "/Library/Security": ["SecurityAgentPlugins", "Trust Settings"],
            "/\(plugIns)": ["Example.bundle"],
        ]

        let found = PackageReceipts.topLevel(
            files: files, installLocation: "/", namesInside: { inside[$0] }, exists: { _ in true }
        )

        #expect(found.offered == ["/\(plugIns)/Example.bundle"])
    }

    private func forOneAccount(
        home: URL, location: String = "", files: String
    ) -> PackageReceipts.Pkgutil {
        let volume = home.path(percentEncoded: false)
        return { arguments in
            guard arguments.prefix(2) == ["--volume", volume] else {
                return arguments.first == "--pkgs-plist" ? PkgutilAnswer.packages() : nil
            }
            switch arguments[2] {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.solo")
            case "--pkg-info-plist":
                return PkgutilAnswer.packageInfo("org.example.solo", volume: volume, location: location)
            case "--files":
                return files
            case "--file-info-plist":
                return PkgutilAnswer.fileInfo(arguments[3], packages: "org.example.solo")
            default:
                return nil
            }
        }
    }

    @Test func whatAPackagePutInsideAnAppNeverMovesOnItsOwn() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let home = volume.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Applications/Host.app/Contents/Info.plist", bytes: 16)
        try directory.file("home/Applications/Host.app/Contents/PlugIns/Extra.plugin/Contents/Info.plist", bytes: 16)
        let files = """
            Extra.plugin
            Extra.plugin/Contents
            Extra.plugin/Contents/Info.plist

            """
        let pkgutil = forOneAccount(home: home, location: "Applications/Host.app/Contents/PlugIns", files: files)

        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: volume)
        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)

        let item = try #require(scan.receipts.first?.items.first)
        #expect(item.url.lastPathComponent == "Extra.plugin")
        #expect(item.refusal == .protectedLocation)
    }

    @Test(arguments: ["", "Applications/Host.app"])
    func anAppAPackageOnlyWroteInsideIsNotThePackagesToMove(location: String) async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let home = volume.appending(path: "home", directoryHint: .isDirectory)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.host", "CFBundleName": "Host"], format: .xml, options: 0
        )
        try directory.file("home/Applications/Host.app/Contents/Info.plist", contents: info)
        try directory.file("home/Applications/Host.app/Contents/MacOS/Host", bytes: 4096)
        try directory.file("home/Applications/Host.app/Contents/PlugIns/Extra.plugin/Contents/Info.plist", bytes: 16)
        let inside = """
            Contents
            Contents/PlugIns
            Contents/PlugIns/Extra.plugin
            Contents/PlugIns/Extra.plugin/Contents
            Contents/PlugIns/Extra.plugin/Contents/Info.plist
            """
        let files = location.isEmpty
            ? "Applications\nApplications/Host.app\n"
                + inside.split(separator: "\n").map { "Applications/Host.app/\($0)\n" }.joined()
            : inside + "\n"
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: forOneAccount(home: home, location: location, files: files),
            environment: environment
        )

        let receipt = try #require(scan.receipts.first)
        let app = PathPattern.comparablePath(of: home.appending(path: "Applications/Host.app"))
        #expect(receipt.apps.isEmpty)
        #expect(receipt.selectableRows(canUseHelper: true).selectable.isEmpty)
        #expect(!receipt.items.isEmpty)
        #expect(receipt.items.allSatisfy {
            PathComponents.isPath(PathPattern.comparablePath(of: $0.url), inside: app) && $0.refusal != nil
        })
    }

    @Test func listsAPackageInstalledForOneAccountWithoutItsSharedFolders() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let home = volume.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Applications/Solo.app/Contents/Info.plist", bytes: 16)
        try directory.file("home/Library/Application Support/org.example.solo/data", bytes: 16)
        let files = """
            Applications
            Applications/Solo.app
            Applications/Solo.app/Contents
            Applications/Solo.app/Contents/Info.plist
            Library
            Library/Application Support
            Library/Application Support/org.example.solo
            Library/Application Support/org.example.solo/data

            """
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: forOneAccount(home: home, files: files), environment: environment
        )

        let solo = try #require(scan.receipts.first)
        #expect(solo.identifier == "org.example.solo")
        #expect(solo.items.map(\.url.lastPathComponent).sorted() == ["Solo.app", "org.example.solo"])
        #expect(!solo.items.contains { $0.requiresPrivileges })
    }

    @Test func aFolderMacOSMakesIsNeverOneAccountsPackages() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let home = volume.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Library/Keyboard Layouts/Example.bundle/Contents/Info.plist", bytes: 16)
        let files = """
            Library
            Library/Keyboard Layouts
            Library/Keyboard Layouts/Example.bundle
            Library/Keyboard Layouts/Example.bundle/Contents
            Library/Keyboard Layouts/Example.bundle/Contents/Info.plist

            """
        let account = forOneAccount(home: home, files: files)
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments {
            case ["--pkg-info-plist", "com.apple.files.data-template"]:
                PkgutilAnswer.packageInfo("com.apple.files.data-template", location: "/")
            case ["--files", "com.apple.files.data-template", "--only-dirs"]:
                "Applications\nLibrary\nLibrary/Keyboard Layouts\n"
            default:
                await account(arguments)
            }
        }
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: volume)

        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)

        let receipt = try #require(scan.receipts.first)
        #expect(receipt.items.map(\.url.lastPathComponent) == ["Example.bundle"])
    }

    @Test func readsTheFoldersMacOSMakesFromItsOwnReceipt() async {
        let answer = await PackageReceipts.pkgutil(["--files", "com.apple.files.data-template", "--only-dirs"])
        let listed = (answer ?? "").split(whereSeparator: \.isNewline)
            .map { PackageReceipts.installedPath(of: String($0), at: "/").lowercased() }

        let folders = await PackageReceipts.foldersMacOSMakes(pkgutil: PackageReceipts.pkgutil)

        #expect(listed.allSatisfy(folders.onTheDisk.contains))
        #expect(listed.filter { $0.hasPrefix("/library/") }.allSatisfy(folders.inAHome.contains))
        #expect(folders.inAHome.contains("/library"))
    }

    @Test func readsTheFoldersANewHomeStartsWithWhereALinkLeads() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("User Template/Non_localized/Library/Sounds")
        let link = directory.url.appending(path: "Template")
        try FileManager.default.createSymbolicLink(
            at: link, withDestinationURL: directory.url.appending(path: "User Template")
        )

        let folders = await PackageReceipts.foldersMacOSMakes(
            pkgutil: { _ in nil }, homeTemplate: link.appending(path: "Non_localized", directoryHint: .isDirectory)
        )

        #expect(folders.inAHome.isSuperset(of: ["/library", "/library/sounds"]))
    }

    @Test func offersOnlyTheFileAPackagePutInAFolderMacOSMakesUnderPrivate() async {
        let macOS = await PackageReceipts.foldersMacOSMakes(pkgutil: PackageReceipts.pkgutil)
        let files = ["private", "private/etc", "private/etc/paths.d", "private/etc/paths.d/40-org.example.tool"]

        let found = PackageReceipts.topLevel(
            files: files, installLocation: "/", macOS: macOS,
            namesInside: { $0 == "/etc/paths.d" ? ["40-org.example.tool"] : [] }, exists: { _ in true }
        )

        #expect(found.offered.map { URL(filePath: $0).lastPathComponent } == ["40-org.example.tool"])
    }

    @Test func offersWhatAPackagePutInAFolderMacOSMakes() {
        let jdk = "Library/Java/JavaVirtualMachines/temurin-21.jdk"
        let files = ["Library", "Library/Java", "Library/Java/JavaVirtualMachines", jdk, "\(jdk)/Contents",
                     "\(jdk)/Contents/Info.plist"]
        let macOS = PackageReceipts.FoldersMacOSMakes(
            onTheDisk: ["/library", "/library/java", "/library/java/javavirtualmachines"], inAHome: []
        )
        let inside = [
            "/Library/Java": ["Extensions", "JavaVirtualMachines"], "/Library/Java/JavaVirtualMachines": ["temurin-21.jdk"],
        ]
        let afterwards = ["/Library/Java": ["Extensions", "JavaVirtualMachines"], "/Library/Java/JavaVirtualMachines": []]

        let found = PackageReceipts.topLevel(
            files: files, installLocation: "/", macOS: macOS, namesInside: { inside[$0] }, exists: { _ in true }
        )
        let gone = PackageReceipts.topLevel(
            files: files, installLocation: "/", macOS: macOS, namesInside: { afterwards[$0] },
            exists: { !$0.hasPrefix("/\(jdk)") }
        )

        #expect(found.offered == ["/\(jdk)"])
        #expect(gone.onDisk.isEmpty)
    }

    @Test func aFolderEveryPackageSharesOnTheStartupDiskIsSharedInAHomeToo() {
        let home = "/Users/example"
        let files = [
            "Library", "Library/Fonts", "Library/Fonts/Solo.otf", "Applications", "Applications/Utilities",
            "Applications/Utilities/Solo Tool.app",
        ]
        let inside = ["\(home)/Library/Fonts": ["Solo.otf"], "\(home)/Applications/Utilities": ["Solo Tool.app"]]

        let found = PackageReceipts.topLevel(
            files: files, installLocation: home, accountHome: home, home: home, namesInside: { inside[$0] },
            exists: { _ in true }
        )

        #expect(found.offered == ["\(home)/Applications/Utilities/Solo Tool.app", "\(home)/Library/Fonts/Solo.otf"])
    }

    @Test func onlyTheDisksCopyOfAPackageAlsoInstalledForTheAccountSaysAllUsers() {
        let home = URL(filePath: "/Users/example", directoryHint: .isDirectory)
        let disk = URL(filePath: "/", directoryHint: .isDirectory)
        let receipt = { (identifier: String, volume: URL) in
            PackageReceipt(identifier: identifier, version: nil, installDate: nil, volume: volume, items: [])
        }
        let shared = receipt("org.example.solo", disk)

        let marked = PackageReceipt.sayingForAllUsers(
            [shared, receipt("org.example.solo", home), receipt("org.example.other", disk)], home: home
        )

        #expect(marked == [shared.id])
        #expect(receipt("org.example.solo", home).isInstalledForTheAccount(home: home))
        #expect(!shared.isInstalledForTheAccount(home: home))
    }

    @Test func aPackageOnTheStartupDiskAndInAnAccountAreTwoReceipts() {
        let receipt = { (volume: String) in
            PackageReceipt(
                identifier: "org.example.solo", version: nil, installDate: nil,
                volume: URL(filePath: volume, directoryHint: .isDirectory), items: []
            )
        }

        #expect(receipt("/").id == "org.example.solo")
        #expect(receipt("/Users/example").id != receipt("/").id)
    }

    @Test func findsThePackageThatInstalledAnAppInTheHomeFolder() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let home = volume.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/Applications/Solo.app/Contents/Info.plist", bytes: 16)
        let app = home.appending(path: "Applications/Solo.app", directoryHint: .isDirectory)
        let files = "Applications\nApplications/Solo.app\nApplications/Solo.app/Contents\n"

        let found = await PackageReceipts.receipts(
            installing: app, exclusions: .none, pkgutil: forOneAccount(home: home, files: files),
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: volume)
        )

        #expect(found.map(\.identifier) == ["org.example.solo"])
    }

    @Test func aPackageInstalledIntoAnAppOffersTheApp() {
        let files = ["Contents", "Contents/Info.plist", "Contents/MacOS", "Contents/MacOS/Example"]

        let found = PackageReceipts.topLevel(
            files: files, installLocation: "/Applications/Example.app", namesInside: { _ in nil }, exists: { _ in true }
        )
        let gone = PackageReceipts.topLevel(
            files: files, installLocation: "/Applications/Example.app", namesInside: { _ in nil }, exists: { _ in false }
        )

        #expect(found.offered == ["/Applications/Example.app"])
        #expect(gone.onDisk.isEmpty)
    }

    @Test func keepsOnlyOutermostPackageItems() {
        let files = [
            "Adguard.app", "Adguard.app/Contents", "Adguard.app/Contents/Info.plist",
            "Library", "Library/Application Support", "Library/Application Support/AdGuard Software",
            "Library/Application Support/AdGuard Software/helper",
            "Library/LaunchDaemons", "Library/LaunchDaemons/com.adguard.helper.plist",
            "./usr/local/bin/adguard-cli",
        ]
        let items = PackageReceipts.topLevel(
            files: files,
            installLocation: "/",
            namesInside: { _ in nil },
            exists: { _ in true }
        ).offered
        #expect(items == [
            "/Adguard.app",
            "/Library/Application Support/AdGuard Software",
            "/Library/LaunchDaemons/com.adguard.helper.plist",
            "/usr/local/bin/adguard-cli",
        ])
    }

    /// Two products of one vendor can install into one folder. Only what this package wrote there is offered,
    /// so removing it leaves the other product's files in place.
    @Test func offersOnlyWhatThisPackageWroteInAFolderItShares() {
        let files = [
            "Library/Application Support/Vendor", "Library/Application Support/Vendor/Updater",
            "Library/Application Support/Vendor/Updater/updater", "Library/Application Support/Vendor/shared.db",
        ]
        let inside = [
            "/Library/Application Support/Vendor": ["Updater", "shared.db", "Editor"],
            "/Library/Application Support/Vendor/Updater": ["updater"],
        ]

        let items = PackageReceipts.topLevel(
            files: files,
            installLocation: "/",
            namesInside: { inside[$0] },
            exists: { _ in true }
        ).offered

        #expect(items == ["/Library/Application Support/Vendor/Updater", "/Library/Application Support/Vendor/shared.db"].sorted())
    }

    /// An app that updated itself does not match its receipt file by file, but it is still offered whole, never
    /// as its parts.
    @Test func keepsABundleWholeHoweverItsContentsChanged() {
        let files = ["Applications/Example.app", "Applications/Example.app/Contents", "Applications/Example.app/Contents/Info.plist"]
        let inside = ["/Applications/Example.app": ["Contents", "Updated"]]

        let items = PackageReceipts.topLevel(
            files: files,
            installLocation: "/",
            namesInside: { inside[$0] },
            exists: { _ in true }
        ).offered

        #expect(items == ["/Applications/Example.app"])
    }

    @Test func aFrameworkIsWholeOnlyForThePackageThatMadeIt() throws {
        let directory = try TemporaryDirectory()
        let root = PathPattern.comparablePath(of: PathPattern.canonical(directory.url))
        try directory.file("Library/Frameworks/Example.framework/Versions/A/Resources/Info.plist", bytes: 16)
        try directory.file("Library/Frameworks/Example.framework/Versions/A/Example", bytes: 4096)
        try directory.file("Library/Frameworks/Example.framework/Versions/A/lib/extra/module.so", bytes: 4096)
        let framework = "\(root)/Library/Frameworks/Example.framework"
        try FileManager.default.createSymbolicLink(atPath: "\(framework)/Versions/Current", withDestinationPath: "A")
        try FileManager.default.createSymbolicLink(
            atPath: "\(framework)/Resources", withDestinationPath: "Versions/Current/Resources"
        )
        let made = [
            "Library/Frameworks/Example.framework", "Library/Frameworks/Example.framework/Resources",
            "Library/Frameworks/Example.framework/Versions", "Library/Frameworks/Example.framework/Versions/A",
            "Library/Frameworks/Example.framework/Versions/A/Resources",
            "Library/Frameworks/Example.framework/Versions/A/Resources/Info.plist",
            "Library/Frameworks/Example.framework/Versions/A/Example",
        ]
        let wroteInside = [
            "Library/Frameworks/Example.framework", "Library/Frameworks/Example.framework/Versions",
            "Library/Frameworks/Example.framework/Versions/A", "Library/Frameworks/Example.framework/Versions/A/lib",
            "Library/Frameworks/Example.framework/Versions/A/lib/extra",
            "Library/Frameworks/Example.framework/Versions/A/lib/extra/module.so",
        ]

        let whole = PackageReceipts.topLevel(files: made, installLocation: root)
        let part = PackageReceipts.topLevel(files: wroteInside, installLocation: root)

        #expect(whole.offered == [framework])
        #expect(part.offered == ["\(framework)/Versions/A/lib"])
    }

    @Test func offersAFolderWholeOnlyWhenNothingInsideItAtAnyDepthIsAnotherOnes() {
        let support = "/Library/Application Support"
        let tree: [String: [String]] = [
            "\(support)/ZeroTier": ["One"],
            "\(support)/ZeroTier/One": ["zerotier-one", "uninstall.sh", "identity.secret"],
            "\(support)/org.pqrs": ["Karabiner-DriverKit-VirtualHIDDevice", "config", "tmp"],
            "\(support)/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice": ["scripts"],
            "\(support)/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/scripts": ["uninstall.sh"],
            "\(support)/Logitech.localized": ["LogiOptionsPlus", "LogiRightSightForWebcams"],
            "\(support)/Logitech.localized/LogiRightSightForWebcams": ["agent"],
            "\(support)/Vendor": ["Product"],
            "\(support)/Vendor/Product": ["Resources"],
            "\(support)/Vendor/Product/Resources": ["data.bin"],
        ]
        let files = [
            "ZeroTier", "ZeroTier/One", "ZeroTier/One/zerotier-one", "ZeroTier/One/uninstall.sh",
            "org.pqrs", "org.pqrs/Karabiner-DriverKit-VirtualHIDDevice",
            "org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/scripts",
            "org.pqrs/Karabiner-DriverKit-VirtualHIDDevice/scripts/uninstall.sh",
            "Logitech.localized", "Logitech.localized/LogiRightSightForWebcams",
            "Logitech.localized/LogiRightSightForWebcams/agent",
            "Vendor", "Vendor/Product", "Vendor/Product/Resources", "Vendor/Product/Resources/data.bin",
        ]

        let found = PackageReceipts.topLevel(
            files: files,
            installLocation: support,
            namesInside: { tree[$0] },
            exists: { path in tree[path] != nil || files.contains { "\(support)/\($0)" == path } }
        )

        #expect(found.offered == [
            "\(support)/Logitech.localized/LogiRightSightForWebcams", "\(support)/Vendor",
            "\(support)/ZeroTier/One/uninstall.sh", "\(support)/ZeroTier/One/zerotier-one",
            "\(support)/org.pqrs/Karabiner-DriverKit-VirtualHIDDevice",
        ])
        #expect(found.othersFilled.isEmpty)
    }

    private func receipt(
        _ identifier: String = "org.example.tide", of files: [String], at location: String = "/", besides written: [String]
    ) async throws -> PackageReceipt {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let folders = Set(files.map { ($0 as NSString).deletingLastPathComponent })
        for file in files + written where !folders.contains(file) {
            try directory.file((location as NSString).appendingPathComponent(file), bytes: 1)
        }
        let listing = files.joined(separator: "\n")
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages(identifier)
            case "--pkg-info-plist":
                PkgutilAnswer.packageInfo(identifier, volume: volume.path(percentEncoded: false), location: location)
            case "--files": listing
            default: nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)
        return try #require(scan.receipts.first)
    }

    private func items(
        of files: [String], at location: String = "/", besides written: [String]
    ) async throws -> [PackageReceipt.Item] {
        try await receipt(of: files, at: location, besides: written).items
    }

    @Test func aFolderThatWouldFallIntoHundredsOfPartsStaysOneItem() async throws {
        let files = ["Tide"] + (0..<120).map { "Tide/part-\($0).dat" }

        let whole = try await items(of: files, besides: [])
        #expect(whole.map(\.url.lastPathComponent) == ["Tide"])
        #expect(whole.first?.heldBack == nil)

        let filled = try await items(of: files, besides: ["Tide/written-later.db"])
        #expect(filled.map(\.url.lastPathComponent) == ["Tide"])
        #expect(filled.first?.heldBack == .holdsWhatOthersPut)

        let deeper = try await items(of: ["Vendor", "Vendor/bin", "Vendor/bin/tide"] + files.map { "Vendor/\($0)" }, besides: [
            "Vendor/Tide/written-later.db",
        ])
        #expect(deeper.map(\.url.lastPathComponent) == ["Tide", "bin"])
        #expect(deeper.map(\.heldBack) == [.holdsWhatOthersPut, nil])
    }

    @Test(arguments: [50, 51]) func aFolderFallsIntoAtMostFiftyParts(parts: Int) {
        let own = (0..<parts).map { "part-\($0)" }
        let found = PackageReceipts.topLevel(
            files: ["Tide"] + own.map { "Tide/\($0)" }, installLocation: "/Library/Application Support",
            namesInside: { $0.hasSuffix("/Tide") ? own + ["written-later"] : nil }, exists: { _ in true }
        )
        #expect(found.offered.count == (parts == 50 ? 50 : 1))
        #expect(found.othersFilled.count == (parts == 50 ? 0 : 1))
    }

    @Test func theFolderAPackageWasInstalledIntoIsOneItemRatherThanHundreds() async throws {
        let sounds = (0..<120).map { "sound-\($0).wav" }, location = "Library/Audio/Sounds/Tide/All"

        let whole = try await items(of: sounds, at: location, besides: [])
        #expect(whole.map(\.url.lastPathComponent) == ["All"])
        #expect(whole.first?.heldBack == nil)

        let filled = try await items(of: sounds, at: location, besides: ["mine.wav"])
        #expect(filled.map(\.url.lastPathComponent) == ["All"])
        #expect(filled.first?.heldBack == .holdsWhatOthersPut)

        let few = try await items(of: ["bin", "bin/tide", "notes.txt"], at: location, besides: [])
        #expect(few.map(\.url.lastPathComponent) == ["bin", "notes.txt"])

        // The root of a disk is never an item, however many files a package wrote there.
        #expect(try await items(of: sounds, besides: []).count == 120)
    }

    @Test func nothingInsideARepositoryIsRecommendedFromAReceipt() async throws {
        let clone = [".git", ".git/HEAD", ".git/config", "bin", "bin/tool", "lib", "lib/tool.rb"]

        let below = try await items(of: ["tool"] + clone.map { "tool/\($0)" }, besides: ["tool/lib/added-since.rb"])
        #expect(below.map(\.url.lastPathComponent) == ["tool"])
        #expect(below.first?.heldBack == .holdsRepository)

        let itself = try await items(of: clone, at: "opt/tool", besides: ["lib/added-since.rb"])
        #expect(itself.map(\.url.lastPathComponent) == ["tool"])
        #expect(itself.first?.heldBack == .holdsRepository)
    }

    @Test func theReceiptOfHomebrewNamesItsOwnUninstaller() async throws {
        let clone = [".git", ".git/HEAD", "bin", "bin/brew", "Library", "Library/brew.rb"]
        let prefix = HostArchitecture.isAppleSilicon ? "opt/homebrew" : "usr/local"
        let homebrew = try await receipt("sh.brew.homebrew", of: clone, at: prefix, besides: ["Cellar/tide/1.0/tide"])
        let uninstaller = try #require(homebrew.makersUninstaller)

        #expect(uninstaller.step == .command(Homebrew.uninstallCommand))
        #expect(uninstaller.deletesForGood.map { ($0 as NSString).lastPathComponent } == ["Cellar"])
        #expect(homebrew.items.map(\.removedElsewhere) == [.byItsMaker(uninstaller)])
        #expect(homebrew.selectableRows(canUseHelper: true).selectable.isEmpty)

        let others = [
            try await receipt("org.example.tide", of: clone, at: prefix, besides: []),
            try await receipt("sh.brew.homebrew", of: clone, at: "opt/tide", besides: []),
            try await receipt("sh.brew.homebrew", of: [".git", ".git/HEAD"], at: prefix, besides: []),
        ]
        #expect(others.allSatisfy { $0.makersUninstaller == nil && !$0.items.isEmpty })
    }

    @Test func homebrewsUninstallerIsNamedOnlyForThePrefixItWouldTake() throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(homeDirectory: directory.url, rootDirectory: directory.url)
        let isNamed = { (prefix: String, onAppleSilicon: Bool) in
            try directory.file("\(prefix)/bin/brew")
            return MakersUninstaller.ofHomebrew(
                installedBy: "sh.brew.homebrew", in: directory.url.appending(path: prefix), environment: environment,
                onAppleSilicon: onAppleSilicon
            ) != nil
        }

        #expect(try isNamed("opt/homebrew", true) && isNamed("usr/local", false))
        #expect(try !isNamed("usr/local", true) && !isNamed("opt/homebrew", false))
    }

    @Test func offersALinkThePackageInstalledAsOneItemWithoutLookingThrough() throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.path(percentEncoded: false)
        try directory.file("Library/Application Support/Vendor/Versions/2/tool", bytes: 16)
        try directory.file("Library/Application Support/Vendor/Versions/2/settings.json", bytes: 16)
        try FileManager.default.createSymbolicLink(
            atPath: "\(root)/Library/Application Support/Vendor/Current", withDestinationPath: "Versions/2"
        )
        let files = [
            "Library/Application Support/Vendor", "Library/Application Support/Vendor/Current",
            "Library/Application Support/Vendor/Versions", "Library/Application Support/Vendor/Versions/2",
            "Library/Application Support/Vendor/Versions/2/tool",
            "Library/Application Support/Vendor/Versions/2/settings.json",
        ]

        let found = PackageReceipts.topLevel(files: files, installLocation: root)

        #expect(found.offered.map { ($0 as NSString).lastPathComponent } == ["Vendor"])
        #expect(found.othersFilled.isEmpty)
    }

    @Test func resolvesPathsAgainstTheInstallLocationAndSkipsMissingFiles() {
        let files = ["Example.app", "Example.app/Contents", "Gone.app"]
        let items = PackageReceipts.topLevel(files: files, installLocation: "/Applications", exists: { $0 != "/Applications/Gone.app" }).offered
        #expect(items == ["/Applications/Example.app"])
    }

    @Test func neverReturnsSharedDirectories() {
        let files = ["Applications", "Library", "Library/Fonts", "usr", "usr/local", "usr/local/lib"]
        #expect(PackageReceipts.topLevel(files: files, installLocation: "/", exists: { _ in true }).offered.isEmpty)
    }

    /// What may exist nowhere else is left for the person to choose, with its reason: a folder the package made
    /// that now holds a repository, a wallet, or what something else put there, and anything in `/Users/Shared`.
    @Test func leavesToThePersonWhatAReceiptsFolderHolds() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        try directory.file("Library/Application Support/Vendor Repo/.git/HEAD", bytes: 16)
        try directory.file("Library/Application Support/Vendor Coin/wallet.dat", bytes: 16)
        try directory.file("Library/Application Support/Vendor Plain/data.db", bytes: 16)
        try directory.file("Library/Application Support/Vendor Shared/Other.component/plugin", bytes: 16)
        try directory.file("Users/Shared/StudioSync/project.txt", bytes: 16)
        let locations = ["com.example.vendor": "Library/Application Support", "com.example.studio": "Users/Shared"]
        let files = [
            "com.example.vendor": "Vendor Repo\nVendor Coin\nVendor Plain\nVendor Plain/data.db\nVendor Shared\n",
            "com.example.studio": "StudioSync\n",
        ]
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("com.example.studio", "com.example.vendor")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": locations[arguments[1]] ?? ""]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return files[arguments[1]]
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)

        let reasons = scan.receipts.flatMap(\.items).map { "\($0.url.lastPathComponent): \($0.heldBack.map(\.rawValue) ?? "none")" }
        #expect(reasons.sorted() == [
            "StudioSync: sharedWithEveryone", "Vendor Coin: holdsAWallet", "Vendor Plain: none", "Vendor Repo: holdsRepository",
            "Vendor Shared: holdsWhatOthersPut",
        ])
    }

    @Test func offersOnlyWhatThePackageWroteInFoldersOthersWroteInToo() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        try directory.file("Library/Application Support/Vendor Node/One/vendor-node", bytes: 16)
        try directory.file("Library/Application Support/Vendor Node/One/identity.secret", bytes: 16)
        try directory.file("Library/Application Support/org.example/Driver/driver.sh", bytes: 16)
        try directory.file("Library/Application Support/org.example/config/profile.json", bytes: 16)
        try directory.file("Library/Application Support/Example.plugin/Contents/Info.plist", bytes: 16)
        try directory.file("Library/Application Support/Example.plugin/Contents/Updated", bytes: 16)
        let listing = [
            "Vendor Node", "Vendor Node/One", "Vendor Node/One/vendor-node",
            "org.example", "org.example/Driver", "org.example/Driver/driver.sh",
            "Example.plugin", "Example.plugin/Contents", "Example.plugin/Contents/Info.plist",
        ].joined(separator: "\n")
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("com.example.node")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "Library/Application Support"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return listing
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)

        let items = scan.receipts.flatMap(\.items).map {
            $0.url.path(percentEncoded: false).components(separatedBy: "Library/Application Support/").last ?? ""
        }
        #expect(items.sorted() == ["Example.plugin", "Vendor Node/One/vendor-node", "org.example/Driver"])
    }

    @Test func aStoppedListStops() async throws {
        let directory = try TemporaryDirectory()
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"), rootDirectory: directory.url
        )
        let unanswered = Unanswered()
        let packages = PkgutilAnswer.packages(
            "org.example.one", "org.example.two", "org.example.three", "org.example.four", "org.example.five",
            "org.example.six", "org.example.seven", "org.example.eight", "org.example.nine", "org.example.ten"
        )
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            if arguments.first == "--pkgs-plist" { return packages }
            if arguments.last == "--pkgs-plist" { return PkgutilAnswer.packages() }
            return await unanswered.pkgutil(arguments)
        }

        let stop = try await unanswered.stop {
            _ = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)
        }

        #expect(stop.took < Unanswered.returnsForTheCancel)
        #expect(stop.askedBefore < 10)
        #expect(stop.askedAfter == 0)
    }

    @Test func aReceiptNamingAFileOfItsOwnBesideSharedFoldersListsMoreThanThem() {
        let found = PackageReceipts.topLevel(
            files: ["Library", "Library/LaunchDaemons", "Library/LaunchDaemons/org.example.tide.plist"],
            installLocation: "/", exists: { !$0.hasSuffix(".plist") }
        )

        #expect(found.onDisk.isEmpty)
        #expect(!found.listsOnlySharedFolders)
    }

    @Test func aPackageWhoseScriptsPlaceItsFilesIsNeverReceiptOnly() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        try directory.file("Applications/Mixer.app/Contents/Info.plist", bytes: 16)
        let locations = [
            "org.example.mixer": "tmp/MXR", "org.example.mixer.away": "tmp/MXR", "org.example.gone": "Applications",
        ]
        let listings = [
            "org.example.mixer": "Mixer.app\nMixer.app/Contents\nMixer.app/Contents/Info.plist",
            "org.example.mixer.away": "Away.app\nAway.app/Contents\nAway.app/Contents/Info.plist",
            "org.example.mixer.scripts": "",
            "org.example.mixer.folders": "Library\nLibrary/LaunchDaemons\nusr\nusr/local\nusr/local/bin",
            "org.example.gone": "Gone.app\nGone.app/Contents",
        ]
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages(
                    "org.example.gone", "org.example.mixer", "org.example.mixer.away", "org.example.mixer.scripts",
                    "org.example.mixer.folders"
                )
            case "--pkg-info-plist":
                // The folders every package shares are known on the startup disk, so this one was installed there.
                let disk = arguments[1] == "org.example.mixer.folders" ? "/" : volume.path(percentEncoded: false)
                let info = ["volume": disk, "install-location": locations[arguments[1]] ?? ""]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return listings[arguments[1]]
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)
        let receipts = scan.receipts

        let byScripts = receipts.filter { $0.identifier.hasPrefix("org.example.mixer") }
        #expect(byScripts.count == 4 && !byScripts.contains(where: \.nothingLeftOnDisk))
        #expect(byScripts.filter { !$0.installedThroughItsScripts }.map(\.identifier) == ["org.example.mixer"], "found")
        let gone = try #require(receipts.first { $0.identifier == "org.example.gone" })
        #expect(gone.nothingLeftOnDisk && !gone.installedThroughItsScripts)
    }

    private func updated(
        appHolding files: [String], cacheHolding clone: [String] = []
    ) async throws -> (receipt: PackageReceipt, ofTheApp: [String], itsOwn: [String], isFound: Bool) {
        try await note(
            in: "Applications", holding: files, listedAt: "Library/Caches/org.example.updater/Clones.noindex",
            whereItLeft: clone
        )
    }

    private func note(
        in folder: String, holding files: [String], listedAt location: String, under prefix: String = "",
        besides others: [String] = [], whereItLeft clone: [String] = []
    ) async throws -> (receipt: PackageReceipt, ofTheApp: [String], itsOwn: [String], isFound: Bool) {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.note", "CFBundleName": "Example Note"],
            format: .xml, options: 0
        )
        for file in files {
            try directory.file("\(folder)/Example Note.app/\(file)", contents: file.hasSuffix(".plist") ? info : Data([1]))
        }
        for file in others { try directory.file(file, bytes: 1) }
        let updater = try directory.directory("Library/Caches/org.example.updater")
        try directory.directory("Library/Caches/org.example.updater/Clones.noindex")
        for file in clone { try directory.file("Library/Caches/org.example.updater/Clones.noindex/\(file)", bytes: 1) }
        let permissions = { (mode: Int) in
            try FileManager.default.setAttributes(
                [.posixPermissions: mode], ofItemAtPath: updater.path(percentEncoded: false)
            )
        }
        if clone.isEmpty { try permissions(0o444) }
        defer { try? permissions(0o755) }
        let listed = [
            "Example Note.app", "Example Note.app/Contents", "Example Note.app/Contents/Info.plist",
            "Example Note.app/Contents/Kit.framework", "Example Note.app/Contents/Kit.framework/Kit.patchfile",
        ].map { prefix + $0 }
        let listing = ((prefix.isEmpty ? [] : [String(prefix.dropLast())]) + listed + others).joined(separator: "\n")
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("org.example.package.note")
            case "--pkg-info-plist":
                PkgutilAnswer.packageInfo(
                    "org.example.package.note", volume: volume.path(percentEncoded: false), location: location
                )
            case "--files": listing
            case "--file-info-plist": arguments[1] == "/\(prefix)Example Note.app"
                ? PkgutilAnswer.fileInfo(arguments[1], packages: "org.example.package.note")
                : PkgutilAnswer.fileInfo(arguments[1])
            default: nil
            }
        }
        let app = volume.appending(path: "\(folder)/Example Note.app", directoryHint: .isDirectory)
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)
        return (
            try #require(scan.receipts.first),
            await PackageReceipts.receipts(
                installing: app, exclusions: .none, pkgutil: pkgutil, environment: environment
            ).map(\.identifier),
            await PackageReceipts.receipts(writingOnly: app, pkgutil: pkgutil),
            await PackageReceipts.apps(installedBy: ["org.example.package.note"], pkgutil: pkgutil) { [app] }
                .contains(PathPattern.comparablePath(of: app))
        )
    }

    @Test func anAppItsUpdaterInstalledFromACacheIsStillWhatItsPackageInstalled() async throws {
        let note = try await updated(appHolding: ["Contents/Info.plist", "Contents/Kit.framework/Kit"])

        #expect(note.receipt.installedApps == ["Example Note"])
        #expect(note.receipt.items.map(\.url.lastPathComponent) == ["Example Note.app"])
        #expect(!note.receipt.nothingLeftOnDisk && !note.receipt.installedThroughItsScripts)
        #expect(note.ofTheApp == ["org.example.package.note"])
        #expect(note.itsOwn == ["org.example.package.note"])
        #expect(note.isFound)
    }

    @Test(arguments: [[], ["Contents/Info.plist", "Contents/MacOS/Note"]]) func aCacheAnUpdaterUsedSaysNothingOfAnAppItCannotFind(
        appHolding files: [String]
    ) async throws {
        let note = try await updated(appHolding: files)

        #expect(note.receipt.installedThroughItsScripts && !note.receipt.nothingLeftOnDisk)
        #expect(note.receipt.items.isEmpty && note.receipt.apps.isEmpty)
        #expect(note.ofTheApp.isEmpty && note.itsOwn.isEmpty && !note.isFound)
    }

    @Test(arguments: [("Applications", ""), ("/", "Applications/")]) func anAppMovedSinceItWasInstalledKeepsItsReceipt(
        location: String, prefix: String
    ) async throws {
        let files = ["Contents/Info.plist", "Contents/Kit.framework/Kit"]
        let moved = try await note(in: "Applications/Tools", holding: files, listedAt: location, under: prefix)

        #expect(moved.receipt.installedApps == ["Example Note"])
        #expect(moved.receipt.items.map { $0.url.deletingLastPathComponent().lastPathComponent } == ["Tools"])
        #expect(!moved.receipt.nothingLeftOnDisk)
        #expect(moved.ofTheApp == ["org.example.package.note"] && moved.itsOwn == moved.ofTheApp)
        #expect(moved.isFound)
    }

    @Test func aCopyOfAnAppStillWhereItWasInstalledHasNoReceipt() async throws {
        let files = ["Contents/Info.plist", "Contents/Kit.framework/Kit"]
        let copy = try await note(
            in: "Applications/Tools", holding: files, listedAt: "Applications",
            besides: files.map { "Applications/Example Note.app/\($0)" }
        )

        #expect(copy.receipt.items.map { $0.url.deletingLastPathComponent().lastPathComponent } == ["Applications"])
        #expect(copy.ofTheApp.isEmpty && copy.itsOwn.isEmpty && !copy.isFound)
    }

    @Test func whatAPackageLeftInACacheIsListedThere() async throws {
        let note = try await updated(appHolding: [], cacheHolding: ["Example Note.app/Contents/Info.plist"])

        #expect(note.receipt.items.map { $0.url.deletingLastPathComponent().lastPathComponent } == ["Clones.noindex"])
        #expect(!note.receipt.installedThroughItsScripts)
    }

    @Test func aReceiptThatListsALinkToTheAppIsStillTheAppsReceipt() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        try directory.file("Applications/Mixer.app/Contents/Info.plist", bytes: 16)
        try FileManager.default.createSymbolicLink(
            at: volume.appending(path: "Applications/Shortcut.app"),
            withDestinationURL: volume.appending(path: "Applications/Mixer.app")
        )
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": ""]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files": return "Applications\nApplications/Shortcut.app"
            case "--file-info-plist": return PkgutilAnswer.fileInfo(arguments[1], packages: "org.example.shortcut")
            default: return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let found = await PackageReceipts.receipts(
            installing: volume.appending(path: "Applications/Mixer.app"), exclusions: .none, pkgutil: pkgutil,
            environment: environment
        )

        #expect(found.map(\.identifier) == ["org.example.shortcut"])
    }

    @Test func aPackageWhoseAppIsStillThereNamesIt() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.mixer", "CFBundleName": "Mixer"], format: .xml, options: 0
        )
        try directory.file("Applications/Mixer.app/Contents/Info.plist", contents: info)
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.gone.pkg", "org.example.mixer.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "Applications"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return arguments[1] == "org.example.mixer.pkg"
                    ? "Mixer.app\nMixer.app/Contents\nMixer.app/Contents/Info.plist" : "Gone.app"
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)

        #expect(scan.receipts.first { $0.identifier == "org.example.mixer.pkg" }?.installedApps == ["Mixer"])
        #expect(scan.receipts.first { $0.identifier == "org.example.gone.pkg" }?.installedApps == [])

        let excluding = Exclusions(bundleIdentifiers: ["org.example.mixer"])
        let kept = await PackageReceipts.list(exclusions: excluding, pkgutil: pkgutil, environment: environment)
        let mixer = try #require(kept.receipts.first { $0.identifier == "org.example.mixer.pkg" })
        #expect(mixer.apps.contains(where: excluding.excludes))
        try directory.file("private/var/db/receipts/org.example.mixer.pkg.bom", bytes: 16)
        try directory.file("private/var/db/receipts/org.example.mixer.pkg.plist", bytes: 16)
        let forgotten = await PackageActions.forget(mixer, exclusions: excluding)
        #expect(forgotten.trashed.isEmpty)
        #expect(forgotten.failures.map(\.reason) == [.guarded(.excluded), .guarded(.excluded)])

        // Read before the app was excluded, and forgotten after: the question can outlive the scan it came from.
        let readBefore = try #require(scan.receipts.first { $0.identifier == "org.example.mixer.pkg" })
        let moved = Mutex<[URL]>([])
        let service = TrashService(
            environment: environment, exclusions: excluding,
            moveThroughHelper: answered { urls in
                moved.withLock { $0 += urls }
                return TrashResult(trashed: urls.map { TrashedItem(originalURL: $0, trashedURL: $0, date: .now) })
            },
            moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
        let late = await PackageActions.forget([readBefore], through: service)
        #expect(moved.withLock { $0 }.isEmpty)
        #expect(late.failures.map(\.reason) == [.guarded(.excluded), .guarded(.excluded)])
    }

    @Test func namesAPackageAsMacOSsInstallHistoryDoes() throws {
        let directory = try TemporaryDirectory()
        let history: [[String: Any]] = [
            ["displayName": "Mixer 1", "date": Date(timeIntervalSince1970: 1_000), "packageIdentifiers": ["org.example.mixer.pkg"]],
            ["displayName": "Mixer", "date": Date(timeIntervalSince1970: 2_000), "packageIdentifiers": ["org.example.mixer.pkg"]],
            ["displayName": "macOS 26.7.1", "date": Date(timeIntervalSince1970: 3_000)],
            ["displayName": "", "date": Date(timeIntervalSince1970: 4_000), "packageIdentifiers": ["org.example.blank.pkg"]],
        ]
        try directory.file(
            "Library/Receipts/InstallHistory.plist",
            contents: PropertyListSerialization.data(fromPropertyList: history, format: .xml, options: 0)
        )

        let names = InstallHistory.entries(onVolume: directory.url).mapValues(\.name)
        #expect(names == ["org.example.mixer.pkg": "Mixer"])
        #expect(InstallHistory.entries(onVolume: directory.url.appending(path: "nowhere")).isEmpty)

        var receipt = PackageReceipt(
            identifier: "org.example.mixer.pkg", version: nil, installDate: nil, volume: directory.url,
            items: [PackageReceipt.Item(url: URL(filePath: "/Library/Application Support/Soundworks/Mixer"), size: 1, requiresPrivileges: false)],
            nothingLeftOnDisk: false
        )
        receipt.name = "Tunewell"
        #expect(receipt.matches("mixer.pkg"))
        #expect(receipt.matches("Tunewell"), "the name macOS gave it")
        #expect(receipt.matches("Soundworks"), "where its files are")
        #expect(!receipt.matches("Logitech"))
    }

    @Test func leavesAnAppToFinderWhenMacOSInstalledItsSystemExtension() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        func info(_ identifier: String, _ name: String) throws -> Data {
            try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundleName": name], format: .xml, options: 0
            )
        }
        try directory.file("Applications/Guard.app/Contents/Info.plist", contents: info("org.example.guard", "Guard"))
        try directory.file(
            "Applications/Guard.app/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension/Contents/Info.plist",
            contents: info("org.example.guard.filter", "Guard Filter")
        )
        try directory.file("Applications/Plain.app/Contents/Info.plist", contents: info("org.example.plain", "Plain"))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.guard.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "Applications"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return "Guard.app\nPlain.app\n"
            default:
                return nil
            }
        }
        let filter = AppExtension(
            identifier: "org.example.guard.filter", name: "Guard Filter", kind: .systemExtension, point: nil, owner: nil,
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil
        )
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [filter] }
        )

        let items = Dictionary(
            uniqueKeysWithValues: scan.receipts.flatMap(\.items).map { ($0.url.lastPathComponent, $0) }
        )
        #expect(items["Guard.app"]?.removedElsewhere == .byFinder(systemExtensions: CarriedSystemExtensions(names: ["Guard Filter"])))
        #expect(items["Guard.app"]?.isLeftAlone == true)
        #expect(items["Plain.app"]?.removedElsewhere == nil)
        #expect(items["Plain.app"]?.isLeftAlone == false)
    }

    @Test(arguments: ["Vendor/Guard.app", "Vendor/Tools/Guard.app", "Vendor/Tools/2.0/Suite/Guard.app"])
    func anAppInAPackagesOwnFolderKeepsItsRules(place: String) async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        func info(_ identifier: String, _ name: String) throws -> Data {
            try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundleName": name], format: .xml, options: 0
            )
        }
        try directory.file("Applications/\(place)/Contents/Info.plist", contents: info("org.example.guard", "Guard"))
        try directory.file(
            "Applications/\(place)/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension/Contents/Info.plist",
            contents: info("org.example.guard.filter", "Guard Filter")
        )
        try directory.file("Applications/Plain/Plain.app/Contents/Info.plist", contents: info("org.example.plain", "Plain"))
        let listed = PathComponents.of(place).indices.map { PathComponents.of(place)[...$0].joined(separator: "/") }
        let files = ["Plain", "Plain/Plain.app", "Plain/Plain.app/Contents", "Plain/Plain.app/Contents/Info.plist"] + listed
            + ["\(place)/Contents", "\(place)/Contents/Info.plist", "\(place)/Contents/Library"]
            + ["\(place)/Contents/Library/SystemExtensions"]
            + ["\(place)/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension"]
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.guard.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "Applications"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return files.joined(separator: "\n") + "\n"
            default:
                return nil
            }
        }
        let filter = AppExtension(
            identifier: "org.example.guard.filter", name: "Guard Filter", kind: .systemExtension, point: nil, owner: nil,
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil
        )
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [filter] }
        )

        let receipt = try #require(scan.receipts.first)
        #expect(receipt.installedApps == ["Guard", "Plain"])
        let vendor = try #require(receipt.items.first { $0.url.lastPathComponent == "Vendor" })
        #expect(vendor.removedElsewhere != nil)
        #expect(vendor.isLeftAlone)
        let selectable = receipt.selectableRows(canUseHelper: true)
        #expect(!selectable.recommended.contains(vendor.url))
    }

    @Test func nothingOfAPackageIsRecommendedWhileItsAppIsInstalled() {
        let tool = URL(filePath: "/usr/local/lib/example"), app = URL(filePath: "/Applications/Example.app")
        let items = [tool, app].map { PackageReceipt.Item(url: $0, size: 1, requiresPrivileges: false) }
        var receipt = PackageReceipt(
            identifier: "org.example.pkg", version: "1", installDate: nil, volume: URL(filePath: "/"), items: items
        )
        #expect(receipt.selectableRows(canUseHelper: true).recommended == [tool, app])

        receipt.apps = [InstalledApp(url: app, bundleIdentifier: "org.example", name: "Example")]
        #expect(receipt.selectableRows(canUseHelper: true).recommended.isEmpty)
        #expect(receipt.selectableRows(canUseHelper: true).selectable == [tool, app])
    }

    @Test func anAppInAFolderOthersFilledIsNotThePackagesOwn() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let info = try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleIdentifier": "org.example.other", "CFBundleName": "Other"], format: .xml, options: 0
        )
        try directory.file("Applications/Vendor/Other.app/Contents/Info.plist", contents: info)
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.vendor.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "Applications"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return "Vendor\n"
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [] }
        )

        #expect(scan.receipts.first?.installedApps == [])
    }

    @Test func anAppInAFolderOthersFilledLeavesTheRestOfThePackageAlone() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        func info(_ identifier: String, _ name: String) throws -> Data {
            try PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": identifier, "CFBundleName": name], format: .xml, options: 0
            )
        }
        try directory.file("Applications/Vendor/Guard.app/Contents/Info.plist", contents: info("org.example.guard", "Guard"))
        try directory.file(
            "Applications/Vendor/Guard.app/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension/Contents/Info.plist",
            contents: info("org.example.guard.filter", "Guard Filter")
        )
        try directory.file("Library/Application Support/Vendor/settings.json", bytes: 16)
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.vendor.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "/"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return "Applications/Vendor\nLibrary/Application Support/Vendor\nLibrary/Application Support/Vendor/settings.json\n"
            default:
                return nil
            }
        }
        let filter = AppExtension(
            identifier: "org.example.guard.filter", name: "Guard Filter", kind: .systemExtension, point: nil, owner: nil,
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil
        )
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [filter] }
        )

        let items = try #require(scan.receipts.first?.items)
        let isInApplications = { (item: PackageReceipt.Item) in item.url.path(percentEncoded: false).contains("Applications/") }
        #expect(items.first(where: isInApplications)?.removedElsewhere != nil)
        #expect(items.first { !isInApplications($0) }?.removedElsewhere == nil)
    }

    @Test(.permissionsHold) func whatTheAccountCannotReachIsNotGone() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let closed = try directory.directory("Vendor")
        try directory.file("Vendor/Plugins/x", bytes: 16)
        try directory.setPermissions(0o000, of: closed)
        defer { try? directory.setPermissions(0o755, of: closed) }
        let location = closed.path(percentEncoded: false)

        let found = PackageReceipts.topLevel(files: ["Plugins", "Plugins/x"], installLocation: location)
        #expect(!found.onDisk.isEmpty)

        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("org.example.vendor.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "Vendor"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return "Plugins\nPlugins/x\n"
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [] }
        )

        let receipt = try #require(scan.receipts.first)
        #expect(!receipt.nothingLeftOnDisk)
        #expect(receipt.items.map(\.size) == [nil])
        #expect(receipt.selectableRows(canUseHelper: true).recommended.isEmpty)
    }

    @Test func countsTheItemsThatWaitForTheHelper() {
        let daemon = PackageReceipt.Item(
            url: URL(filePath: "/Library/LaunchDaemons/org.example.helper.plist"), size: 10, requiresPrivileges: true
        )
        var refused = PackageReceipt.Item(
            url: URL(filePath: "/usr/bin/example"), size: 10, requiresPrivileges: true
        )
        refused.refusal = .protectedLocation
        let plain = PackageReceipt.Item(url: URL(filePath: "/Users/Shared/Example"), size: 10, requiresPrivileges: false)
        let receipt = PackageReceipt(
            identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"),
            items: [daemon, refused, plain]
        )

        #expect(receipt.itemsWaitingForTheHelper == 1)
    }

    @Test func aRowShowsNoSizeWhileOnlyTheHelperCouldMoveAnything() {
        let daemon = PackageReceipt.Item(
            url: URL(filePath: "/Library/LaunchDaemons/org.example.helper.plist"), size: 10, requiresPrivileges: true
        )
        let receipt = PackageReceipt(
            identifier: "org.example.pkg", version: nil, installDate: nil, volume: URL(filePath: "/"), items: [daemon]
        )

        #expect(receipt.figure(canUseHelper: false) == nil)
        #expect(receipt.figure(canUseHelper: true) == SizeTotal([10]))
    }

    @Test(.launchdHasEveryJob) func leavesTheRestOfAPackageToWhatRemovesItsApp() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let plist = { (object: [String: Any]) in
            try PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)
        }
        try directory.file(
            "Applications/Guard.app/Contents/Info.plist",
            contents: plist(["CFBundleIdentifier": "org.example.guard", "CFBundleName": "Guard"])
        )
        try directory.file(
            "Applications/Guard.app/Contents/Library/SystemExtensions/org.example.guard.filter.systemextension/Contents/Info.plist",
            contents: plist(["CFBundleIdentifier": "org.example.guard.filter", "CFBundleName": "Guard Filter"])
        )
        try directory.file("Library/Application Support/Guard/rules.json", bytes: 16)
        let workspace = "Applications/Citrix Workspace.app"
        try directory.file(
            "\(workspace)/Contents/Info.plist",
            contents: plist(["CFBundleIdentifier": "com.citrix.receiver.nomas", "CFBundleName": "Citrix Workspace"])
        )
        let uninstaller = "Library/Citrix Workspace/Uninstaller/Uninstall Citrix Workspace"
        try directory.file(uninstaller)
        try directory.setPermissions(0o755, of: uninstaller)
        try directory.file("Library/LaunchAgents/com.citrix.UninstallMonitor.plist", contents: plist([
            "Label": "com.citrix.UninstallMonitor",
            "ProgramArguments": [volume.appending(path: uninstaller).path(percentEncoded: false)],
            "WatchPaths": [volume.appending(path: workspace).path(percentEncoded: false)],
        ]))
        try directory.file("Library/Application Support/Citrix Receiver/config.xml", bytes: 16)
        try directory.file("Library/Application Support/Citrix Extra/notes.txt", bytes: 16)
        try directory.file("Library/Application Support/ZeroTier/One/zerotier-one", bytes: 16)
        try directory.file("Library/Application Support/ZeroTier/One/identity.secret", bytes: 16)
        let files = [
            "org.example.guard.pkg": [
                "Applications/Guard.app", "Applications/Guard.app/Contents", "Applications/Guard.app/Contents/Info.plist",
                "Library/Application Support/Guard", "Library/Application Support/Guard/rules.json",
            ],
            "com.citrix.ICAClient": [
                workspace, "\(workspace)/Contents", "\(workspace)/Contents/Info.plist",
                "Library/Application Support/Citrix Receiver",
                "Library/Application Support/Citrix Receiver/config.xml", "Library/Application Support/Citrix Extra",
                "Library/Application Support/Citrix Extra/notes.txt",
            ],
            "com.zerotier.pkg.ZeroTierOne": [
                "Library/Application Support/ZeroTier", "Library/Application Support/ZeroTier/One",
                "Library/Application Support/ZeroTier/One/zerotier-one",
            ],
        ]
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("com.citrix.ICAClient", "com.zerotier.pkg.ZeroTierOne", "org.example.guard.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "/"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return files[arguments[1]]?.joined(separator: "\n")
            default:
                return nil
            }
        }
        let filter = AppExtension(
            identifier: "org.example.guard.filter", name: "Guard Filter", kind: .systemExtension, point: nil, owner: nil,
            url: nil, election: .on, teamIdentifier: nil, reportedState: nil
        )
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [filter] }
        )

        let items = Dictionary(
            uniqueKeysWithValues: scan.receipts.flatMap(\.items).map { ($0.url.lastPathComponent, $0) }
        )
        let finder = RemovedElsewhere.byFinder(systemExtensions: CarriedSystemExtensions(names: ["Guard Filter"]))
        #expect(items["Guard"]?.removedElsewhere == finder)
        #expect(items["Guard"]?.isLeftAlone == true)
        #expect(items["Citrix Receiver"]?.heldBack == .leftToItsUninstaller)
        #expect(items["Citrix Extra"]?.heldBack == nil)
        #expect(items["Citrix Workspace.app"]?.uninstallsItself?.uninstaller == .deletesTheApp)
        #expect(items["Citrix Extra"]?.uninstallsItself == nil)
        #expect(items["zerotier-one"]?.heldBack == .holdsVPNConnections)
    }

    @Test func namesWhatAnAppOfThePackageLeavesInTheSystem() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        try directory.file(
            "Applications/Privileges.app/Contents/Info.plist",
            contents: PropertyListSerialization.data(
                fromPropertyList: ["CFBundleIdentifier": "corp.sap.privileges", "CFBundleName": "Privileges"],
                format: .xml, options: 0
            )
        )
        try directory.file("private/etc/paths.d/PrivilegesCLI", bytes: 16)
        try directory.file("Library/Application Support/Privileges/settings.plist", bytes: 16)
        let files = [
            "corp.sap.privileges.pkg": [
                "Applications/Privileges.app", "Library/Application Support/Privileges",
                "Library/Application Support/Privileges/settings.plist",
            ],
        ]
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("corp.sap.privileges.pkg")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "/"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return files[arguments[1]]?.joined(separator: "\n")
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
            .knowing(copies: [])

        @Sendable func app(at url: URL, team: String?) -> InstalledApp {
            InstalledApp(url: url, bundleIdentifier: "corp.sap.privileges", name: "Privileges", teamIdentifier: team)
        }
        func items(
            signedBy team: String?, beside others: [InstalledApp] = []
        ) async -> [String: PackageReceipt.Item] {
            let scan = await PackageReceipts.list(
                exclusions: .none, pkgutil: pkgutil, environment: environment, systemExtensions: { [] },
                inspect: { app(at: $0, team: team) }, installedApps: { others }
            )
            return Dictionary(
                uniqueKeysWithValues: scan.receipts.flatMap(\.items).map { ($0.url.lastPathComponent, $0) }
            )
        }

        let found = await items(signedBy: "7R5ZEU67FQ")
        #expect(found["Privileges.app"]?.app?.bundleIdentifier == "corp.sap.privileges")
        #expect(found["Privileges.app"]?.leftInTheSystem?.paths == ["/etc/paths.d/PrivilegesCLI"])
        #expect(found["Privileges.app"]?.commandToRunFirst == nil)
        #expect(found["Privileges"]?.app == nil)
        #expect(found["Privileges"]?.leftInTheSystem == nil)

        let unsigned = await items(signedBy: nil)
        #expect(unsigned["Privileges.app"]?.app != nil)
        #expect(unsigned["Privileges.app"]?.leftInTheSystem == nil)
        let older = app(at: try directory.directory("home/Downloads/Privileges.app"), team: "7R5ZEU67FQ")
        let besideACopy = await items(signedBy: "7R5ZEU67FQ", beside: [older])
        #expect(besideACopy["Privileges.app"]?.app != nil)
        #expect(besideACopy["Privileges.app"]?.leftInTheSystem == nil, "the copy that stays uses it")
    }

    /// A receipt's file list leaves out the install prefix, such as `Applications`, so the path is asked about again
    /// without its leading folders, and the answer is believed only if the receipt really installed that path.
    @Test func findsThePackageThatInstalledAnAppUnderAnInstallPrefix() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let app = PathPattern.canonical(try directory.directory("Applications/Example.app"))
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": "Applications"], format: .xml, options: 0),
            encoding: .utf8
        ))
        let asked = Mutex<[String]>([])
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            if arguments.first == "--file-info-plist" {
                asked.withLock { $0.append(arguments[1]) }
                // Answers only for the path as the receipt lists it: the app without the install prefix.
                return arguments[1] == "/Example.app"
                    ? PkgutilAnswer.fileInfo(arguments[1], packages: "com.example.pkg")
                    : PkgutilAnswer.fileInfo(arguments[1])
            }
            return switch arguments.first {
            case "--pkg-info-plist": info
            case "--files": "Example.app\nExample.app/Contents\n"
            default: ""
            }
        }

        let found = await PackageReceipts.receipts(installing: app, exclusions: .none, pkgutil: pkgutil)

        #expect(found.map(\.identifier) == ["com.example.pkg"])
        #expect(asked.withLock { $0 }.first == PathPattern.comparablePath(of: app), "the real path is asked about first")
    }

    @Test func aQuestionLeftUnansweredIsToldApartFromNoPackage() async {
        let runtime = URL(filePath: "/Library/Java/JavaVirtualMachines/org.example.jdk")
        let silent = PackageReceipts.Answers(asking: { _ in nil })
        let answering = PackageReceipts.Answers(asking: { PkgutilAnswer.fileInfo($0[1]) })

        #expect(await PackageReceipts.receipts(installing: runtime, answers: silent).isEmpty)
        #expect(await PackageReceipts.receipts(installing: runtime, answers: answering).isEmpty)
        #expect(silent.lacksAnAnswer && !answering.lacksAnAnswer)
    }

    @Test func findsAPackageInstalledIntoTheAppItself() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let app = PathPattern.canonical(try directory.directory("Applications/Example.app"))
        try directory.file("Applications/Example.app/Contents/Info.plist", bytes: 16)
        // As `pkgutil` matches a path: literally, against the file list relative to the install location.
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--file-info-plist": arguments[1] == "/Contents/Info.plist"
                ? PkgutilAnswer.fileInfo(arguments[1], packages: "org.example.inside", "org.example.other")
                : PkgutilAnswer.fileInfo(arguments[1])
            case "--pkg-info-plist": PkgutilAnswer.packageInfo(
                arguments[1], volume: volume,
                location: arguments[1] == "org.example.other" ? "Applications/Other.app" : "Applications/Example.app"
            )
            case "--files": "Contents\nContents/Info.plist\n"
            default: nil
            }
        }

        let found = await PackageReceipts.receipts(installing: app, exclusions: .none, pkgutil: pkgutil)
        let wroteOnlyTheApp = await PackageReceipts.receipts(writingOnly: app, pkgutil: pkgutil)

        #expect(found.map(\.identifier) == ["org.example.inside"])
        let items = found.first?.items.map { PathPattern.comparablePath(of: $0.url) }
        #expect(items == [PathPattern.comparablePath(of: app)])
        #expect(wroteOnlyTheApp == ["org.example.inside"])
    }

    /// A link the package installed is on the disk even when what it leads to is gone, so the package is not
    /// "Receipt only": `fileExists` follows the link and would call it missing.
    @Test func aDanglingLinkThePackageInstalledIsStillThere() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("usr/local/bin")
        try FileManager.default.createSymbolicLink(
            atPath: directory.url.appending(path: "usr/local/bin/tool").path(percentEncoded: false),
            withDestinationPath: "/nonexistent/peel-test/tool"
        )

        let found = PackageReceipts.topLevel(files: ["usr/local/bin/tool"], installLocation: directory.url.path(percentEncoded: false))

        #expect(found.onDisk.map { ($0 as NSString).lastPathComponent } == ["tool"], "a link whose target is gone was read as removed")
    }

    /// When `pkgutil` does not say what a package installed, nothing is known about what is left, so the list must
    /// not say that nothing of it can be moved. And a package whose details `pkgutil` does not give stays listed,
    /// with its file list unknown, rather than vanishing from the page.
    @Test func aPackageKnownOnlyByNameStaysListedAndUnknown() async throws {
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.quiet")
            default: nil
            }
        }

        let receipt = try #require(await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil).receipts.first, "the package vanished")

        #expect(receipt.identifier == "com.example.quiet")
        #expect(!receipt.isFileListKnown)
        #expect(!receipt.holdsNothingToRemove, "an unknown file list read as \"Nothing Peel moves\"")
        #expect(!receipt.movable(canUseHelper: true).isComplete, "an unknown file list read as a size of zero")
    }

    /// A `pkgid` found that way says only that some package lists a path ending like this one.
    @Test func believesNoPackageThatDidNotInstallThatPath() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let app = PathPattern.canonical(try directory.directory("Applications/Example.app"))
        try directory.directory("Example.app")
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": ""], format: .xml, options: 0),
            encoding: .utf8
        ))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            // The package installed an app of the same name elsewhere, not the one asked about.
            case "--file-info-plist": arguments[1] == "/Example.app"
                ? PkgutilAnswer.fileInfo(arguments[1], packages: "com.example.pkg")
                : PkgutilAnswer.fileInfo(arguments[1])
            case "--pkg-info-plist": info
            case "--files": "Example.app\n"
            default: ""
            }
        }

        #expect(await PackageReceipts.receipts(installing: app, exclusions: .none, pkgutil: pkgutil).isEmpty)
    }

    /// A receipt says the package installed a link. What the link leads to is somebody else's file.
    @Test func offersTheLinkThePackageInstalledAndNotWhatItLeadsTo() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let real = try directory.file("Library/Frameworks/Example.framework/tool")
        try directory.directory("usr/local/bin")
        for name in ["tool", "tool3"] {
            try FileManager.default.createSymbolicLink(
                at: directory.url.appending(path: "usr/local/bin/" + name),
                withDestinationURL: real
            )
        }
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": ""], format: .xml, options: 0),
            encoding: .utf8
        ))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.pkg")
            case "--pkg-info-plist": info
            case "--files": "usr/local/bin/tool\nusr/local/bin/tool3\n"
            default: ""
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let receipt = try #require(
            await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment).receipts.first
        )

        #expect(receipt.items.map(\.url.lastPathComponent) == ["tool", "tool3"])
        #expect(Set(receipt.items.map(\.id)).count == 2)
        #expect(!receipt.items.contains { $0.url.path(percentEncoded: false).contains("Frameworks") })
    }

    /// When `pkgutil` fails, nothing is known about what is installed, so "No Installer Packages" would be wrong.
    @Test func tellsNothingInstalledFromNoAnswerAtAll() async {
        let silent = await PackageReceipts.list(exclusions: .none, pkgutil: { _ in nil })
        #expect(silent.couldNotAsk)
        #expect(silent.receipts.isEmpty)

        let empty = await PackageReceipts.list(exclusions: .none, pkgutil: { _ in PkgutilAnswer.packages() })
        #expect(!empty.couldNotAsk)
        #expect(empty.receipts.isEmpty)
    }

    /// An answer that is not the property list `pkgutil` prints says nothing about what is installed.
    @Test func anAnswerInAnotherFormIsNoAnswer() async {
        let error: PackageReceipts.Pkgutil = { _ in "Error: the receipts could not be read.\n" }
        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: error)

        #expect(scan.couldNotAsk)
        #expect(scan.receipts.isEmpty)
        #expect(PackageReceipts.packageList(in: "com.example.pkg\n") == nil)
        #expect(PackageReceipts.packageList(in: PkgutilAnswer.packages("com.example.pkg")) == ["com.example.pkg"])
    }

    /// "Receipt only" is a fact about the disk. Hiding an item behind an exclusion does not make it true.
    @Test func doesNotCallAPackageForgottenBecauseItsItemsWereFilteredOut() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let app = PathPattern.canonical(try directory.directory("Applications/Example.app"))
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": ""], format: .xml, options: 0),
            encoding: .utf8
        ))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.pkg")
            case "--pkg-info-plist": info
            case "--files": "Applications/Example.app\n"
            default: ""
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let excluded = try #require(
            await PackageReceipts.list(exclusions: Exclusions(paths: [app]), pkgutil: pkgutil, environment: environment)
                .receipts.first
        )
        #expect(excluded.items.isEmpty)
        #expect(!excluded.nothingLeftOnDisk)

        try FileManager.default.removeItem(at: app)
        let gone = try #require(
            await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment).receipts.first
        )
        #expect(gone.nothingLeftOnDisk)
    }

    /// When `pkgutil --files` fails or runs out of time, the file list is unknown. That is not a package with
    /// nothing left on disk, so it must not get the "Receipt only" badge.
    @Test func aFileListThatDidNotComeIsNotAPackageWithNothingLeft() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": ""], format: .xml, options: 0),
            encoding: .utf8
        ))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.pkg")
            case "--pkg-info-plist": info
            default: nil
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let receipt = try #require(
            await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment).receipts.first
        )

        #expect(!receipt.isFileListKnown)
        #expect(!receipt.nothingLeftOnDisk)
        #expect(receipt.items.isEmpty)
    }

    /// A receipt can name a path `RemovalGuard` refuses, such as a file in `/usr/local/bin` or one inside Mail.
    /// Such an item is listed and left alone, rather than offered and then refused at the move.
    @Test func leavesAloneWhatTheGuardWouldRefuse() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let app = PathPattern.canonical(try directory.directory("Applications/Example.app"))
        let rules = PathPattern.canonical(try directory.directory("home/Library/Mail/V10/MailData/Example"))
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": ""], format: .xml, options: 0),
            encoding: .utf8
        ))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.pkg")
            case "--pkg-info-plist": info
            case "--files": "Applications/Example.app\nhome/Library/Mail/V10/MailData/Example\n"
            default: ""
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let receipt = try #require(
            await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment).receipts.first
        )

        #expect(receipt.items.first { $0.url == app }?.isLeftAlone == false)
        #expect(receipt.items.first { $0.url == rules }?.isLeftAlone == true)
        #expect(receipt.items.first { $0.url == rules }?.refusal == .protectedLocation)
    }

    /// The sign-in package of TeamViewer installs into the folder itself, and puts a `Component.plist` there too.
    @Test(arguments: [
        ("", "Library/Security/SecurityAgentPlugins/Example.bundle\nLibrary/Application Support/Example\n"),
        ("Library/Security/SecurityAgentPlugins", "Component.plist\nExample.bundle\nExample.bundle/Contents\n"),
    ])
    func leavesAloneASignInPlugIn(location: String, files: String) async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        try directory.directory("Library/Security/SecurityAgentPlugins/Example.bundle/Contents")
        try directory.file("Library/Security/SecurityAgentPlugins/Component.plist")
        try directory.directory("Library/Application Support/Example")
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.pkg")
            case "--pkg-info-plist": PkgutilAnswer.packageInfo("com.example.pkg", volume: volume, location: location)
            case "--files": files
            default: ""
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let receipt = try #require(
            await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment).receipts.first
        )

        #expect(receipt.items.count == 2)
        for item in receipt.items {
            #expect(item.heldBack == (item.url.lastPathComponent == "Example" ? nil : .signInPlugIn))
        }
    }

    /// An item that needs an administrator is left alone when the helper would refuse it. The helper refuses
    /// items outside the folders it serves, anything in `/Applications` that is not an app, and, in a folder
    /// command-line tools are linked into, anything but a link that leads nowhere.
    @Test(.permissionsHold) func leavesAloneWhatTheHelperWouldRefuse() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url).path(percentEncoded: false)
        let served = PathPattern.canonical(try directory.directory("root/Library/Application Support/Example"))
        let vendor = PathPattern.canonical(try directory.directory("root/Library/Example"))
        let tools = PathPattern.canonical(try directory.directory("root/Applications/Example Tools"))
        let bin = PathPattern.canonical(try directory.directory("root/usr/local/bin"))
        try directory.file("root/usr/local/bin/tool")
        try FileManager.default.createSymbolicLink(
            atPath: bin.appending(path: "linked").path(percentEncoded: false),
            withDestinationPath: "tool"
        )
        try FileManager.default.createSymbolicLink(
            atPath: bin.appending(path: "gone").path(percentEncoded: false),
            withDestinationPath: "/Applications/Gone.app/Contents/MacOS/gone"
        )
        for folder in [served, vendor, tools, bin] {
            try directory.setPermissions(0o555, of: folder)
        }
        defer {
            for folder in [served, vendor, tools, bin] {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o755],
                    ofItemAtPath: folder.path(percentEncoded: false)
                )
            }
        }
        let info = try #require(String(
            data: PropertyListSerialization.data(fromPropertyList: ["volume": volume, "install-location": ""], format: .xml, options: 0),
            encoding: .utf8
        ))
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages("com.example.pkg")
            case "--pkg-info-plist": info
            case "--files": "root/Library/Application Support/Example\nroot/Library/Example\nroot/Applications/Example Tools\nroot/usr/local/bin/tool\nroot/usr/local/bin/linked\nroot/usr/local/bin/gone\n"
            default: ""
            }
        }
        let environment = SearchEnvironment(
            homeDirectory: directory.url.appending(path: "home"),
            rootDirectory: directory.url.appending(path: "root")
        )

        let receipt = try #require(
            await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment).receipts.first
        )
        func item(_ url: URL) throws -> PackageReceipt.Item {
            try #require(receipt.items.first { $0.url == url })
        }

        #expect(try item(served).requiresPrivileges)
        #expect(try item(served).isLeftAlone == false)
        #expect(try item(vendor).isLeftAlone == true)
        #expect(try item(tools).isLeftAlone == true)
        #expect(try [item(vendor), item(tools)].map(\.heldBack) == [.beyondTheHelper, .beyondTheHelper])
        func tool(_ name: String) throws -> PackageReceipt.Item {
            try #require(
                receipt.items.first {
                    $0.url.deletingLastPathComponent().lastPathComponent == "bin" && $0.url.lastPathComponent == name
                }
            )
        }
        #expect(try tool("tool").isLeftAlone == true, "a file in a folder only links leave was offered")
        #expect(try tool("linked").isLeftAlone == true, "a link that leads somewhere was offered")
        #expect(try tool("gone").isLeftAlone == false)
    }

    @Test func knowsWhatApplesPackagesInstalledOnThisMac() async throws {
        let directory = try TemporaryDirectory()
        let applicationSupport = URL(filePath: "/Library/Application Support", directoryHint: .isDirectory)

        #expect(await PackageReceipts.isInstalledByApple(applicationSupport))
        #expect(await PackageReceipts.isInstalledByApple(directory.url) == false)
    }

    @Test func countsOnlyApplesPackagesThatInstallAtTheRoot() async {
        func answering(location: String, package: String = "com.apple.pkg.Example") -> PackageReceipts.Pkgutil {
            { arguments in
                switch arguments.first {
                case "--file-info-plist": PkgutilAnswer.fileInfo(arguments[1], packages: package)
                case "--pkg-info-plist": PkgutilAnswer.packageInfo(package, location: location)
                default: nil
                }
            }
        }
        let url = URL(filePath: "/Library/Example Kit/Example", directoryHint: .isDirectory)

        #expect(await PackageReceipts.isInstalledByApple(url, pkgutil: answering(location: "/")))
        #expect(await PackageReceipts.isInstalledByApple(url, pkgutil: answering(location: "")))
        #expect(await PackageReceipts.isInstalledByApple(url, pkgutil: answering(location: "Library/Apple/")) == false)
        #expect(
            await PackageReceipts.isInstalledByApple(url, pkgutil: answering(location: "/", package: "org.example.pkg"))
                == false
        )
    }

    @Test func anItemTwoPackagesListIsHeldBackInBoth() async throws {
        let directory = try TemporaryDirectory()
        let volume = directory.url.appending(path: "root", directoryHint: .isDirectory)
        try directory.file("root/Vendor Shared/shared.db", bytes: 16)
        try directory.file("root/Vendor Own/own.db", bytes: 16)
        let files = [
            "com.example.one": "Vendor Shared\nVendor Shared/shared.db\nVendor Own\nVendor Own/own.db\n",
            "com.example.two": "Vendor Shared\nVendor Shared/shared.db\n",
        ]
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist":
                return PkgutilAnswer.packages("com.example.one", "com.example.two")
            case "--pkg-info-plist":
                let info = ["volume": volume.path(percentEncoded: false), "install-location": "/"]
                let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                return data.flatMap { String(data: $0, encoding: .utf8) }
            case "--files":
                return files[arguments[1]]
            default:
                return nil
            }
        }
        let environment = SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)

        let scan = await PackageReceipts.list(exclusions: .none, pkgutil: pkgutil, environment: environment)

        let items = scan.receipts.flatMap(\.items)
        let shared = items.filter { $0.url.lastPathComponent == "Vendor Shared" }
        #expect(shared.count == 2)
        #expect(shared.allSatisfy { $0.heldBack == .listedByAnotherPackage })
        #expect(items.first { $0.url.lastPathComponent == "Vendor Own" }?.heldBack == nil)
    }

    @Test func anItemInsideWhatAnotherPackageListsIsHeldBackInBoth() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        for file in ["engine.dylib", "effects.dylib"] { try directory.file("Vendor Suite/\(file)") }
        let files = [
            "org.example.suite.1": "Vendor Suite\nVendor Suite/engine.dylib\n",
            "org.example.suite.2": "Vendor Suite\nVendor Suite/engine.dylib\nVendor Suite/effects.dylib\n",
        ]
        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: Self.packages(files, on: volume, at: "/"),
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
        )

        let items = scan.receipts.flatMap(\.items)
        #expect(items.map(\.url.lastPathComponent) == ["engine.dylib", "Vendor Suite"])
        #expect(items.allSatisfy { $0.heldBack == .listedByAnotherPackage })
    }

    /// Each version of Python from python.org is a package of its own that writes into the same framework.
    @Test(arguments: [["1.0"], ["1.0", "2.0"]])
    func aFrameworkIsAPackagesOnlyWithEveryVersionInIt(versions: [String]) async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let framework = "Library/Frameworks/Example.framework"
        for version in versions {
            try directory.file("\(framework)/Versions/\(version)/Example")
            try directory.file("\(framework)/Versions/\(version)/Resources/Info.plist")
            try directory.file("\(framework)/Versions/\(version)/lib/added-later.py")
        }
        for (link, place) in [("Versions/Current", versions[0]), ("Resources", "Versions/Current/Resources")] {
            try FileManager.default.createSymbolicLink(
                atPath: directory.url.appending(path: "\(framework)/\(link)").path(percentEncoded: false),
                withDestinationPath: place
            )
        }
        // An installer leaves them to root.
        let closed = ["\(framework)/Versions", framework, "Library/Frameworks"].map { directory.url.appending(path: $0) }
        for folder in closed { try directory.setPermissions(0o555, of: folder) }
        defer { for folder in closed.reversed() { try? directory.setPermissions(0o755, of: folder) } }
        let files = Dictionary(uniqueKeysWithValues: versions.map { version in
            let own = "Versions/\(version)"
            return ("org.example.framework-\(version)", [
                "Resources", "Versions", "Versions/Current", own, "\(own)/Example", "\(own)/Resources",
                "\(own)/Resources/Info.plist", "\(own)/lib",
            ].joined(separator: "\n"))
        })

        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: Self.packages(files, on: volume, at: framework),
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
        )

        #expect(scan.receipts.count == versions.count)
        for receipt in scan.receipts {
            let own = String(receipt.identifier.suffix(3))
            #expect(receipt.itemsLeftForAnAdministrator.map(\.url.lastPathComponent)
                == [versions.count == 1 ? "Example.framework" : own])
            for item in receipt.items where versions.count > 1 && item.url.lastPathComponent != own {
                #expect(item.isLeftAlone && item.alsoHeldBack == .listedByAnotherPackage, "\(item.url.path)")
            }
        }
    }

    /// The documentation of Python goes inside its framework, from a package of its own.
    @Test func whatAPackageAddsInsideTheFrameworkOfAnotherIsItsOwn() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let framework = "Library/Frameworks/Example.framework"
        for file in ["Example", "Resources/Info.plist", "Resources/Manual/index.html"] {
            try directory.file("\(framework)/\(file)")
        }
        let files = [
            "org.example.framework": "Example\nResources\nResources/Info.plist\n",
            "org.example.manual": "index.html\n",
        ]
        let scan = await PackageReceipts.list(
            exclusions: .none,
            pkgutil: Self.packages(
                files, on: volume, at: framework, elsewhere: ["org.example.manual": "\(framework)/Resources/Manual"]
            ),
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
        )

        let items = scan.receipts.flatMap(\.items)
        #expect(items.map(\.url.lastPathComponent) == ["Example.framework", "index.html"])
        #expect(items.allSatisfy { $0.heldBack == nil && $0.alsoHeldBack == nil })
    }

    /// A patch lists only the parts of an app it replaced.
    @Test func aPartOfAnAppThatAPatchReplacedIsHeldBackInBoth() async throws {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let app = "Applications/Example.app"
        for file in ["Info.plist", "MacOS/Example"] { try directory.file("\(app)/Contents/\(file)") }
        let patch = "Example.app\nExample.app/Contents\nExample.app/Contents/MacOS\nExample.app/Contents/MacOS/Example\n"
        let files = [
            "org.example.app": patch + "Example.app/Contents/Info.plist\n",
            "org.example.app.patch": patch,
        ]
        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: Self.packages(files, on: volume, at: "Applications"),
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume)
        )

        let items = scan.receipts.flatMap(\.items)
        #expect(items.map(\.url.lastPathComponent) == ["Example.app", "MacOS"])
        #expect(items.allSatisfy { $0.heldBack == .listedByAnotherPackage })
    }

    private static func packages(
        _ files: [String: String], on volume: URL, at location: String, elsewhere: [String: String] = [:]
    ) -> PackageReceipts.Pkgutil {
        { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages(files.keys.sorted())
            case "--pkg-info-plist":
                PkgutilAnswer.packageInfo(
                    arguments[1], volume: volume.path(percentEncoded: false),
                    location: elsewhere[arguments[1]] ?? location
                )
            case "--files": files[arguments[1]]
            default: nil
            }
        }
    }

    @Test func readsTheProductVersionFromTheInstallHistory() throws {
        let directory = try TemporaryDirectory()
        let entries: [[String: Any]] = [
            ["displayName": "Older", "displayVersion": "1.0", "packageIdentifiers": ["org.example.a"],
             "date": Date(timeIntervalSince1970: 1)],
            ["displayName": "Tools", "displayVersion": "26.5", "packageIdentifiers": ["org.example.a"],
             "date": Date(timeIntervalSince1970: 2)],
            ["displayName": "Plain", "displayVersion": "", "packageIdentifiers": ["org.example.b"],
             "date": Date(timeIntervalSince1970: 2)],
        ]
        try directory.file(
            "Library/Receipts/InstallHistory.plist",
            contents: PropertyListSerialization.data(fromPropertyList: entries, format: .xml, options: 0)
        )

        let history = InstallHistory.entries(onVolume: directory.url)

        #expect(history["org.example.a"] == InstallHistory.Entry(name: "Tools", version: "26.5"))
        #expect(history["org.example.b"] == InstallHistory.Entry(name: "Plain", version: nil))
    }

    @Test func aQuestionNamesAReceiptByANameOnlyItHas() {
        func receipt(_ identifier: String, _ name: String?) -> PackageReceipt {
            var receipt = PackageReceipt(
                identifier: identifier, version: "1", installDate: nil, volume: URL(filePath: "/"), items: []
            )
            receipt.name = name
            return receipt
        }

        let names = PackageReceipt.names(of: [
            receipt("org.example.word", "Office"), receipt("org.example.excel", "Office"),
            receipt("org.example.tool", "Tool"), receipt("org.example.plain", nil),
        ])

        #expect(names == ["org.example.word", "org.example.excel", "Tool", "org.example.plain"])
    }

    @Test func neverOffersWhatMacOSKeepsUnderApplesName() {
        let files = ["Library/Preferences/com.apple.example.plist", "Library/Preferences/org.example.vendor.plist"]
        let found = PackageReceipts.topLevel(files: files, installLocation: "/", exists: { _ in true })
        #expect(found.onDisk == files.map { "/" + $0 })
        #expect(found.offered == ["/Library/Preferences/org.example.vendor.plist"])
    }
}
