public import Foundation

/// The person's data that an app keeps inside itself, such as the worlds of a game launcher. It goes to the Trash with
/// the app, and Homebrew deletes it with the app for good.
public struct DataInsideTheApp: Sendable, Hashable {
    public let app: URL
    public let appName: String
    /// The folder to copy first, as it is called inside the app, such as `Contents/Java`.
    public let folder: String

    public var url: URL { app.appending(path: folder, directoryHint: .isDirectory) }

    public static func of(_ app: InstalledApp) -> DataInsideTheApp? {
        app.bundleIdentifier.flatMap { byApp[$0] }?.first { $0.holdsData(in: app.url) }
            .map { DataInsideTheApp(app: app.url, appName: app.name, folder: $0.folder) }
    }

    @concurrent
    public static func of(
        _ packages: [HomebrewPackage], apps: [InstalledApp], environment: SearchEnvironment = .current
    ) async -> [DataInsideTheApp] {
        packages.flatMap { $0.apps(among: apps, under: environment.rootDirectory) }.compactMap(of)
    }

    private struct Place {
        let folder: String
        /// How the app itself knows what the person made: a folder of `parent`, inside the app, that holds `file`.
        /// With no such marks, anything in `folder` counts.
        var made: [(parent: String, file: String)] = []

        /// A link is never followed, since only the link goes with the app. A folder that cannot be listed counts.
        func holdsData(in app: URL) -> Bool {
            let folder = app.appending(path: folder)
            guard folder.isRealFolder else { return false }
            guard !made.isEmpty else { return names(in: folder)?.contains { $0 != ".DS_Store" } ?? true }
            return made.contains { mark in
                let parent = app.appending(path: mark.parent)
                guard parent.isRealFolder else { return false }
                return names(in: parent)?.contains { name in
                    let made = parent.appending(path: name)
                    return made.isRealFolder && made.appending(path: mark.file).isThere
                } ?? true
            }
        }

        private func names(in folder: URL) -> [String]? {
            try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
        }
    }

    /// MultiMC's `Application.cpp` and `InstanceList.cpp`: its folder on macOS, and the older one, which stays in use
    /// for a person who chose not to move it.
    private static let multiMC = [
        Place(folder: "Data", made: [("Data/instances", "instance.cfg")]),
        Place(folder: "Contents/MacOS/instances", made: [("Contents/MacOS/instances", "instance.cfg")]),
    ]

    private static let byApp: [String: [Place]] = [
        "org.multimc.MultiMC": multiMC,
        // Its identifier up to 0.6.13.
        "org.multimc.MultiMC5": multiMC,
        // ATLauncher's `build.gradle`, `FileSystem.java`, and `Utils.java`.
        "com.atlauncher.App": [
            Place(folder: "Contents/Java", made: [
                ("Contents/Java/instances", "instance.json"), ("Contents/Java/servers", "server.json"),
            ]),
        ],
        // Ryujinx's `AppDataManager.cs`: once the person makes this folder, it holds everything the app keeps.
        "org.ryujinx.Ryujinx": [Place(folder: "Contents/MacOS/portable")],
        // The Blender Manual, "Portable Installation": such a folder holds the preferences and the extensions.
        "org.blenderfoundation.blender": [Place(folder: "Contents/Resources/portable")],
    ]
}
