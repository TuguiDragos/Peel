import Foundation
internal import PeelPrivileged

/// The newest update in the folder where an app's updater keeps its downloads, as the update itself tells it.
struct DownloadedUpdate {
    enum Updater {
        case sparkle, squirrel, electronUpdater, velopack
    }

    struct Version {
        let text: String
        var build: String?

        func compare(_ other: Self) -> ComparisonResult {
            let versions = VersionComparison.compare(text, other.text)
            guard versions == .orderedSame, let build, let otherBuild = other.build else { return versions }
            return VersionComparison.compare(build, otherBuild)
        }
    }

    /// The bundle identifier of the app it is for, or its Velopack id.
    let app: String?
    let name: String
    let version: Version

    static func newest(in folder: URL, keptBy updater: Updater) -> Self? {
        let updates: [Self] = switch updater {
        case .sparkle:
            // `Installation/<random>/<random>`, beside the archive it came in (`AppInstaller.m`).
            realFolders(in: folder.appending(path: "Installation", directoryHint: .isDirectory))
                .flatMap(realFolders).flatMap(unpackedApps)
        case .squirrel:
            realFolders(in: folder).filter { $0.lastPathComponent.hasPrefix("update.") }.flatMap(unpackedApps)
        case .electronUpdater:
            [firstPackedApp(in: ElectronUpdater.archives(in: folder))].compactMap(\.self)
        case .velopack:
            Velopack.updates(in: folder).compactMap { manifest in
                manifest.version.map {
                    Self(app: manifest.id, name: manifest.title ?? manifest.id, version: Version(text: $0))
                }
            }
        }
        return updates.max { $0.version.compare($1.version) == .orderedAscending }
    }

    /// How it stands beside the copies of the app at `places`: not installed yet while any of them is older. Nil when
    /// one of them doesn't tell its version, which is read now, since the app may have just updated itself.
    func standing(beside places: [URL], keptBy updater: Updater) -> InstallerItem.Update.Standing? {
        let installed = places.compactMap { Self.version(ofAppAt: $0, updatedBy: updater) }
        guard !installed.isEmpty, installed.count == places.count else { return nil }
        let orders = installed.map(version.compare)
        if orders.contains(.orderedDescending) { return .notInstalledYet }
        return orders.contains(.orderedSame) ? .installed : .older
    }

    /// An app Velopack updates may give its Info.plist no version of its own.
    private static func version(ofAppAt url: URL, updatedBy updater: Updater) -> Version? {
        let contents = AppBundleLayout(of: url).infoFolder
        guard updater != .velopack else {
            return Velopack.manifest(in: contents)?.version.map { Version(text: $0) }
        }
        return AppInspector.infoDictionary(in: contents).flatMap(version(in:))
    }

    private static func version(in info: [String: Any]) -> Version? {
        AppInspector.statedVersion(in: info).map {
            Version(text: $0, build: AppInspector.stated(info["CFBundleVersion"]))
        }
    }

    private init(app: String?, name: String, version: Version) {
        (self.app, self.name, self.version) = (app, name, version)
    }

    private init?(info: [String: Any]?, bundle: String) {
        guard let info, let version = Self.version(in: info) else { return nil }
        self.init(
            app: AppInspector.stated(info["CFBundleIdentifier"]), name: (bundle as NSString).deletingPathExtension,
            version: version
        )
    }

    private static func unpackedApps(in folder: URL) -> [Self] {
        realFolders(in: folder).filter(\.isNamedAsAnApp).compactMap { app in
            Self(
                info: AppInspector.infoDictionary(in: app.appending(path: "Contents", directoryHint: .isDirectory)),
                bundle: app.lastPathComponent
            )
        }
    }

    private static func firstPackedApp(in archives: [URL]) -> Self? {
        for archive in archives {
            if let app = packedApp(in: archive) { return app }
        }
        return nil
    }

    /// The app an archive holds, read from the one Info.plist of an app that is not inside another app.
    private static func packedApp(in archive: URL) -> Self? {
        let info = ZipDirectory.file(in: archive) { path in
            let names = PathComponents.of(path)
            return names.suffix(2) == ["Contents", "Info.plist"]
                && names.dropLast(2).last.map(PathComponents.isNamedAsAnApp) == true
                && !names.dropLast(3).contains(where: PathComponents.isNamedAsAnApp)
        }
        guard let info, let bundle = PathComponents.of(info.name).dropLast(2).last else { return nil }
        return Self(info: BoundedRead.propertyList(in: info.data), bundle: bundle)
    }

    private static func realFolders(in folder: URL) -> [URL] {
        guard folder.isRealFolder, case .names(let names) = ScanReads.listing(of: folder) else { return [] }
        return names.map { folder.appending(path: $0, directoryHint: .isDirectory) }.filter(\.isRealFolder)
    }
}
