import Darwin
import Foundation

/// Where Homebrew changes what a cask put on this Mac with `sudo`, which asks for a password only a terminal can give:
/// it tries as this account first, so only what this account may not write counts (`cask/artifact/moved.rb`).
enum CaskPermissions {
    /// An upgrade empties a folder and fills it again, and replaces anything else in the folder around it.
    static func upgradeNeedsSudo(_ target: URL) -> Bool {
        if FileAccess.isARealFolder(target) { return isClosed(target) }
        var folder = target.deletingLastPathComponent()
        while folder.isMissing, folder.pathComponents.count > 1 { folder.deleteLastPathComponent() }
        return isClosed(folder)
    }

    static func uninstallNeedsSudo(_ target: URL) -> Bool {
        !target.isMissing && isClosed(target.deletingLastPathComponent())
            || FileAccess.isARealFolder(target) && isClosed(target)
    }

    /// `EACCES` alone: an app that App Management keeps from Peel answers `EPERM`, and no password opens it.
    fileprivate static func isClosed(_ folder: URL) -> Bool {
        access(folder.path(percentEncoded: false), W_OK) != 0 && errno == EACCES
    }
}

/// A step of the `*_steps` stanzas of a cask (`install_steps.rb`), as far as it says when Homebrew uses `sudo`.
struct CaskStep {
    let type: String?
    let alwaysUsesSudo: Bool
    let isUndoneByAnUninstall: Bool
    let removal: CaskLinkRemoval?

    init(_ step: [String: CaskValue]) {
        type = step["type"]?.strings.first
        let newOwner = type == "set_ownership" ? step["user"]?.strings.first : nil
        alwaysUsesSudo = step["sudo"]?.isTrue == true || type == "delete_keychain_certificate"
            || newOwner != nil && newOwner != NSUserName()
        isUndoneByAnUninstall = type == "symlink" && step["uninstall"]?.isTrue == true
        let places = (step["paths"]?.dictionaries ?? []).filter { $0["base"] == nil }.flatMap { $0["path"]?.strings ?? [] }
        removal = type == "remove" && step["sudo"]?.strings == ["if_needed"]
            ? CaskLinkRemoval(patterns: places, destination: step["symlink_target_contains"]?.strings.first) : nil
    }

    static func steps(of stanzas: [String], in artifact: [String: CaskValue]) -> [CaskStep] {
        stanzas.flatMap { artifact[$0]?.dictionaries ?? [] }.flatMap { $0["steps"]?.dictionaries ?? [] }.map(CaskStep.init)
    }
}

/// What a step takes away, with `sudo` only where this account may not write (`"sudo": "if_needed"`), such as the
/// links OrbStack puts in `/usr/local/bin`.
struct CaskLinkRemoval: Sendable, Hashable {
    let patterns: [String]
    /// What the link of an item leads to has to hold, when the step says so.
    let destination: String?

    var needsSudo: Bool {
        patterns.flatMap { CaskEvidence.expand($0, home: .homeDirectory) }.contains { item in
            let path = PathPattern.comparablePath(of: item)
            let leadsThere = destination.map { destination in
                (try? FileManager.default.destinationOfSymbolicLink(atPath: path))?.contains(destination) == true
            }
            return leadsThere != false && CaskPermissions.isClosed(item.deletingLastPathComponent())
        }
    }
}
