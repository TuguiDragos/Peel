import Foundation

/// What an app leaves in `/etc`, such as a rule for `sudo` in `/etc/sudoers.d`, or in `/opt`, until an administrator
/// removes it. Peel never changes those folders: it names what is there and the command that removes it.
public struct LeftInTheSystem: Sendable, Hashable {
    /// Each item that is on this Mac, as `/etc` and `/opt` name it.
    public let paths: [String]
    private let folders: Set<String>
    /// Among `paths`, what holds the ID and alias the app gave this Mac, which nothing brings back once it is removed.
    public var holdingTheIDOfThisMac: [String] = []

    /// The rule for `sudo` among `paths`, which lets programs run as root without a password, when there is one.
    public var ruleForSudo: String? {
        paths.first { $0.hasPrefix("/etc/sudoers.d/") }
    }

    /// The command that removes `paths`, which asks for an administrator's password.
    public var command: String {
        let words = paths.map(\.wordForTheShell).joined(separator: " ")
        return paths.contains(where: folders.contains) ? "sudo rm -r \(words)" : "sudo rm \(words)"
    }

    /// What `app` leaves there, as far as any of it is on this Mac.
    public static func of(_ app: InstalledApp, environment: SearchEnvironment = .current) -> LeftInTheSystem? {
        app.signed.flatMap { byApp[$0] }.flatMap { found($0, under: environment.rootDirectory) }
    }

    /// What a cask's app leaves there once `brew uninstall` has carried out the cask's own steps.
    public static func of(
        _ package: HomebrewPackage,
        environment: SearchEnvironment = .current
    ) -> LeftInTheSystem? {
        guard package.kind == .cask else { return nil }
        return byCask[package.fullName].flatMap { byApp[$0] }
            .flatMap { found($0.filter { !$0.isRemovedByItsCask }, under: environment.rootDirectory) }
    }

    /// What of `paths` is on this Mac, as `isThere` answers for each path, or nil when none is.
    static func found(_ paths: [String], isThere: (String) -> Bool) -> LeftInTheSystem? {
        let there = paths.filter(isThere)
        return there.isEmpty
            ? nil : LeftInTheSystem(paths: there, folders: Set(there.filter { URL(filePath: $0).isRealFolder }))
    }

    private static func found(_ places: [Place], under root: URL) -> LeftInTheSystem? {
        var there: [String] = []
        var folders: Set<String> = []
        var holdingTheID: [String] = []
        for place in places {
            let path = place.path
            // On macOS `/etc` is a link to `/private/etc`.
            let item = root.appending(path: path.hasPrefix("/etc/") ? "private" + path : String(path.dropFirst()))
            guard item.isThere else { continue }
            there.append(path)
            if item.isRealFolder { folders.insert(path) }
            if place.holdsTheIDOfThisMac { holdingTheID.append(path) }
        }
        return there.isEmpty
            ? nil : LeftInTheSystem(paths: there, folders: folders, holdingTheIDOfThisMac: holdingTheID)
    }

    /// A place an app leaves there, whether it holds the ID and alias the app gave this Mac, and whether the uninstall
    /// steps of the app's cask remove it.
    struct Place: Sendable, ExpressibleByStringLiteral {
        let path: String
        var holdsTheIDOfThisMac = false
        var isRemovedByItsCask = false

        init(stringLiteral path: String) {
            self.path = path
        }

        static func holdingTheIDOfThisMac(_ path: String) -> Place {
            var place = Place(stringLiteral: path)
            place.holdsTheIDOfThisMac = true
            return place
        }

        static func removedByItsCask(_ path: String) -> Place {
            var place = Place(stringLiteral: path)
            place.isRemovedByItsCask = true
            return place
        }
    }

    private static let postgres = SignedApp("com.postgresapp.Postgres2", team: "ZF84SJ5A3G")
    private static let xQuartz = SignedApp("org.xquartz.X11", team: "NA574AWV7E")
    private static let anyDesk = SignedApp("com.philandro.anydesk", team: "KHRWM533LU")

    private static let byApp: [SignedApp: [Place]] = [
        // battery's `battery.sh`: `battery visudo` writes the rule, and `battery uninstall` leaves it.
        .battery: ["/etc/sudoers.d/battery"],
        // Rancher Desktop's `lima.ts`, for its virtual machines' network. Its "Uninstalling Rancher Desktop on macOS"
        // names only the Trash and Factory Reset, and Factory Reset removes neither.
        SignedApp("io.rancherdesktop.app", team: "2Q6FHJR3H3"): [
            "/etc/sudoers.d/zzzzz-rancher-desktop-lima", "/opt/rancher-desktop",
        ],
        // Postgres.app's "Installing, Upgrading and Uninstalling Postgres.app": the path of its command-line tools.
        postgres: ["/etc/paths.d/postgresapp"],
        // Wireshark's "Read me first": what its package that adds Wireshark to the system path writes.
        .wireshark: ["/etc/paths.d/Wireshark", "/etc/manpaths.d/Wireshark"],
        // SAP's "Uninstallation" page for Privileges, which its package's install script writes: its command's path.
        SignedApp("corp.sap.privileges", team: "7R5ZEU67FQ"): ["/etc/paths.d/PrivilegesCLI"],
        // XQuartz's FAQ, "Uninstall (XQuartz 2.8 and later)": what its package puts outside the app, its receipt says.
        // Its cask removes what the receipt lists, and `/opt/X11` stays with the font caches its install made.
        xQuartz: [
            "/opt/X11", .removedByItsCask("/etc/paths.d/40-XQuartz"), .removedByItsCask("/etc/manpaths.d/40-XQuartz"),
        ],
        // AnyDesk's "Uninstall AnyDesk": the folder its standard client keeps there, deleted by hand after it goes,
        // which deletes for good the AnyDesk ID and alias of the Mac.
        anyDesk: [.holdingTheIDOfThisMac("/etc/anydesk")],
    ]

    /// Casks whose own uninstall steps leave what their app put there, but for what `removedByItsCask` marks; Rancher
    /// Desktop's and Wireshark's remove all of it.
    private static let byCask: [String: SignedApp] = [
        "anydesk": anyDesk, "battery": .battery, "postgres-app": postgres, "xquartz": xQuartz,
    ]
}
