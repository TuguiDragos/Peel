import Foundation
@testable import PeelCore
import Testing

struct OwnUpdatesTests {
    @Test func asksAboutItsOwnUpdatesOnItsOwnOnlyWhileUpdateChecksAreOn() {
        #expect(OwnUpdateCheck.mayAsk(askedByThePerson: true, checksForAppUpdates: true))
        #expect(OwnUpdateCheck.mayAsk(askedByThePerson: true, checksForAppUpdates: false))
        #expect(OwnUpdateCheck.mayAsk(askedByThePerson: false, checksForAppUpdates: true))
        #expect(!OwnUpdateCheck.mayAsk(askedByThePerson: false, checksForAppUpdates: false))
    }

    @Test func readsItsOwnSignedFeedAsTheReleaseWritesIt() throws {
        let feed = """
        <?xml version="1.0" standalone="yes"?><!-- sparkle-sign-warning:
        IMPORTANT: This file was signed by Sparkle. Any modifications to this file requires re-signing this file with \
        generate_appcast or sign_update! The signed signature will be embedded at the end of this file.
        --><rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
            <channel>
                <title>Peel</title>
                <item>
                    <title>1.0.2</title>
                    <pubDate>Fri, 16 Oct 2026 12:00:00 +0200</pubDate>
                    <sparkle:criticalUpdate></sparkle:criticalUpdate>
                    <sparkle:version>261016</sparkle:version>
                    <sparkle:shortVersionString>1.0.2</sparkle:shortVersionString>
                    <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
                    <enclosure url="https://github.com/TuguiDragos/Peel/releases/download/v1.0.2/Peel-1.0.2.dmg" \
        length="21902039" type="application/octet-stream" sparkle:edSignature="SJIZHrsKVqH33o+uqeJLzi1+o7BHT5gquqpypaSOx2vf"></enclosure>
                </item>
            </channel>
        </rss><!-- sparkle-signatures:
        edSignature: jBug6R4cqU+Ivsnuc5vseBntmIm08j46rXbczysF1BygZVmrCJBXQClNwtfnIbjXyUrNSZcYVeTmj0v+Pf9vAA==
        length: 1143
        -->
        """
        for isAppleSilicon in [true, false] {
            let releases = Appcast.releases(in: Data(feed.utf8), systemVersion: "26.0.0", isAppleSilicon: isAppleSilicon)
            let release = try #require(releases?.first)
            #expect(release.version == "261016")
            #expect(release.displayVersion == "1.0.2")
        }
    }

    @Test func installsOnlySignedUpdatesFromItsOwnFeedWhenThePersonChooses() throws {
        let repository = StringCatalogTests.repository
        let plist = try Data(contentsOf: repository.appending(path: "Support/Peel-Info.plist"))
        let info = try #require(try PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])

        #expect(info["SUFeedURL"] as? String == "https://github.com/TuguiDragos/Peel/releases/latest/download/appcast.xml")
        #expect(info["SUPublicEDKey"] as? String == "$(SPARKLE_PUBLIC_ED_KEY)")
        #expect(info["SUVerifyUpdateBeforeExtraction"] as? Bool == true)
        #expect(info["SURequireSignedFeed"] as? Bool == true)
        #expect(info["SUAllowsAutomaticUpdates"] as? Bool == false)
        #expect(info["SUAllowsPackageUpdates"] as? Bool == false)
        #expect(info["SUEnableAutomaticChecks"] as? Bool == true)
        #expect(info["SUEnableSystemProfiling"] == nil)
        #expect(!info.keys.contains { $0.hasPrefix("SUEnable") && $0.hasSuffix("Service") })

        let project = try String(contentsOf: repository.appending(path: "Peel.xcodeproj/project.pbxproj"), encoding: .utf8)
        let keys = project.matches(of: /SPARKLE_PUBLIC_ED_KEY = "?([A-Za-z0-9+\/=]+)"?;/).map { String($0.output.1) }
        #expect(keys.count == 2, "the app's Debug and Release configurations each name the key")
        #expect(Set(keys).count == 1)
        #expect(keys.first.flatMap { Data(base64Encoded: $0) }?.count == 32)
        // Every copy already installed checks the feed and the disk image with this key, so changing it is a
        // rotation that needs its own plan, never an edit.
        #expect(keys.first == "eAlTd7muV2cH25kXo/VTc9vwbLIbpwYDw9Z0PHQ5hVE=")
    }

    @Test func aBuildOfPeelStopsUnlessItsSparkleIsThePinnedOne() throws {
        let project = try String(
            contentsOf: StringCatalogTests.repository.appending(path: "Peel.xcodeproj/project.pbxproj"), encoding: .utf8
        )
        let target = try #require(project.range(of: "/* Peel */ = {\n\t\t\tisa = PBXNativeTarget;"))
        let phases = try #require(project.range(of: "buildPhases = (\n", range: target.upperBound..<project.endIndex))
        let firstPhase = project[phases.upperBound...].prefix { $0 != "\n" }
        #expect(firstPhase.hasSuffix("/* Pinned Sparkle */,"), "the check runs before anything of Peel is built")
        let pinnedSparkleScript = /\/\* Pinned Sparkle \*\/ = \{.*?shellScript = "((?:[^"\\]|\\.)*)";/
        let phase = try #require(project.firstMatch(of: pinnedSparkleScript.dotMatchesNewlines()))
        let script = Self.unescaped(String(phase.output.1))
        let directory = try TemporaryDirectory()
        _ = try directory.file("Scripts/build_sparkle.sh", contents: Data("version=2.11.0\n".utf8))
        let derived = try directory.directory("derived")
        let info = directory.url.appending(
            path: "build/SparkleBuild/Build/Products/Release/Sparkle.framework/Versions/B/Resources/Info.plist"
        )

        let missing = try Self.run(script, sourceRoot: directory.url, derived: derived)
        try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.info(version: "2.10.1").write(to: info)
        let other = try Self.run(script, sourceRoot: directory.url, derived: derived)
        try Self.info(version: "2.11.0").write(to: info)
        let pinned = try Self.run(script, sourceRoot: directory.url, derived: derived)

        #expect(missing.status == 1)
        #expect(missing.said.contains("error: build/SparkleBuild holds no Sparkle."))
        #expect(other.status == 1)
        #expect(other.said.contains("error: build/SparkleBuild holds Sparkle 2.10.1, and"))
        #expect(other.said.contains("Scripts/build_sparkle.sh pins 2.11.0. Move build/SparkleSource to the Trash"))
        #expect(pinned.status == 0)
        #expect(FileManager.default.fileExists(atPath: derived.appending(path: "pinned-sparkle.stamp").path()))
    }

    /// A string of the project file as the shell gets it: `\n` a line break, `\"` a quote, `\\` a backslash.
    private static func unescaped(_ text: String) -> String {
        var result = ""
        var escaping = false
        for character in text {
            if escaping {
                result.append(character == "n" ? "\n" : character == "t" ? "\t" : character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result
    }

    private static func info(version: String) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0
        )
    }

    private static func run(_ script: String, sourceRoot: URL, derived: URL) throws -> (status: Int32, said: String) {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = ["-c", script]
        process.environment = [
            "SRCROOT": sourceRoot.path(percentEncoded: false), "DERIVED_FILE_DIR": derived.path(percentEncoded: false),
            "PATH": "/usr/bin:/bin",
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let said = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, said)
    }
}
