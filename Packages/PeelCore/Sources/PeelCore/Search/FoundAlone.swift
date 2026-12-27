import Foundation
internal import PeelPrivileged

/// Why a file found on its own, away from the folder it is part of, is left for the person to choose.
struct FoundAlone {
    private let home: URL
    private let root: URL
    private let openFiles: OpenFiles
    private let virtualMachines: [[String]]
    private let shared: [String]
    private let appsPlaces: [[String]]
    private let appsFolders = AppsOwnFolders()
    private var folders: [String: HoldBack?] = [:]
    private var packages: [String: Bool] = [:]

    init(in environment: SearchEnvironment, openFiles: OpenFiles) {
        home = environment.homeDirectory
        root = environment.rootDirectory
        self.openFiles = openFiles
        virtualMachines = SpaceInventory.virtualMachinePlaces(home: home, root: root).map(Self.names)
        shared = Self.names(of: root.appending(path: "Users/Shared"))
        appsPlaces = (AppCatalog.standardDirectories(home: home, root: root) + DuplicateFinder.mediaFolders(home: home))
            .map(Self.names)
    }

    mutating func reason(for url: URL, changed: Date) -> HoldBack? {
        let name = url.lastPathComponent
        if FileSize.isWallet(name) { return .isAWallet }
        if FileSize.isPasswordDatabase(name) { return .isAPasswordDatabase }
        if FileSize.isTerraformState(name) { return .holdsTerraformState }
        if DeveloperCaches.isALayerOfAnOllamaStore(url) { return .holdsModels }
        if KeptOnlyHere.isAVirtualDisk(url) { return .holdsVirtualMachines }
        if let reason = reason(in: url.deletingLastPathComponent()) ?? openFiles.heldBack(url) { return reason }
        if Installers.isEncryptedImage(url) { return .encryptedImage }
        guard Installers.incompleteDownloadExtensions.contains(url.pathExtension.lowercased()) else { return nil }
        return Installers.whyADownloadStays(url, changed: changed)
    }

    private mutating func reason(in folder: URL) -> HoldBack? {
        let path = PathPattern.comparablePath(of: folder)
        if let known = folders[path] { return known }
        let reason = whyWhatItHoldsStays(folder, names: PathComponents.of(path))
        folders.updateValue(reason, forKey: path)
        return reason
    }

    private mutating func whyWhatItHoldsStays(_ folder: URL, names: [String]) -> HoldBack? {
        let lowercased = names.map { $0.lowercased() }
        if virtualMachines.contains(where: names.starts)
            || lowercased.contains(where: { KeptOnlyHere.namesAVirtualMachine(lowercased: $0) }) {
            return .holdsVirtualMachines
        }
        let place = KeptOnlyHere.reason(
            forThePlaceOf: lowercased, home: home.path(percentEncoded: false), root: root.path(percentEncoded: false)
        )
        if let place { return place }
        if names.starts(with: shared) { return .sharedWithEveryone }
        if DuplicateFinder.isInsideARepository(folder, home: home) { return .inARepository }
        // Steam keeps its games, and may keep saved games, in `steamapps`, on any disk: its "Moving a Steam
        // Installation and Games".
        let isAnApps = appsPlaces.contains(where: names.starts) || lowercased.contains("steamapps")
            || isInAPackage(folder) || appsFolders.app(atOrAbove: folder) != nil
        return isAnApps ? .keptByAnApp : nil
    }

    private mutating func isInAPackage(_ folder: URL) -> Bool {
        let path = PathPattern.comparablePath(of: folder)
        guard path != "/" else { return false }
        if let known = packages[path] { return known }
        let isInOne = DuplicateFinder.isAPackage(folder) || isInAPackage(folder.deletingLastPathComponent())
        packages[path] = isInOne
        return isInOne
    }

    private static func names(of url: URL) -> [String] {
        PathComponents.of(PathPattern.comparablePath(of: url))
    }
}
