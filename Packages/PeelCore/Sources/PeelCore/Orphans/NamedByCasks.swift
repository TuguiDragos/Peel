import Darwin
internal import PeelPrivileged

/// A cask lists what its app leaves behind, so what is named for one of these is that app's, whatever its identifier.
struct NamedByCasks: Sendable {
    private var identifiers: Set<String> = []
    private var patterns: Set<String> = []

    init(_ casks: [HomebrewPackage], installedApps: [InstalledApp]) {
        for cask in casks where installedApps.contains(where: { CaskEvidence.proves(cask, isThe: $0) }) {
            for path in cask.leftoverPatterns + cask.emptyFolderPatterns + cask.quitIdentifiers {
                let name = Self.identifier(atTheEndOf: path)
                let written = name.prefix { !"*?[".contains($0) }
                guard Identifier.componentCount(of: String(written)) >= 2 else { continue }
                if written.endIndex == name.endIndex { identifiers.insert(name) } else { patterns.insert(name) }
            }
        }
    }

    func names(_ identifier: String) -> Bool {
        let name = Self.identifier(atTheEndOf: identifier)
        return identifiers.contains { name == $0 || name.hasPrefix($0 + ".") }
            || patterns.contains { fnmatch($0, name, 0) == 0 }
    }

    /// `com.example.tide*` for `~/Library/Preferences/com.example.Tide*.plist`.
    private static func identifier(atTheEndOf path: String) -> String {
        let name = String(path.split(separator: "/").last ?? "")
            .replacing(/\.(plist|savedState|binarycookies|sfl[0-9]*)\*?$/.ignoresCase(), with: "")
            .replacing(/\.\*$/, with: "")
            .replacing(/^\*\.?/, with: "")
        return Identifier.unscoped(name).lowercased()
    }
}
