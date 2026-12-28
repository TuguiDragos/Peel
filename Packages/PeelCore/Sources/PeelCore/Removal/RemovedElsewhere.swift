/// How an app Peel lists, but never removes from its page, is removed instead. Nothing of it is selected, counted,
/// moved, or handed to the helper.
public enum RemovedElsewhere: Sendable, Hashable {
    /// Peel itself: Remove Peel, in Settings, also takes its helper and login item away.
    case byRemovePeel
    /// A security or management agent, or a VPN, which its maker's own uninstaller removes whole.
    case byItsMaker(MakersUninstaller)
    case byYourOrganization(ManagedAgent)
    /// An app with system extensions macOS installed, which Finder's move asks macOS to remove and Peel's would not.
    case byFinder(systemExtensions: CarriedSystemExtensions)
    /// An app with system extensions macOS runs for an app inside it, which stay installed whoever moves the app: it
    /// moves once they are turned off in System Settings.
    case onceItsSystemExtensionsAreOff(CarriedSystemExtensions)

    public static func of(
        _ app: InstalledApp,
        installedSystemExtensions carried: CarriedSystemExtensions
    ) -> RemovedElsewhere? {
        if let removed = app.removedElsewhere { return removed }
        guard !carried.isEmpty else { return nil }
        return carried.inAnAppInside.isEmpty
            ? .byFinder(systemExtensions: carried) : .onceItsSystemExtensionsAreOff(carried)
    }

    static func of(_ agent: ManagedAgent) -> RemovedElsewhere {
        agent.makersUninstaller.map(RemovedElsewhere.byItsMaker) ?? .byYourOrganization(agent)
    }

    static func of(part: String, signedBy team: String, installed: [InstalledApp]) -> RemovedElsewhere? {
        ManagedAgent.of(team: team, identifier: part, installed: installed).map(of)
            ?? MakersUninstaller.app(ofTheProductNaming: part, team: team, among: installed)?.removedElsewhere
    }

    static func teams(naming part: String) -> Set<String> {
        MakersUninstaller.teams(naming: part).union(ManagedAgent.teams(naming: part))
    }

    /// Whether the step is the uninstall command of Homebrew itself.
    public var isByHomebrew: Bool {
        if case .byItsMaker(let uninstaller) = self { uninstaller.removedByHomebrew } else { false }
    }

    /// How the first of `apps`, which a cask installed, is removed when neither Peel nor Homebrew should do it.
    public static func first(
        among apps: [InstalledApp],
        asking answer: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS
    ) async -> RemovedElsewhere? {
        for app in apps {
            let carried = await AppExtensions.installed(carriedBy: app, asking: answer)
            if let found = of(app, installedSystemExtensions: carried), !found.isByHomebrew { return found }
        }
        return nil
    }
}

extension InstalledApp {
    /// True when no page of Peel's moves the app itself: it is removed elsewhere, as `RemovedElsewhere` says, or
    /// macOS keeps it.
    public func isNeverMovedByPeel(installedSystemExtensions carried: CarriedSystemExtensions) -> Bool {
        isSystemProtected || RemovedElsewhere.of(self, installedSystemExtensions: carried) != nil
    }

    /// The apps among `apps` that no page of Peel's moves, asking macOS once for the system extensions it installed.
    @concurrent
    public static func neverMovedByPeel(
        among apps: [InstalledApp],
        asking answer: @escaping AppExtensions.SystemExtensionsAnswer = AppExtensions.askingMacOS
    ) async -> Set<InstalledApp.ID> {
        let installed = await answer()
        var neverMoved: Set<InstalledApp.ID> = []
        for app in apps {
            let carried = await AppExtensions.installed(carriedBy: app) { installed }
            if app.isNeverMovedByPeel(installedSystemExtensions: carried) { neverMoved.insert(app.id) }
        }
        return neverMoved
    }
}
