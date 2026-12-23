import AppKit
import PeelCore
import SwiftUI
import UniformTypeIdentifiers

/// An app's or a file's own icon. Smart Invert leaves it as it is, as it leaves photos, because it shows the
/// item itself rather than a color Peel chose.
struct AppIcon: View {
    /// How wide it is in each list, which `IconCache` draws it for before the list shows.
    nonisolated static let inApplications: CGFloat = 32
    nonisolated static let inAList: CGFloat = 28
    nonisolated static let inPlugIns: CGFloat = 24
    nonisolated static let inATable: CGFloat = 18

    let url: URL
    /// A folder the person chose for apps, which can be on a disk that doesn't answer.
    var isAChosenFolder = false

    var body: some View {
        Image(nsImage: isAChosenFolder ? IconCache.icon(forChosenFolder: url) : IconCache.icon(for: url))
            .resizable()
            .aspectRatio(contentMode: .fit)
            .accessibilityIgnoresInvertColors()
            .accessibilityHidden(true)
    }
}

/// Tells what draws an icon that macOS now draws them differently. The icon style in System Settings > Appearance
/// changes every app's icon while Peel runs, and an image made earlier keeps the old one. macOS announces no change, so
/// this follows the settings it keeps the style in.
@Observable
final class IconStyle: NSObject {
    static let shared = IconStyle(defaults: .standard)

    /// The style itself, and the accent color, which a tinted style takes.
    private static let keys = ["AppleIconAppearanceTheme", "AppleAccentColor"]

    private(set) var revision = 0
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init()
        for key in Self.keys { defaults.addObserver(self, forKeyPath: key, context: nil) }
    }

    isolated deinit {
        for key in Self.keys { defaults.removeObserver(self, forKeyPath: key) }
    }

    nonisolated override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        Task { @MainActor in self.changed() }
    }

    private func changed() {
        IconCache.forgetAll()
        revision += 1
    }
}

/// Tells what draws an icon that icons built away from the main thread have arrived, once for all that arrive in one
/// turn of the main run loop.
@Observable
final class IconArrivals {
    static let shared = IconArrivals()

    private(set) var count = 0
    @ObservationIgnored private var isTelling = false

    func arrived() {
        guard !isTelling else { return }
        isTelling = true
        Task {
            isTelling = false
            count += 1
        }
    }
}

extension IconDrawing {
    /// For the displays this Mac has now, as Peel looks now.
    @MainActor
    init(sides: [CGFloat]) {
        self.init(
            sides: sides, scales: Set(NSScreen.screens.map(\.backingScaleFactor)), look: NSApp.effectiveAppearance
        )
    }
}

/// The icons rows draw, so a list scrolled quickly does not build them again. The icon of an app is read from its
/// bundle, which can be on a disk that does not answer, so it is built away from the main thread and the row shows
/// `anyApp` until it arrives.
enum IconCache {
    /// `AppInspector` asks IconServices only about an app Launch Services knows.
    nonisolated private static let apps = AppIconStore(
        make: { app in
            let icon = AppInspector.icon(ofAppAt: app)
            await IconDrawing(sides: [AppIcon.inApplications, AppIcon.inAList]).draw(icon)
            return icon
        },
        arrived: { IconArrivals.shared.arrived() }
    )
    nonisolated private static let files = FileIconCache(limit: 512) { url in
        let workspace = NSWorkspace.shared
        return IconDrawing.looksLikeAnyFolder(url)
            ? workspace.icon(for: .folder) : workspace.icon(forFile: url.path(percentEncoded: false))
    }

    /// A folder chosen for apps, built away from the main thread too.
    nonisolated private static let chosenFolders = AppIconStore(
        make: { await AppInspector.icon(ofFolderAt: $0) }, arrived: { IconArrivals.shared.arrived() }
    )

    /// What a row shows for an app until its own icon is built.
    @MainActor static let anyApp = NSWorkspace.shared.icon(for: .applicationBundle)
    /// What a row shows for a chosen folder until its own icon is built.
    @MainActor static let anyFolder = NSWorkspace.shared.icon(for: .folder)

    @MainActor
    static func icon(for url: URL) -> NSImage {
        _ = IconStyle.shared.revision
        guard url.isNamedAsAnApp else { return files.icon(for: url) }
        _ = IconArrivals.shared.count
        return apps.icon(for: url) ?? anyApp
    }

    @MainActor
    static func icon(forChosenFolder url: URL) -> NSImage {
        _ = IconStyle.shared.revision
        _ = IconArrivals.shared.count
        return chosenFolders.icon(for: url) ?? anyFolder
    }

    /// Builds and draws the icons of the apps a list shows, and keeps them until they are forgotten.
    @concurrent
    static func warm(_ urls: [URL]) async {
        await apps.keep(urls.filter(\.isNamedAsAnApp))
    }

    /// Builds and draws the icons of files, `side` points wide, before a list shows them. The list waits no longer than
    /// a second, and its rows draw what is left.
    @concurrent
    static func warm(files: [URL], side: CGFloat) async {
        await IconDrawing(sides: [side]).draw(shownFirst(of: files), within: 1) { Self.files.icon(for: $0) }
    }

    /// The files whose icons a list asks for first: its first rows, more than a screen holds, and one of each kind
    /// after them, for the rows that scrolling brings. Files of one kind mostly share an icon.
    nonisolated static func shownFirst(of files: [URL]) -> [URL] {
        let files = files.filter { !$0.isNamedAsAnApp }
        let rows = files.prefix(80)
        var kinds = Set(rows.map { $0.pathExtension.lowercased() })
        return rows + files.dropFirst(rows.count).filter { kinds.insert($0.pathExtension.lowercased()).inserted }
    }

    @MainActor
    static func forgetAll() {
        apps.forgetAll()
        chosenFolders.forgetAll()
        files.forgetAll()
    }

    /// Icons are held by path, so once what was at a path is removed or replaced, its icon is let go.
    @MainActor
    static func forget(_ urls: some Sequence<URL>) {
        let urls = Array(urls)
        apps.forget(urls)
        files.forget(urls)
    }
}
