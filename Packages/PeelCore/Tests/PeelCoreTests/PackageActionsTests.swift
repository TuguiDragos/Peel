import Foundation
@testable import PeelCore
import Synchronization
import Testing

/// A receipt is two files in `private/var/db/receipts` on the volume the package went to, and macOS counts the
/// package as installed only while they are there. Forgetting a receipt moves both to the Trash, so History can
/// put them back. `pkgutil --forget` would delete them for good, and they are the only record of what the
/// package installed.
struct PackageActionsTests {
    private func receipt(_ identifier: String, on volume: URL) -> PackageReceipt {
        PackageReceipt(
            identifier: identifier, version: "1.0", installDate: nil, volume: volume,
            items: [], nothingLeftOnDisk: true
        )
    }

    @Test func knowsWhenAReceiptChanged() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("private/var/db/receipts")
        let receipt = try directory.file("private/var/db/receipts/org.example.pkg.plist", bytes: 16)
        let written = Date(timeIntervalSince1970: 1_790_000_000)
        func date(_ date: Date, of item: URL) throws {
            let path = item.path(percentEncoded: false)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        }
        try date(written, of: folder)
        try date(written, of: receipt)

        #expect(PackageActions.receiptsChanged(onVolume: directory.url) == written)
        // An upgrade rewrites a receipt in place, which leaves the folder's own date as it was.
        let upgraded = written + 3_600
        try date(upgraded, of: receipt)
        #expect(PackageActions.receiptsChanged(onVolume: directory.url) == upgraded)
        #expect(PackageActions.receiptsChanged(onVolume: directory.url.appending(path: "elsewhere")) == nil)
    }

    @Test func aReceiptIsItsTwoFiles() throws {
        let directory = try TemporaryDirectory()
        try directory.file("private/var/db/receipts/com.example.tool.bom")
        try directory.file("private/var/db/receipts/com.example.tool.plist")
        try directory.file("private/var/db/receipts/com.example.tool.extra.plist")

        let files = PackageActions.receiptFiles(of: "com.example.tool", onVolume: directory.url)

        #expect(files.map(\.lastPathComponent).sorted() == ["com.example.tool.bom", "com.example.tool.plist"])
    }

    @Test func namesAReceiptAsTheDiskWritesIt() throws {
        let directory = try TemporaryDirectory()
        try directory.file("private/var/db/receipts/com.Example.Tool.bom")
        try directory.file("private/var/db/receipts/com.Example.Tool.plist")

        let files = PackageActions.receiptFiles(of: "com.example.tool", onVolume: directory.url)

        #expect(files.map(\.lastPathComponent).sorted() == ["com.Example.Tool.bom", "com.Example.Tool.plist"])
    }

    /// The identifier becomes part of a file name, so one that could name anything other than a plain file in
    /// the receipts folder names nothing.
    @Test func anIdentifierThatIsAPathNamesNoReceipt() throws {
        let directory = try TemporaryDirectory()
        try directory.file("private/var/db/victim.bom")
        try directory.file("private/var/db/receipts/.hidden.plist")

        for identifier in ["../victim", "a/b", ".hidden", "", ".", ".."] {
            #expect(PackageActions.receiptFiles(of: identifier, onVolume: directory.url).isEmpty, "\(identifier.debugDescription) named a file")
        }
    }

    @Test func forgettingMovesTheReceiptToTheTrashThroughTheHelper() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("private/var/db/receipts/com.example.tool.bom")
        try directory.file("private/var/db/receipts/com.example.tool.plist")
        let asked = Mutex<[String]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"),
                rootDirectory: directory.url
            ),
            moveThroughHelper: answered { urls in
                asked.withLock { $0 += urls.map(\.lastPathComponent) }
                return TrashResult(trashed: urls.map { TrashedItem(originalURL: $0, trashedURL: $0, date: .now) })
            },
            moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )

        let result = await PackageActions.forget(
            [receipt("com.example.tool", on: directory.url)], through: service, pkgutil: Self.nothingOnDisk
        )

        #expect(asked.withLock { $0 }.sorted() == ["com.example.tool.bom", "com.example.tool.plist"])
        #expect(result.trashed.count == 2, "History needs both, or the receipt cannot be put back whole")
        #expect(result.failures.isEmpty)
    }

    @Test func aPackageInstalledForOneAccountKeepsItsReceiptInThatAccountsLibrary() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("home/Library/Receipts/org.example.solo.bom")
        try directory.file("home/Library/Receipts/org.example.solo.plist")
        let home = PathPattern.canonical(directory.url.appending(path: "home", directoryHint: .isDirectory))
        let asked = Mutex<[String]>([])
        let moved = Mutex<[String]>([])
        let service = TrashService(
            environment: SearchEnvironment(homeDirectory: home, rootDirectory: directory.url),
            moveThroughHelper: answered { urls in
                asked.withLock { $0 += urls.map(\.lastPathComponent) }
                return TrashResult()
            },
            moveToTrash: { url in
                moved.withLock { $0.append(url.lastPathComponent) }
                return url
            }
        )

        let result = await PackageActions.forget(
            [receipt("org.example.solo", on: home)], through: service, pkgutil: Self.nothingOnDisk
        )

        #expect(asked.withLock { $0 }.isEmpty, "The helper serves no folder of a home")
        #expect(moved.withLock { $0 }.sorted() == ["org.example.solo.bom", "org.example.solo.plist"])
        #expect(result.failures.isEmpty)
    }

    @Test func onlyAReceiptOutsideTheHomeFolderTakesTheHelperToForget() {
        let home = URL(filePath: "/Users/example", directoryHint: .isDirectory)

        #expect(PackageActions.forgettingNeedsTheHelper(receipt("org.example.solo", on: URL(filePath: "/")), home: home))
        #expect(!PackageActions.forgettingNeedsTheHelper(receipt("org.example.solo", on: home), home: home))
        #expect(PackageActions.forgettingNeedsTheHelper(
            receipt("org.example.solo", on: URL(filePath: "/Volumes/Other", directoryHint: .isDirectory)), home: home
        ))
    }

    @Test func forgetAllTakesOnlyThisAccountsReceiptsWhileTheHelperCannotAct() {
        let home = URL(filePath: "/Users/example", directoryHint: .isDirectory)
        let receipts = [receipt("org.example.disk", on: URL(filePath: "/")), receipt("org.example.solo", on: home)]

        #expect(PackageActions.forgettableNow(receipts, canUseHelper: false, home: home).map(\.identifier) == [
            "org.example.solo",
        ])
        #expect(PackageActions.forgettableNow(receipts, canUseHelper: true, home: home).count == 2)
    }

    @Test func aReceiptInTheHomeFolderCountsAsAChange() throws {
        let directory = try TemporaryDirectory()
        let root = directory.url.appending(path: "root", directoryHint: .isDirectory)
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("root/private/var/db/receipts/org.example.one.plist")
        let before = try #require(PackageActions.receiptsChanged(root: root, home: home))

        let later = Date(timeIntervalSinceNow: 60)
        let file = try directory.file("home/Library/Receipts/org.example.solo.plist")
        try FileManager.default.setAttributes(
            [.modificationDate: later], ofItemAtPath: file.path(percentEncoded: false)
        )

        #expect(try #require(PackageActions.receiptsChanged(root: root, home: home)) > before)
    }

    @Test func forgetsSeveralReceiptsInOneRemoval() async throws {
        let directory = try TemporaryDirectory()
        for name in ["com.example.one", "com.example.two"] {
            try directory.file("private/var/db/receipts/\(name).bom")
            try directory.file("private/var/db/receipts/\(name).plist")
        }
        let requests = Mutex<[[String]]>([])
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"),
                rootDirectory: directory.url
            ),
            moveThroughHelper: answered { urls in
                requests.withLock { $0.append(urls.map(\.lastPathComponent).sorted()) }
                return TrashResult(trashed: urls.map { TrashedItem(originalURL: $0, trashedURL: $0, date: .now) })
            },
            moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
        let receipts = ["com.example.one", "com.example.gone", "com.example.two"].map { receipt($0, on: directory.url) }

        let result = await PackageActions.forget(receipts, through: service, pkgutil: Self.nothingOnDisk)

        #expect(requests.withLock { $0 } == [[
            "com.example.one.bom", "com.example.one.plist", "com.example.two.bom", "com.example.two.plist",
        ]])
        #expect(result.trashed.count == 4)
        #expect(result.failures.map(\.url.lastPathComponent) == ["com.example.gone.plist"])
    }

    /// Forget All and a receipt's own question say nothing on the receipt is left, so a receipt whose package came
    /// back while the question was open stays.
    @Test func aReceiptWhosePackageCameBackStays() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("private/var/db/receipts/org.example.back.bom")
        try directory.file("private/var/db/receipts/org.example.back.plist")
        let installed = try directory.directory("installed")
        let read = receipt("org.example.back", on: directory.url)
        try directory.file("installed/Back.app/Contents/Info.plist")
        let moved = Mutex<[URL]>([])

        let service = Self.service(in: directory.url) { urls in moved.withLock { $0 += urls } }

        let result = await PackageActions.forget([read], through: service, pkgutil: Self.installing(at: installed))

        #expect(moved.withLock { $0 }.isEmpty)
        #expect(result.failures.map(\.reason) == [.changedSinceScan, .changedSinceScan])
    }

    @Test func aReceiptPkgutilDoesNotDescribeStays() async throws {
        let directory = try TemporaryDirectory()
        try directory.file("private/var/db/receipts/org.example.quiet.bom")
        try directory.file("private/var/db/receipts/org.example.quiet.plist")
        let moved = Mutex<[URL]>([])
        let service = Self.service(in: directory.url) { urls in moved.withLock { $0 += urls } }

        let result = await PackageActions.forget(
            [receipt("org.example.quiet", on: directory.url)], through: service, pkgutil: { _ in nil }
        )

        #expect(moved.withLock { $0 }.isEmpty)
        #expect(result.failures.map(\.reason) == [.changeNotKnown, .changeNotKnown])
    }

    /// Tells `moved` what goes through the helper, and moves it as the helper would.
    private static func service(in root: URL, moved: @escaping @Sendable ([URL]) -> Void) -> TrashService {
        TrashService(
            environment: SearchEnvironment(homeDirectory: root.appending(path: "home"), rootDirectory: root),
            moveThroughHelper: answered { urls in
                moved(urls)
                return TrashResult(trashed: urls.map { TrashedItem(originalURL: $0, trashedURL: $0, date: .now) })
            },
            moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )
    }

    /// `pkgutil` describing a made-up package installed at `/` as `Applications/<identifier>.app`, which no Mac holds,
    /// so nothing on its receipt is on the disk.
    private static let nothingOnDisk: PackageReceipts.Pkgutil = { arguments in
        answering(arguments, installLocation: "/") { "Applications/\($0).app" }
    }

    /// `pkgutil` describing a made-up package installed in `folder` as `Back.app`.
    private static func installing(at folder: URL) -> PackageReceipts.Pkgutil {
        let location = folder.path(percentEncoded: false)
        return { arguments in
            answering(arguments, installLocation: location) { _ in
                "Back.app\nBack.app/Contents\nBack.app/Contents/Info.plist"
            }
        }
    }

    private static func answering(
        _ arguments: [String], installLocation: String, files: (String) -> String
    ) -> String? {
        let asked = arguments.first == "--volume" ? Array(arguments.dropFirst(2)) : arguments
        guard asked.count >= 2 else { return nil }
        switch asked[0] {
        case "--pkg-info-plist":
            let info: [String: Any] = ["pkgid": asked[1], "volume": "/", "install-location": installLocation]
            let data = try? PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            return data.flatMap { String(data: $0, encoding: .utf8) }
        case "--files":
            return files(asked[1])
        default:
            return nil
        }
    }

    /// A receipt that is not there is a failure the user is told about, not a silent success, and it names the
    /// receipt rather than the disk it was looked for on.
    @Test func aReceiptThatIsNotThereIsAFailure() async throws {
        let directory = try TemporaryDirectory()
        let service = TrashService(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home"),
                rootDirectory: directory.url
            ),
            moveToTrash: { _ in throw CocoaError(.fileWriteNoPermission) }
        )

        let result = await PackageActions.forget([receipt("com.example.gone", on: directory.url)], through: service)

        #expect(result.trashed.isEmpty)
        #expect(result.failures.map(\.url.lastPathComponent) == ["com.example.gone.plist"])
        #expect(result.failures.map(\.reason) == [.failed(PackageActions.misplacedReceipt)])

        try directory.directory("private/var/db/receipts")
        let forgotten = await PackageActions.forget([receipt("com.example.gone", on: directory.url)], through: service)
        #expect(forgotten.failures.map(\.reason) == [.failed(PackageActions.forgottenReceipt)], "it was forgotten already")
    }
}
