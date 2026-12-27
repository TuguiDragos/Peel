import Foundation

/// A command that undoes what an app changed in the Mac's own settings, its maker's own or `installer` running a
/// package the maker puts in the app, such as `battery uninstall`. Peel names it before the app goes, and runs nothing.
public struct CommandToRunFirst: Sendable, Hashable {
    public enum Undoes: Sendable, Hashable {
        /// A limit on charging the app set in the Mac's System Management Controller, which the command lifts while it
        /// removes the tools the app put in `/usr/local/bin`.
        case chargingLimit
        /// ChmodBPF, which opens the Mac's packet capture devices to the access_bpf group at every startup, and that
        /// group, which the package removes with ChmodBPF's files.
        case packetCaptureAccess
    }

    public let command: String
    public let undoes: Undoes

    /// The command for `app`, when the tool that runs it is on this Mac.
    public static func of(_ app: InstalledApp, environment: SearchEnvironment = .current) -> CommandToRunFirst? {
        app.signed.flatMap { byApp[$0] }.flatMap { found($0, apps: [app], under: environment.rootDirectory) }
    }

    /// The command for a cask's app, before `brew uninstall` takes the app and what the cask's own steps delete.
    /// `apps` are the apps read on this Mac.
    public static func of(
        _ package: HomebrewPackage,
        apps: [InstalledApp],
        environment: SearchEnvironment = .current
    ) -> CommandToRunFirst? {
        guard package.kind == .cask, let app = byCask[package.fullName], let entry = byApp[app] else { return nil }
        let root = environment.rootDirectory
        return found(entry, apps: package.apps(among: apps, under: root).filter { $0.signed == app }, under: root)
    }

    /// Whether the command for the app `team` signed under `identifier` runs a package inside the app, whose whole
    /// seal is then read with the app (`InstalledApp.isSealIntact`).
    static func runsAPackageInside(team: String?, identifier: String?) -> Bool {
        guard let identifier, let team, let entry = byApp[SignedApp(identifier, team: team)],
              case .packageInTheApp = entry.tool
        else { return false }
        return true
    }

    private static func found(_ entry: Entry, apps: [InstalledApp], under root: URL) -> CommandToRunFirst? {
        switch entry.tool {
        case .onTheDisk(let tool, let command):
            return root.appending(path: tool).isThere ? CommandToRunFirst(command: command, undoes: entry.undoes) : nil
        case .packageInTheApp(let package, let whileThere):
            // `installer` runs as root whatever package it is given, and any program of the account can change an
            // app the account installed, so the package is named only inside an app its maker signed whose whole seal
            // holds.
            guard root.appending(path: whileThere).isThere,
                  let path = apps.filter({ $0.isSealIntact == true }).map({ $0.url.appending(path: package) })
                      .first(where: \.isThere)
            else { return nil }
            let command = "sudo installer -pkg \(path.path(percentEncoded: false).wordForTheShell) -target /"
            return CommandToRunFirst(command: command, undoes: entry.undoes)
        }
    }

    /// Where the command's tool is: a program on the startup disk, named from its root, or a package inside the app,
    /// which counts while what it removes, named from the root, is there.
    private enum Tool {
        case onTheDisk(String, command: String)
        case packageInTheApp(String, whileThere: String)
    }

    private struct Entry {
        let tool: Tool
        let undoes: Undoes
    }

    private static let byApp: [SignedApp: Entry] = [
        // battery's README and `battery.sh`: `battery uninstall` enables charging again and removes `smc` and `battery`
        // from `/usr/local/bin`, where the app puts them.
        .battery: Entry(
            tool: .onTheDisk("usr/local/bin/battery", command: "battery uninstall"), undoes: .chargingLimit
        ),
        // Wireshark's "Read me first" and its Uninstall ChmodBPF package, which removes ChmodBPF's job and files and
        // the access_bpf group.
        .wireshark: Entry(
            tool: .packageInTheApp(
                "Contents/Resources/Extras/Uninstall ChmodBPF.pkg",
                whileThere: "Library/LaunchDaemons/org.wireshark.ChmodBPF.plist"
            ),
            undoes: .packetCaptureAccess
        ),
    ]

    /// Casks whose own uninstall steps leave the change: the battery cask deletes only `smc`, and the Wireshark one
    /// leaves the access_bpf group.
    private static let byCask: [String: SignedApp] = ["battery": .battery, "wireshark-app": .wireshark]
}
