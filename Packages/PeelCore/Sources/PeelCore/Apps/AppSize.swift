import Foundation

/// What uninstalling an app frees of its bundle. The copy a browser keeps of itself while it runs goes with it.
public struct AppSize: Sendable, Hashable {
    public let freed: Int64
    /// True when a copy that stays, such as one in the Trash, holds most of the storage of the app.
    public let sharesStorage: Bool

    @concurrent
    public static func measure(
        _ app: InstalledApp, in environment: SearchEnvironment = .current
    ) async -> AppSize? {
        await measure(app, in: environment) { await FileSize.contents(of: $0) }
    }

    @concurrent
    static func measure(
        _ app: InstalledApp, in environment: SearchEnvironment, contents: @Sendable (URL) async -> FolderContents?
    ) async -> AppSize? {
        guard let bundle = await contents(app.url), !bundle.couldNotBeRead else { return nil }
        var blocks = bundle.sharedBlocks
        if !blocks.isEmpty, let copy = environment.copyOfItself(keptBy: app) {
            guard let copy = await contents(copy), !copy.couldNotBeRead else { return nil }
            blocks.add(copy.sharedBlocks) { _ in }
        }
        let freed = bundle.size.addingCapped(blocks.freed)
        return AppSize(freed: freed, sharesStorage: freed * 2 < bundle.taken)
    }
}
