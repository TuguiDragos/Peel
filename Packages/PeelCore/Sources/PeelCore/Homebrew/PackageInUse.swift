public import Foundation

/// `brew uninstall` looks at none of this (`uninstall.rb`): it deletes the package from under what uses it.
public struct PackageInUse: Sendable, Hashable {
    public let programs: [String]
    public var stopCommand: String?
    /// What `brew uninstall` leaves: the formula's `var` and `etc`, such as the data of a database, and its models.
    public var dataFolders: [URL] = []

    public var isEmpty: Bool { programs.isEmpty && stopCommand == nil }

    @concurrent
    public static func of(formula name: String, cellar: URL) async -> PackageInUse {
        let loaded = Launchctl.parseList(await Launchctl.run(["list"]).output) ?? [:]
        return of(
            formula: name, cellar: cellar, home: .homeDirectory, root: URL(filePath: "/", directoryHint: .isDirectory),
            brew: Homebrew.wordForTerminal, loaded: Set(loaded.keys)
        )
    }

    @concurrent
    public static func of(cask: HomebrewPackage, quitting: Set<pid_t>) async -> PackageInUse {
        let places = (cask.appTargets + cask.packagedApps + cask.otherTargets).map { URL(filePath: $0) }
            + [cask.caskroomFolder].compactMap(\.self)
        return PackageInUse(programs: OpenFiles().namesOfWhatRuns(inside: places, besides: quitting))
    }

    /// `loaded` are the labels of this account's jobs, since `brew services run` leaves no file in the Library.
    static func of(
        formula name: String, cellar: URL, home: URL, root: URL, brew: String, loaded: Set<String> = []
    ) -> PackageInUse {
        let folder = cellar.appending(path: name, directoryHint: .isDirectory)
        let jobs = jobNames(ofFormula: name, in: folder)
        func hasAJob(in library: URL, _ place: String) -> Bool {
            jobs.contains { !library.appending(path: "Library/\(place)/\($0).plist").isMissing }
        }
        let stop = "\(brew) services stop \(Homebrew.lastWord(naming: name))"
        let stopCommand =
            hasAJob(in: home, "LaunchAgents") || !jobs.isDisjoint(with: loaded) ? stop
            : hasAJob(in: root, "LaunchDaemons") ? "sudo \(stop)" : nil
        let prefix = cellar.deletingLastPathComponent()
        return PackageInUse(
            programs: OpenFiles().holders(of: folder),
            stopCommand: stopCommand,
            dataFolders: ["var", "etc"].map { prefix.appending(path: "\($0)/\(name)") }.filter { !$0.isMissing }
                + DeveloperCaches.modelFolders(ofFormula: name, home: home)
        )
    }

    /// The names `service.rb` gives a job: the formula's, the one before 6.0.22, and the one in each version's folder.
    private static func jobNames(ofFormula name: String, in folder: URL) -> Set<String> {
        func contents(of folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        let kept = contents(of: folder).flatMap(contents(of:)).filter { $0.pathExtension == "plist" }
        return Set(["sh.brew.\(name)", "homebrew.mxcl.\(name)"] + kept.map { $0.deletingPathExtension().lastPathComponent })
    }
}
