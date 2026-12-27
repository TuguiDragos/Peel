import Foundation
@testable import PeelCore
import Testing

struct ExtensionPointTests {
    private func part(_ point: String?, _ election: AppExtension.Election = .asItCame) -> AppExtension {
        AppExtension(
            identifier: "org.example.app.part", name: "Part", kind: .appExtension, point: point, owner: "Example",
            url: nil, election: election, teamIdentifier: nil, reportedState: nil
        )
    }

    private func system(_ category: String?, _ election: AppExtension.Election = .on) -> AppExtension {
        AppExtension(
            identifier: "org.example.filter", name: "Filter", kind: .systemExtension, point: nil, owner: "Example",
            url: nil, election: election, teamIdentifier: nil, reportedState: nil, category: category
        )
    }

    /// What macOS says of each extension point, in `ExtensionPoints` or in the framework that takes its extensions.
    private func declaredByMacOS() throws -> [String: [String: Any]] {
        func contents(of folder: String) throws -> [URL] {
            try FileManager.default.contentsOfDirectory(
                at: URL(filePath: "/System/Library").appending(path: folder), includingPropertiesForKeys: nil
            )
        }
        func dictionary(at url: URL) -> [String: Any] {
            guard let data = try? Data(contentsOf: url) else { return [:] }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] ?? [:]
        }
        let points = try contents(of: "ExtensionKit/ExtensionPoints").map(dictionary)
        let frameworks = try (contents(of: "Frameworks") + contents(of: "PrivateFrameworks")).compactMap {
            dictionary(at: $0.appending(path: "Resources/Info.plist"))["NSExtensionSDK"] as? [String: Any]
        }
        return (points + frameworks).reduce(into: [:]) { declared, some in
            for case let (point, keys as [String: Any]) in some { declared[point, default: [:]].merge(keys) { $1 } }
        }
    }

    @Test func noPointMacOSLeavesOutOfItsExtensionsSettingsIsSentThere() throws {
        let hidden = try declaredByMacOS().filter { _, keys in
            (keys["NSExtension"] as? [String: Any])?["com.apple.showsInExtensionsManager"] as? Bool == false
                || keys["EXSettingsEnablementUIHidden"] as? Bool == true
        }.keys
        try #require(hidden.contains("com.apple.email.extension"), "macOS no longer says which points it leaves out")

        for point in hidden.sorted() {
            #expect(part(point).turnedOnAndOffIn != .systemSettings, "\(point)")
        }
    }

    @Test func systemSettingsHasACategoryForEachPointSentThere() throws {
        let declared = try declaredByMacOS()

        for (point, known) in ExtensionPoint.known where known.turnedOnAndOffIn == .systemSettings {
            // Xcode declares its own.
            guard known.kind != .xcode else { continue }
            #expect(declared[known.category ?? point] != nil, "\(point)")
        }
    }

    /// `EXDefaultUserElection` says whether macOS uses an extension of the point before anyone chooses.
    @Test func anExtensionNobodyChoseIsOnOnlyWhereMacOSDeclaresIt() throws {
        let declared = try declaredByMacOS().compactMapValues { $0["EXDefaultUserElection"] as? Bool }
        try #require(declared["com.apple.quicklook.preview"] != nil, "macOS no longer says what it does with one")

        for (point, known) in ExtensionPoint.known where known.untagged != nil && known.kind != .xcode {
            #expect(known.untagged == (declared[point] == true ? .on : .off), "\(point)")
        }
    }

    @Test func opensSystemSettingsWhereTheExtensionIs() {
        func query(_ item: AppExtension) -> String? { item.settingsURL.query(percentEncoded: false) }

        #expect(query(part("com.apple.share-services")) == "extensionPointIdentifier=com.apple.share-services")
        #expect(query(part("com.apple.FinderSync")) == "extensionPointIdentifier=com.apple.fileprovider-nonui")
        #expect(
            query(part("com.apple.mediaextension.videodecoder"))
                == "extensionPointIdentifier=com.apple.mediaextension-group"
        )
        #expect(
            query(system("com.apple.system_extension.network_extension"))
                == "extensionPointIdentifier=com.apple.system_extension.network_extension.extension-point"
        )
        #expect(query(system(nil)) == nil)
        #expect(
            part("com.apple.authentication-services-credential-provider-ui").settingsURL.absoluteString
                == "x-apple.systempreferences:com.apple.Passwords-Settings.extension"
        )
    }

    @Test func anExtensionNobodyChoseShowsWhatMacOSDoesWithIt() {
        for point in [
            "com.apple.FinderSync", "com.apple.share-services", "com.apple.ui-services", "com.apple.photo-editing",
            "com.apple.photo-project", "com.apple.authentication-services-credential-provider-ui",
        ] {
            #expect(part(point).shownElection == .off, "\(point)")
            #expect(part(point, .on).shownElection == .on, "\(point)")
        }
        #expect(part("com.apple.quicklook.preview").shownElection == .on)
        #expect(part("com.apple.quicklook.preview", .off).shownElection == .off)
        #expect(part("com.apple.dt.Xcode.extension.source-editor").shownElection == .asItCame)
        #expect(system(nil, .waitingForApproval).shownElection == .waitingForApproval)
    }

    @Test func showsNoStateWherePluginkitDoesNotKnowIt() {
        for point in [
            "com.apple.Safari.web-extension", "com.apple.email.extension", "com.apple.widgetkit-extension",
            "com.apple.intents-service", "com.apple.intents-ui-service", "com.apple.appintents-extension",
            "com.apple.mediaextension.formatreader", "com.apple.fskit.fsmodule", "com.apple.fileprovider-nonui",
            "com.apple.usernotifications.service", "org.example.point", nil,
        ] {
            for election in [AppExtension.Election.asItCame, .on, .off] {
                #expect(part(point, election).shownElection == nil, "\(point ?? "no point"), \(election)")
            }
        }
    }
}
