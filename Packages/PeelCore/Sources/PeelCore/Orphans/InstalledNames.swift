internal import PeelPrivileged

/// Qt names an app's settings for its organization (`QSettings`), and Unity a game's data for its company.
struct InstalledNames: Sendable {
    /// The shortest name a longer part can begin with: `Arc` says nothing of `ArcGIS`.
    private static let shortestBeginning = 4

    private var byName: [String: String] = [:]
    private var byIdentifier: [String: String] = [:]

    /// Apple's own apps and Peel are left out: each names its files for its identifier.
    init(_ apps: [InstalledApp] = []) {
        for app in apps where !app.isPeelItself {
            let identifier = app.bundleIdentifier ?? ""
            guard !app.isSystemProtected, !ProtectedData.isApplesName(identifier) else { continue }
            let names = app.matchingNames.flatMap { [$0, Naming.withoutChannel($0)].compactMap(\.self) }
            for name in names.map(Naming.normalized) where Naming.namesAnApp(name) && byName[name] == nil {
                byName[name] = app.name
            }
            let parts = Identifier.partsAfterTheDomain(identifier).map { Naming.normalized(String($0)) }
            for part in parts.count > 1 ? parts.dropFirst() : parts[...]
            where Naming.namesAnApp(part) && byIdentifier[part] == nil {
                byIdentifier[part] = app.name
            }
        }
    }

    /// By a part of `identifier`, or by how one begins, as `CMakeSetup` begins with CMake.
    func app(namedLike identifier: String) -> String? {
        let parts = Identifier.partsAfterTheDomain(OrphanScanner.groupingKey(for: identifier)).map(String.init)
        let whole = parts.map(Naming.normalized).filter(Naming.namesAnApp)
        return whole.lazy.compactMap { byName[$0] ?? byIdentifier[$0] }.first
            ?? parts.lazy.flatMap(Self.beginnings).compactMap { byName[$0] }.first
    }

    private static func beginnings(of part: String) -> [String] {
        let words = Naming.separatingWords(in: part).split(whereSeparator: Naming.separators.contains)
        var read = ""
        return words.dropLast().map { word in
            read += Naming.normalized(String(word))
            return read
        }.filter { $0.count >= shortestBeginning }
    }
}
