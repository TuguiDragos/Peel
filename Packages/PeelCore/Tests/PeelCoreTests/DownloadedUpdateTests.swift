import Foundation
@testable import PeelCore
import Testing

struct DownloadedUpdateTests {
    private let updater = "Library/Caches/tide-updater"

    private func info(_ identifier: String?, _ version: String, build: String? = nil) throws -> Data {
        var info = ["CFBundleShortVersionString": version]
        info["CFBundleIdentifier"] = identifier
        info["CFBundleVersion"] = build
        return try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    }

    private func run(_ tool: String, _ arguments: [String], in folder: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.currentDirectoryURL = folder
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(tool) \(arguments) failed")
    }

    /// Packs `<name>.app`, with a helper app inside it, as `zip` does.
    private func pack(
        _ name: String, _ info: Data, as archive: String, options: [String] = ["-qr"],
        in directory: borrowing TemporaryDirectory
    ) throws {
        let build = "Build-\(UUID().uuidString)"
        try directory.file("\(build)/\(name).app/Contents/Info.plist", contents: info)
        try directory.file(
            "\(build)/\(name).app/Contents/Frameworks/\(name) Helper.app/Contents/Info.plist",
            contents: try self.info("org.example.helper", "9.9")
        )
        let target = directory.url.appending(path: archive)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try run(
            "/usr/bin/zip", options + [target.path(percentEncoded: false), "\(name).app"],
            in: directory.url.appending(path: build)
        )
    }

    private func packVelopack(
        _ version: String, id: String = "TideTables", as archive: String, in directory: borrowing TemporaryDirectory
    ) throws {
        let build = "Build-\(UUID().uuidString)"
        try directory.file("\(build)/\(id).nuspec", contents: velopackManifest(id: id, version))
        try directory.file("\(build)/lib/app/Contents/Info.plist", contents: try info("org.example.tide", "tables"))
        let target = directory.url.appending(path: archive)
        try FileManager.default.createDirectory(
            at: target.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try run(
            "/usr/bin/zip", ["-qr", target.path(percentEncoded: false), "."],
            in: directory.url.appending(path: build)
        )
    }

    /// The release notes hold what looks like another version, which the manifest's own is not taken from.
    private func velopackManifest(id: String, _ version: String) -> Data {
        Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <package xmlns="http://schemas.microsoft.com/packaging/2010/07/nuspec.xsd"><metadata>
        <id>\(id)</id><title>Tide &amp; Tables</title><version>\(version)</version>
        <releaseNotes><![CDATA[ Drops <version>0.1</version> ]]></releaseNotes>
        </metadata></package>
        """.utf8)
    }

    @Test func readsAnUpdateWhereEachUpdaterKeepsIt() throws {
        let directory = try TemporaryDirectory()
        let caches = directory.url.appending(path: "Library/Caches", directoryHint: .isDirectory)
        let sparkle = "Library/Caches/org.example.notes/org.sparkle-project.Sparkle"
        try directory.file(
            "\(sparkle)/Installation/aB3/xY9/Notes.app/Contents/Info.plist",
            contents: try info("org.example.notes", "4.2", build: "183")
        )
        try directory.file(
            "\(sparkle)/Launcher/cD4/Updater.app/Contents/Info.plist",
            contents: try info("org.sparkle-project.Sparkle.Updater", "2.9.6")
        )
        try directory.file(
            "Library/Caches/org.example.studio.ShipIt/update.a1/Studio.app/Contents/Info.plist",
            contents: try info("org.example.studio", "7.0")
        )
        try pack("Tide", try info("org.example.tide", "0.1.18"), as: "\(updater)/pending/Tide-mac.zip", in: directory)
        try pack("Tide", try info("org.example.tide", "0.1.17"), as: "\(updater)/update.zip", in: directory)
        try directory.file("\(updater)/pending/update-info.json", contents: Data(#"{"fileName":"Tide-mac.zip"}"#.utf8))
        try packVelopack(
            "2026.1223.1-lazer", as: "Library/Caches/velopack/TideTables/packages/TideTables-osx-full.nupkg",
            in: directory
        )

        func newest(_ folder: String, _ updater: DownloadedUpdate.Updater) -> [String?] {
            let update = DownloadedUpdate.newest(
                in: caches.appending(path: folder, directoryHint: .isDirectory), keptBy: updater
            )
            return [update?.app, update?.name, update?.version.text, update?.version.build]
        }
        #expect(newest("org.example.notes/org.sparkle-project.Sparkle", .sparkle)
            == ["org.example.notes", "Notes", "4.2", "183"])
        #expect(newest("org.example.studio.ShipIt", .squirrel) == ["org.example.studio", "Studio", "7.0", nil])
        #expect(newest("tide-updater", .electronUpdater) == ["org.example.tide", "Tide", "0.1.18", nil])
        #expect(newest("velopack/TideTables", .velopack)
            == ["TideTables", "Tide & Tables", "2026.1223.1-lazer", nil])
    }

    @Test func takesTheNewestOfSeveral() throws {
        let directory = try TemporaryDirectory()
        for (folder, version) in [("update.a1", "1.9"), ("update.b2", "1.10"), ("update.c3", "1.2"), ("other", "2.0")] {
            try directory.file(
                "Tide.ShipIt/\(folder)/Tide.app/Contents/Info.plist", contents: try info("org.example.tide", version)
            )
        }
        for version in ["2.0.0", "2.0.1-beta.2", "1.9.9"] {
            try packVelopack(version, as: "TideTables/packages/TideTables-\(version)-full.nupkg", in: directory)
        }
        try packVelopack("3.0.0", as: "TideTables/packages/TideTables-3.0.0-delta.nupkg", in: directory)

        let squirrel = directory.url.appending(path: "Tide.ShipIt", directoryHint: .isDirectory)
        let velopack = directory.url.appending(path: "TideTables", directoryHint: .isDirectory)
        #expect(DownloadedUpdate.newest(in: squirrel, keptBy: .squirrel)?.version.text == "1.10")
        #expect(DownloadedUpdate.newest(in: velopack, keptBy: .velopack)?.version.text == "2.0.1-beta.2")
    }

    /// `-0` packs without compressing, and `-fz` writes the ZIP64 records an archive past 4 GB has. `ditto` puts the
    /// extended attributes of each file beside them, in `__MACOSX`.
    @Test func readsAnArchiveHoweverItWasPacked() throws {
        let directory = try TemporaryDirectory()
        let tide = try info("org.example.tide", "3.1")
        for (name, options) in [("deflated", ["-qr"]), ("stored", ["-qr0"]), ("zip64", ["-qr", "-fz"])] {
            try pack("Tide", tide, as: "\(name)-updater/update.zip", options: options, in: directory)
        }
        let plist = try directory.file("Build/Tide.app/Contents/Info.plist", contents: tide)
        let tag = Data("tag".utf8)
        let marked = tag.withUnsafeBytes { bytes in
            setxattr(plist.path(percentEncoded: false), "org.example.tag", bytes.baseAddress, bytes.count, 0, 0)
        }
        try #require(marked == 0)
        try directory.directory("ditto-updater")
        try run(
            "/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", "Tide.app", "../ditto-updater/update.zip"],
            in: directory.url.appending(path: "Build")
        )

        for name in ["deflated", "stored", "zip64", "ditto"] {
            let folder = directory.url.appending(path: "\(name)-updater", directoryHint: .isDirectory)
            #expect(DownloadedUpdate.newest(in: folder, keptBy: .electronUpdater)?.version.text == "3.1", "\(name)")
        }
    }

    @Test func saysNothingOfAnArchiveItCannotReadWhole() throws {
        let directory = try TemporaryDirectory()
        let tide = try info("org.example.tide", "3.1")
        try pack("Tide", tide, as: "whole.zip", in: directory)
        let whole = try Data(contentsOf: directory.url.appending(path: "whole.zip"))
        try directory.file("cut-updater/update.zip", contents: whole.dropLast(40))
        try pack("Tide", tide, as: "locked-updater/update.zip", options: ["-qr", "-P", "secret"], in: directory)
        try pack("Tide", tide, as: "two-updater/update.zip", in: directory)
        try pack("Ebb", tide, as: "two-updater/update.zip", in: directory)
        try directory.directory("linked-updater")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: "linked-updater/update.zip"),
            withDestinationURL: directory.url.appending(path: "whole.zip")
        )
        try directory.file(
            "outside-updater/pending/update-info.json", contents: Data(#"{"fileName":"../../whole.zip"}"#.utf8)
        )
        // The entry of the Info.plist says it holds one byte less than it does.
        var short = whole
        let entry = try #require(whole.range(of: Data("Tide.app/Contents/Info.plist".utf8), options: .backwards))
        short[entry.lowerBound - 46 + 24] -= 1
        try directory.file("short-updater/update.zip", contents: short)

        for name in ["cut", "locked", "two", "linked", "outside", "short", "missing"] {
            let folder = directory.url.appending(path: "\(name)-updater", directoryHint: .isDirectory)
            #expect(DownloadedUpdate.newest(in: folder, keptBy: .electronUpdater) == nil, "\(name)")
        }
        #expect(ZipDirectory.file(in: directory.url.appending(path: "whole.zip"), maximum: tide.count - 1) {
            $0 == "Tide.app/Contents/Info.plist"
        } == nil)
        #expect(ZipDirectory.file(in: directory.url.appending(path: "whole.zip"), maximum: tide.count) {
            $0 == "Tide.app/Contents/Info.plist"
        }?.data == tide)
    }

    @Test func standsBesideEveryCopyOfTheApp() throws {
        let directory = try TemporaryDirectory()
        func copy(_ name: String, _ version: String, build: String? = nil) throws -> URL {
            try directory.file(
                "\(name)/Tide.app/Contents/Info.plist", contents: try info("org.example.tide", version, build: build)
            )
            return directory.url.appending(path: "\(name)/Tide.app", directoryHint: .isDirectory)
        }
        let old = try copy("old", "1.9", build: "19"), same = try copy("same", "2.0", build: "200")
        let nightly = try copy("nightly", "2.0", build: "199"), new = try copy("new", "2.1", build: "210")
        try directory.file(
            "Tide.ShipIt/update.a1/Tide.app/Contents/Info.plist",
            contents: try info("org.example.tide", "2.0", build: "200")
        )
        let update = try #require(DownloadedUpdate.newest(
            in: directory.url.appending(path: "Tide.ShipIt", directoryHint: .isDirectory), keptBy: .squirrel
        ))
        let missing = directory.url.appending(path: "missing/Tide.app", directoryHint: .isDirectory)

        for (copies, standing) in [
            ([same], .installed), ([old], .notInstalledYet), ([nightly], .notInstalledYet), ([new], .older),
            ([same, new], .installed), ([same, old], .notInstalledYet), ([], nil), ([same, missing], nil),
        ] as [([URL], InstallerItem.Update.Standing?)] {
            #expect(update.standing(beside: copies, keptBy: .squirrel) == standing, "\(copies)")
        }
    }

    @Test func anAppVelopackUpdatesTellsItsVersionInItsManifest() throws {
        let directory = try TemporaryDirectory()
        try packVelopack("2.0.0", as: "TideTables/packages/TideTables-full.nupkg", in: directory)
        try directory.file("Tide.app/Contents/Info.plist", contents: try info("org.example.tide", "tables"))
        try directory.file("Tide.app/Contents/MacOS/UpdateMac")
        try directory.file(
            "Tide.app/Contents/Resources/sq.version", contents: velopackManifest(id: "TideTables", "2.0.0")
        )
        let update = DownloadedUpdate.newest(
            in: directory.url.appending(path: "TideTables", directoryHint: .isDirectory), keptBy: .velopack
        )

        let app = directory.url.appending(path: "Tide.app", directoryHint: .isDirectory)
        #expect(update?.standing(beside: [app], keptBy: .velopack) == .installed)
    }
}
