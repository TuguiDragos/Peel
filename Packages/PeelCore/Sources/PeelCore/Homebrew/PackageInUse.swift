public import Foundation

/// What uses a package about to be uninstalled. `brew uninstall` looks at neither (`uninstall.rb`): it deletes the
/// package from under what runs from it, and leaves the job of `brew services` naming a program that is gone.
public struct PackageInUse: Sendable, Hashable {
    /// The programs that run from the package's folder or hold a file in it.
    public let programs: [String]
    /// What stops the job `brew services` keeps for a formula and takes its file away, to run in Terminal.
    public var stopCommand: String?
    /// What Homebrew keeps under the formula's name in its `var` and `etc`, which `brew uninstall` leaves: the data of
    /// a database, say, or a server's settings. Homebrew warns about its `etc` folder only once it is gone
    /// (`uninstall.rb`), and says nothing of `var`. Then the models the tool keeps in the home, as the Developer
    /// page's table names them, which it leaves too.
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

    /// What runs from anything Homebrew placed for `cask`, but for the apps Peel asks to quit first, `quitting`.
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
        // What `brew services start` writes, in the home's Library, or in the Mac's when it ran under `sudo`.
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

    /// The names `brew services` knows a formula's job by (`service.rb`): its own, the one it gave before 6.0.22, and
    /// the one a formula can choose, which names the file Homebrew keeps in the folder of each version.
    private static func jobNames(ofFormula name: String, in folder: URL) -> Set<String> {
        func contents(of folder: URL) -> [URL] {
            (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        }
        let kept = contents(of: folder).flatMap(contents(of:)).filter { $0.pathExtension == "plist" }
        return Set(["sh.brew.\(name)", "homebrew.mxcl.\(name)"] + kept.map { $0.deletingPathExtension().lastPathComponent })
    }
}
