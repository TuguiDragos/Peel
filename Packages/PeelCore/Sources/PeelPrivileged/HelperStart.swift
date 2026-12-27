import Foundation

/// What the helper does before it takes its first request.
public enum HelperStart {
    public static func run(build: String) {
        run(
            build: build, folder: HelperLedger.defaultFolder, earlierFolder: HelperLedger.earlierFolder,
            isADebugBuild: CodeSigning.isADebugBuild, homeDirectory: UserAuthorization.homeDirectory(of:)
        )
    }

    static func run(
        build: String,
        folder: String,
        earlierFolder: String,
        isADebugBuild: Bool,
        homeDirectory: (uid_t) -> String?
    ) {
        let newest = NewestHelper(at: earlierFolder, isADebugBuild: isADebugBuild)
        guard newest.allows(build) else { return }
        for place in [folder, earlierFolder] { HelperLedger.sendBack(place, homeDirectory: homeDirectory) }
        HelperLedger.takeOver(earlierFolder, into: folder)
        // An earlier helper is stopped only once this one has a ledger to move files with.
        guard HelperLedger(at: URL(filePath: folder + "/moved.plist")) != nil else { return }
        newest.note(build, through: folder)
        HelperLedger.recoverStaged(in: folder, homeDirectory: homeDirectory)
    }
}
