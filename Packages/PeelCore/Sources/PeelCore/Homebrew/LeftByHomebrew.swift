import Foundation

/// What `brew uninstall` leaves of a package, and what of the person's it deletes with it, as the disk says it now.
public struct LeftByHomebrew: Sendable, Equatable {
    public var inTheSystem: LeftInTheSystem?
    public var commandToRunFirst: CommandToRunFirst?
    public var deletedForGood = HomebrewPackage.DeletedForGood()

    public init() {}

    @concurrent
    public static func of(
        _ package: HomebrewPackage, apps: [InstalledApp], environment: SearchEnvironment = .current
    ) async -> LeftByHomebrew {
        var left = LeftByHomebrew()
        left.inTheSystem = LeftInTheSystem.of(package, environment: environment)
        if CommandToRunFirst.of(package, apps: apps, environment: environment) != nil {
            let apps = await apps.concurrentMap(width: 2) { await $0.withItsSealReadAgain() }
            left.commandToRunFirst = CommandToRunFirst.of(package, apps: apps, environment: environment)
        }
        left.deletedForGood = package.deletesForGood(home: environment.homeDirectory, root: environment.rootDirectory)
        if package.kind == .cask {
            left.deletedForGood.places += MakersUninstaller.deletesForGood(ofCask: package.fullName)
                .map { URL(filePath: $0) }
        }
        return left
    }
}
