import Darwin
internal import PeelPrivileged

/// The identifiers the casks of the installed apps name files for. A cask lists what its app leaves behind, so what is
/// named for one of these is that app's, whatever the app's own identifier is.
struct NamedByCasks: Sendable {
    private var identifiers: Set<String> = []
    /// Those a cask writes with a wildcard, such as `com.example.tide*`.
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

    /// Whether `identifier`, or what is before one of its dots, is one of them.
    func names(_ identifier: String) -> Bool {
        let name = Self.identifier(atTheEndOf: identifier)
        return identifiers.contains { name == $0 || name.hasPrefix($0 + ".") }
            || patterns.contains { fnmatch($0, name, 0) == 0 }
    }

    /// What `path` ends with, without what a file's kind adds after the identifier or a group before it, lowercased:
    /// `com.example.tide*` for `~/Library/Preferences/com.example.Tide*.plist`.
    private static func identifier(atTheEndOf path: String) -> String {
        let name = String(path.split(separator: "/").last ?? "")
            .replacing(/\.(plist|savedState|binarycookies|sfl[0-9]*)\*?$/.ignoresCase(), with: "")
            .replacing(/\.\*$/, with: "")
            .replacing(/^\*\.?/, with: "")
        let scoped = Identifier.teamScoped(name)?.remainder ?? name
        return (Identifier.withoutGroupPrefix(scoped) ?? scoped).lowercased()
    }
}
