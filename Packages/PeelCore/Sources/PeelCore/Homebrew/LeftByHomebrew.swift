import Foundation

/// What `brew uninstall` leaves of a package, and what of the person's it deletes with it, as the disk says it now.
public struct LeftByHomebrew: Sendable, Equatable {
    public var inTheSystem: LeftInTheSystem?
    public var commandToRunFirst: CommandToRunFirst?
    /// Deleted with the app, at an upgrade too.
    public var dataInsideItsApps: [DataInsideTheApp] = []
    public var folders: [FolderHomebrewDeletes] = []
    public var deletedForGood = HomebrewPackage.DeletedForGood()

    public init() {}

    @concurrent
    public static func of(
        _ package: HomebrewPackage, apps: [InstalledApp], environment: SearchEnvironment = .current
    ) async -> LeftByHomebrew {
        var left = LeftByHomebrew()
        let itsApps = package.apps(among: apps, under: environment.rootDirectory)
        left.dataInsideItsApps = itsApps.compactMap(DataInsideTheApp.of)
        left.folders = await FolderHomebrewDeletes.of([package])
        // Another copy of the app, which Homebrew leaves in place, uses what the app keeps in the system.
        let staysElsewhere = itsApps
            .contains { AppInspector.anotherCopyIsInstalled(of: $0, among: apps, knownCopies: environment.knownCopies) }
        if !staysElsewhere {
            left.inTheSystem = LeftInTheSystem.of(package, environment: environment)
            if CommandToRunFirst.of(package, apps: apps, environment: environment) != nil {
                let apps = await apps.concurrentMap(width: 2) { await $0.withItsSealReadAgain() }
                left.commandToRunFirst = CommandToRunFirst.of(package, apps: apps, environment: environment)
            }
        }
        left.deletedForGood = package.deletesForGood(home: environment.homeDirectory, root: environment.rootDirectory)
        if package.kind == .cask {
            left.deletedForGood.places += MakersUninstaller
                .deletesForGood(ofCask: package.fullName, home: environment.homeDirectory).map { URL(filePath: $0) }
        }
        return left
    }
}

extension HomebrewPackage {
    /// Those of `apps`, the apps read on this Mac, that stand where the cask puts its own.
    func apps(among apps: [InstalledApp], under root: URL) -> [InstalledApp] {
        let targets = Set(
            appTargets.map { PathPattern.comparablePath(of: root.appending(path: String($0.drop { $0 == "/" }))) }
        )
        return targets.isEmpty ? [] : apps.filter { targets.contains(PathPattern.comparablePath(of: $0.url)) }
    }
}
