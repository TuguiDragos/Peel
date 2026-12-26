import Foundation
@testable import PeelCore
import Testing

struct PlugInsWithNoAppTests {
    /// Each of another maker, so what one of them claims covers no other.
    private static let plugIns = [
        "home/Library/Screen Savers/Aurora.saver/Contents/Info.plist": "org.example.aurora",
        "root/Library/PreferencePanes/Tuner.prefPane/Contents/Info.plist": "org.sample.tuner",
        "root/Library/Audio/Plug-Ins/VST3/Maker/Tide.vst3/Contents/Info.plist": "net.example.tide",
        "root/Library/Frameworks/Loom.framework/Resources/Info.plist": "net.sample.loom",
        "home/Library/Frameworks/Reef.framework/Resources/Info.plist": "com.sample.reef",
    ]

    private func scanner(in directory: borrowing TemporaryDirectory) -> OrphanScanner {
        OrphanScanner(
            environment: SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ),
            isRegisteredApp: { _ in false }, systemApps: [], systemExtensions: { [] }
        )
    }

    private func put(_ identifier: String?, at path: String, in directory: borrowing TemporaryDirectory) throws {
        try directory.file(path, contents: PropertyListSerialization.data(
            fromPropertyList: identifier.map { ["CFBundleIdentifier": $0] } ?? ["CFBundleName": "Example"],
            format: .xml, options: 0
        ))
    }

    private func names(in scan: OrphanScan) -> Set<String> {
        Set(scan.groups.flatMap(\.items).map(\.url.lastPathComponent))
    }

    @Test(arguments: [true, false]) func whatIsNamedForAPlugInIsItsOwnWhileItIsHere(isHere: Bool) async throws {
        let directory = try TemporaryDirectory()
        for (path, identifier) in Self.plugIns {
            if isHere { try put(identifier, at: path, in: directory) }
            try directory.file("home/Library/Preferences/\(identifier).plist")
        }
        // The folder of a synthesizer, found by the name its identifier teaches, can hold the presets a person made.
        try directory.directory("home/Library/Application Support/Tide")

        let scan = await scanner(in: directory).scan(installedApps: [])

        let theirs = Set(Self.plugIns.values.map { "\($0).plist" } + ["Tide"])
        #expect(names(in: scan) == (isHere ? [] : theirs))
    }

    @Test func aPlugInThatStayedAfterItsAppLeftIsListedWithItsSettings() async throws {
        let directory = try TemporaryDirectory()
        try put("org.example.tide.synth", at: "root/Library/Audio/Plug-Ins/Components/Tide.component/Contents/Info.plist", in: directory)
        try directory.file("home/Library/Preferences/org.example.tide.synth.plist")
        let gone = RememberedApp(
            bundleIdentifier: "org.example.tide", name: "Tide", teamIdentifier: nil, lastSeen: .now,
            lastPath: "/Applications/Tide.app"
        )

        let scan = await scanner(in: directory).scan(installedApps: [], remembered: [gone])

        #expect(names(in: scan) == ["Tide.component", "org.example.tide.synth.plist"])
    }

    @Test func aPlugInPutInPlaceAfterTheScanTakesItsSettingsBack() async throws {
        let directory = try TemporaryDirectory()
        let settings = try directory.file("home/Library/Preferences/org.example.aurora.plist")
        let scanner = scanner(in: directory)
        let items = await scanner.scan(installedApps: []).groups.flatMap(\.items)
        #expect(items.map(\.url.lastPathComponent) == [settings.lastPathComponent])

        try put("org.example.aurora", at: "home/Library/Screen Savers/Aurora.saver/Contents/Info.plist", in: directory)

        #expect(await scanner.stillOrphaned(items, installedApps: [], remembered: []).isEmpty)
    }

    @Test func theFolderOfThePlugInsMakerIsNotTakenForAnAppOfThatName() async throws {
        let directory = try TemporaryDirectory()
        try put("com.tide.reverb", at: "root/Library/Audio/Plug-Ins/VST3/Reverb.vst3/Contents/Info.plist", in: directory)
        try directory.file("home/Library/Preferences/org.example.tide.plist")
        try directory.directory("home/Library/Application Support/Tide")

        let scan = await scanner(in: directory).scan(installedApps: [])

        #expect(names(in: scan) == ["org.example.tide.plist"])
    }

    @Test func aPlugInThatDeclaresNoIdentifierClaimsNothing() async throws {
        let directory = try TemporaryDirectory()
        try put(nil, at: "home/Library/Screen Savers/Aurora.saver/Contents/Info.plist", in: directory)
        try directory.file("home/Library/Preferences/org.example.aurora.plist")

        let scan = await scanner(in: directory).scan(installedApps: [])

        #expect(names(in: scan) == ["org.example.aurora.plist"])
    }
}
