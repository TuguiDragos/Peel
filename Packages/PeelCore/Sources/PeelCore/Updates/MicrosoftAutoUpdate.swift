public import Foundation

/// Microsoft AutoUpdate and the catalog it reads for its Current channel (`mau-configure-organization-specific-updates`
/// on learn.microsoft.com). Each entry brings one version, some only to the Macs a filter names, such as a license.
public enum MicrosoftAutoUpdate {
    static let identifier = "com.microsoft.autoupdate2"

    /// Where macOS knows Microsoft AutoUpdate, outside a Trash, or nil when it is not on this Mac.
    @concurrent
    public static func installedCopy() async -> URL? {
        AppInspector.applicationURL(forBundleIdentifier: identifier)
    }

    static let channel =
        "https://res.public.onecdn.static.microsoft/mro1cdnstorage/C1297A47-86C4-4C1F-97FA-950631F94777/MacAutoupdate/"
    static let team = "UBF8T346G9"
    /// The apps whose catalog names their latest release, by the names `update-office-for-mac-using-msupdate` gives
    /// them. Other apps of Microsoft update themselves, and their catalog can lag behind them.
    static let applications = [
        "com.microsoft.Excel": "XCEL2019",
        "com.microsoft.Word": "MSWD2019",
        "com.microsoft.Powerpoint": "PPT32019",
        "com.microsoft.Outlook": "OPIM2019",
        "com.microsoft.onenote.mac": "ONMC2019",
    ]

    enum Answer: Equatable {
        case newer(String)
        case current
        /// The catalog has a newer version, and which Macs get it depends on a filter Peel does not read.
        case dependsOnTheLicense
        case unreadable
    }

    /// The catalog of an app Microsoft signed, nil for any other.
    static func manifest(identifier: String?, team: String?) -> URL? {
        guard team == Self.team, let name = identifier.flatMap({ applications[$0] }) else { return nil }
        return URL(string: channel + "0409\(name).xml")
    }

    /// What the catalog offers a Mac running `build` on macOS `system`, whatever the Mac matches in its filters. Macs
    /// whose latest version is older than `build` never got it from the catalog, so they are left out.
    static func answer(in data: Data, build: String, system: String) -> Answer {
        guard let entries = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [[String: Any]]
        else { return .unreadable }
        let updates = entries.compactMap(Update.init(entry:))
        // A catalog that lists nothing says nothing of the app, while every real one lists its releases.
        guard !updates.isEmpty, updates.count == entries.count else { return .unreadable }
        let onThisSystem = updates.filter { $0.runs(on: system) }
        let offered = onThisSystem.filter { $0.isFor(build: build) }
        var latestForEach = Set(offered.flatMap { $0.groups ?? [] }).compactMap { group in
            latest(of: offered.filter { $0.groups?.contains(group) ?? true })
        }
        if let forEveryOtherMac = latest(of: offered.filter { $0.groups == nil }) {
            latestForEach.append(forEveryOtherMac)
        }
        let holding = latestForEach.filter { !VersionComparison.isNewer(build, than: $0.version) }
        let lowest = holding.min { VersionComparison.isNewer($1.version, than: $0.version) }
        if let lowest, VersionComparison.isNewer(lowest.version, than: build) {
            return .newer(lowest.shownVersion)
        }
        let hasANewerOne = onThisSystem.contains { VersionComparison.isNewer($0.version, than: build) }
        return hasANewerOne ? .dependsOnTheLicense : .current
    }

    private static func latest(of updates: [Update]) -> Update? {
        updates.max { VersionComparison.isNewer($1.version, than: $0.version) }
    }

    private struct Update {
        let version: String
        let title: String?
        let minimumSystem: String?
        let maximumSystem: String?
        /// The kind and value of each filter, such as `OfficeActivationLicense` and `Subscription`, nil for every Mac.
        let groups: Set<String>?
        /// The oldest build the entry is for, nil for any. Office 2019 ends at 16.78, which gets nothing newer.
        let oldestBuild: String?

        init?(entry: [String: Any]) {
            guard let version = entry["Update Version"] as? String, VersionComparison.isAVersion(version) else {
                return nil
            }
            self.version = version
            title = entry["Title"] as? String
            minimumSystem = entry["Minimum OS"] as? String
            // The catalog writes "0x0" for no upper bound.
            maximumSystem = (entry["Max OS"] as? String).flatMap { $0 == "0x0" ? nil : $0 }
            let condition = entry["Trigger Condition"] ?? ["and", "Registered File"]
            guard condition as? [String] == ["and", "Registered File"],
                  let triggers = (entry["Triggers"] ?? [:]) as? [String: Any]
            else { return nil }
            if triggers.isEmpty {
                oldestBuild = nil
            } else {
                guard triggers.count == 1, let file = triggers["Registered File"] as? [String: Any],
                      file["File"] as? String == "(Registered File)",
                      let versions = file["VersionsRelative"] as? [String], versions.count == 1,
                      let oldest = versions[0].wholeMatch(of: />= (.+)/), VersionComparison.isAVersion(String(oldest.1))
                else { return nil }
                oldestBuild = String(oldest.1)
            }
            guard let filter = entry["app specific update filter"] else {
                groups = nil
                return
            }
            guard let kinds = filter as? [String: [String]], !kinds.isEmpty else { return nil }
            groups = Set(kinds.flatMap { kind, values in values.map { "\(kind)=\($0)" } })
        }

        func runs(on system: String) -> Bool {
            !(minimumSystem.map { VersionComparison.isNewer($0, than: system) } ?? false)
                && !(maximumSystem.map { VersionComparison.isNewer(system, than: $0) } ?? false)
        }

        func isFor(build: String) -> Bool {
            !(oldestBuild.map { VersionComparison.isNewer($0, than: build) } ?? false)
        }

        /// The version as Microsoft names it for people, read from a title such as "Microsoft Excel Update 16.115.3
        /// (26112915)" only while the title names the same build, and otherwise the build itself.
        var shownVersion: String {
            let parts = version.split(separator: ".")
            guard parts.count >= 3, let match = title?.firstMatch(of: /(\d+(?:\.\d+)+) \((\d+)\)$/),
                  match.output.2 == parts[parts.count - 1],
                  match.output.1.split(separator: ".").starts(with: parts.prefix(2))
            else { return version }
            return String(match.output.1)
        }
    }
}
