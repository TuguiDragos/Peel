public import Foundation
internal import PeelPrivileged

/// Saves an app's preference domains with `defaults export` before a reset clears them. History can put the
/// plists back only until the app writes new ones; a saved copy still works after that.
public enum PreferenceBackup {
    public static var defaultDirectory: URL {
        PeelFolder.url.appending(path: "Preference Backups", directoryHint: .isDirectory)
    }

    public enum Saved: Sendable, Equatable {
        /// None of the files being moved is a preference domain that exists.
        case nothingToSave
        case saved(URL)
        /// The copy could not be made, so the reset must not clear anything.
        case failed(NotSaved)
    }

    /// Why a copy could not be made.
    public enum NotSaved: Sendable, Equatable {
        /// The app names no identifier a folder can be named after.
        case noUsableIdentifier
        /// `defaults` didn't answer about this domain: it didn't start, or ran out of time.
        case noAnswer(domain: String)
        /// The folder for the copy couldn't be made, and why, when Peel knows.
        case noFolder(FileProblem?)
        /// `defaults` couldn't export this domain.
        case notExported(domain: String)
    }

    /// Why a saved copy couldn't be read.
    public enum CopyUnreadable: Sendable, Equatable {
        case folderUnreadable(FileProblem)
        case noSettings
        /// None of its settings files is a property list `defaults import` reads.
        case notAPropertyList
    }

    /// What `defaults` answered: yes, no (it ran and said no, as for a domain that is not there), or nothing at
    /// all (it did not start, or ran out of time), which is never taken for a no.
    enum Answer: Sendable, Equatable {
        case yes
        case no
        case noAnswer
    }

    typealias Run = @Sendable ([String]) async -> Answer

    @concurrent
    public static func save(
        _ urls: [URL],
        for app: InstalledApp,
        in directory: URL = PreferenceBackup.defaultDirectory,
        exclusions: Exclusions = .none
    ) async -> Saved {
        await save(urls, for: app, in: directory, through: TrashService(exclusions: exclusions), run: run)
    }

    /// Exports every existing preference domain among `urls` into a new folder in `directory`. If any one
    /// cannot be copied, the result is `failed` and nothing may be cleared: the copy is what makes clearing safe.
    @concurrent
    static func save(
        _ urls: [URL],
        for app: InstalledApp,
        in directory: URL,
        through service: TrashService,
        run: Run
    ) async -> Saved {
        let domains = PreferenceCleanup.domains(for: urls, ownedBy: app.bundleIdentifier)
        guard let identifier = app.bundleIdentifier else {
            return domains.isEmpty ? .nothingToSave : .failed(.noUsableIdentifier)
        }
        return await save(domains, of: identifier, in: directory, through: service, run: run)
    }

    /// Exports every one of `candidates` that exists into a new folder in `directory`, named for `bundleIdentifier`.
    private static func save(
        _ candidates: [PreferenceCleanup.Domain],
        of bundleIdentifier: String,
        in directory: URL,
        through service: TrashService,
        run: Run
    ) async -> Saved {
        var domains: [PreferenceCleanup.Domain] = []
        for domain in candidates {
            switch await run(domain.command("read")) {
            case .yes: domains.append(domain)
            case .no: continue
            case .noAnswer: return .failed(.noAnswer(domain: domain.name))
            }
        }
        guard !domains.isEmpty else { return .nothingToSave }

        // The bundle identifier comes from the app itself and becomes part of a folder name, so it must have the
        // shape `copies` reads back, which rules out a `/` and a space.
        guard Identifier.isValid(bundleIdentifier) else { return .failed(.noUsableIdentifier) }
        let folder: URL
        let made = PeelFolder.whileOpen(making: directory) {
            Result { try newFolder(for: bundleIdentifier, in: directory) }
        }
        switch made {
        case .success(let new)?: folder = new
        case .failure(let error)?: return .failed(.noFolder(.failed(SystemError(error))))
        case nil: return .failed(.noFolder(nil))
        }

        for domain in domains {
            let file = folder.appending(path: fileName(for: domain))
            guard await run(domain.command("export", file.path(percentEncoded: false))) == .yes, file.isThere else {
                // `rmdir` removes the folder only when it is empty. If copies were already written, the folder
                // goes to the Trash instead: nothing is deleted outright.
                if rmdir(folder.path(percentEncoded: false)) != 0 {
                    _ = await service.trashOwnFiles([folder])
                }
                return .failed(.notExported(domain: domain.name))
            }
        }
        return .saved(folder)
    }

    /// What putting a saved copy back came to.
    public enum Restored: Sendable, Equatable {
        /// Every domain in the copy went back.
        case complete
        /// Not every domain went back. `clearedSome`: one was cleared and then did not go back, so the app starts
        /// that part from scratch.
        case incomplete(clearedSome: Bool)
        /// The settings the app has now could not be saved, so nothing was cleared or put back.
        case notSaved(NotSaved)
        /// The app was open, and would write its own settings over the copy, so nothing was cleared or put back.
        case appIsOpen
        /// The exclusions aren't read yet or couldn't be read, so nothing was cleared or put back.
        case exclusionsNotKnown
        /// The copy couldn't be read or holds no settings that can be, so nothing was cleared or put back.
        case copyUnreadable(CopyUnreadable)
        /// The app is excluded, so its settings were left alone.
        case excluded

        public var isComplete: Bool {
            if case .complete = self { true } else { false }
        }
    }

    /// Why a copy of `bundleIdentifier`'s settings can't be put back now, or nil when it can: nothing goes back while
    /// the exclusions aren't known, and an excluded app's settings are left alone, whether its identifier is excluded
    /// or the place of one of its copies installed at `apps`, as for a reset.
    public static func refusal(
        ofPuttingBack bundleIdentifier: String, installedAt apps: [URL], exclusions: Exclusions
    ) -> Restored? {
        guard exclusions.isKnown else { return .exclusionsNotKnown }
        let isExcluded = exclusions.excludes(bundleIdentifier: bundleIdentifier)
            || apps.contains { exclusions.excludes($0) }
        return isExcluded ? .excluded : nil
    }

    /// Puts the domains saved in `folder` back with `defaults import`, once the settings the app has now are saved
    /// in `directory` as a copy of their own: what it set since, a license entered again or an account, would
    /// otherwise be gone. `isOpen` tells whether the app runs, which would overwrite them: it is asked before
    /// anything and again right before the settings in use are cleared. `defaults import` merges rather than
    /// replaces, so each domain is deleted first.
    @concurrent
    public static func restore(
        from folder: URL,
        of bundleIdentifier: String,
        installedAt apps: [URL],
        in directory: URL = PreferenceBackup.defaultDirectory,
        exclusions: Exclusions = .none,
        isOpen: @Sendable () async -> Bool
    ) async -> Restored {
        let service = TrashService(exclusions: exclusions)
        let installed = apps.compactMap(AppInspector.inspect)
        return await restore(
            from: folder,
            of: bundleIdentifier,
            carrying: installed.flatMap(\.embeddedBundleIdentifiers),
            groups: installed.flatMap(\.applicationGroups),
            installedAt: apps,
            in: directory,
            exclusions: exclusions,
            through: service,
            run: run,
            isOpen: isOpen
        )
    }

    static func restore(
        from folder: URL,
        of bundleIdentifier: String,
        carrying carried: [String] = [],
        groups: [String] = [],
        installedAt apps: [URL] = [],
        in directory: URL,
        exclusions: Exclusions = .none,
        through service: TrashService,
        run: Run,
        isOpen: @Sendable () async -> Bool
    ) async -> Restored {
        // An exclusion saved since the page read the list, as by `peel`, counts too.
        let exclusions = SavedExclusions.adding(to: exclusions, home: service.environment.homeDirectory)
        if let refusal = refusal(ofPuttingBack: bundleIdentifier, installedAt: apps, exclusions: exclusions) {
            return refusal
        }
        guard await !isOpen() else { return .appIsOpen }
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        } catch {
            return .copyUnreadable(.folderUnreadable(.failed(SystemError(error))))
        }
        let saved = files.filter { $0.pathExtension == "plist" }.compactMap { file in
            domain(from: file.lastPathComponent).map { ($0, file) }
        }
        guard !saved.isEmpty else { return .copyUnreadable(.noSettings) }
        // Anyone can add a file to the copy's folder, so only what a reset of this app saves goes back: its own
        // settings, those of what it carries inside it and of its app groups, never Apple's but its own, nor an
        // excluded app's. A reset matches these names without their case, since the disk folds it.
        let owner = bundleIdentifier.lowercased()
        let carried = carried.map { $0.lowercased() }
        let groups = Set(groups.map { $0.lowercased() })
        let taken = saved.filter { domain, _ in
            let name = domain.name.lowercased()
            let isTheApps = PreferenceCleanup.isOwned(name, by: owner)
            let isSaved = isTheApps || carried.contains { PreferenceCleanup.isOwned(name, by: $0) }
                || groups.contains(name)
            return isSaved && (isTheApps || !ProtectedData.isApplesName(domain.name))
                && !exclusions.excludes(bundleIdentifier: domain.name)
        }
        // A copy that is not a readable property list would put nothing back once the delete had cleared the
        // settings in use, so it is refused before anything is cleared.
        let readable = taken.filter { isAPropertyList($0.1) }
        guard !readable.isEmpty else { return .copyUnreadable(.notAPropertyList) }
        let current = await save(readable.map(\.0), of: bundleIdentifier, in: directory, through: service, run: run)
        if case .failed(let why) = current { return .notSaved(why) }
        guard await !isOpen() else { return .appIsOpen }
        var clearedSome = false
        for (domain, file) in readable {
            _ = await run(domain.command("delete"))
            if await run(domain.command("import", file.path(percentEncoded: false))) != .yes {
                clearedSome = true
            }
        }
        return readable.count == saved.count && !clearedSome ? .complete : .incomplete(clearedSome: clearedSome)
    }

    /// Whether `file` holds a property list whose top level is a dictionary, which is what `defaults import` reads.
    private static func isAPropertyList(_ file: URL) -> Bool {
        guard let data = BoundedRead.data(at: file, maximum: 64 * 1_024 * 1_024) else { return false }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) is [String: Any]
    }

    /// One saved copy: whose settings, and when.
    public struct Copy: Sendable, Hashable, Identifiable {
        public let folder: URL
        public let bundleIdentifier: String
        public let date: Date

        public var id: URL { folder }
    }

    /// What macOS answered when it would not list the folder of copies, or nil when it lists it.
    public static func whyCopiesCannotBeRead(in directory: URL = PreferenceBackup.defaultDirectory) -> SystemError? {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            return nil
        } catch {
            return SystemError(error)
        }
    }

    /// Lists the saved copies in `directory`, newest first, or nil when the folder is there and can't be listed. Only
    /// folders named the way `save` names them (bundle identifier, then time, then a number for a second copy in the
    /// same second) count; anything else is ignored.
    public static func copies(in directory: URL = PreferenceBackup.defaultDirectory) -> [Copy]? {
        guard let names = ProtectedData.names(in: directory.path(percentEncoded: false), followingLinks: false) else {
            return nil
        }
        return names.map { directory.appending(path: $0) }.compactMap { folder -> (copy: Copy, number: Int)? in
            // An identifier has no space, so the name reads as the identifier, the day, the time, and a number.
            let parts = folder.lastPathComponent.split(separator: " ", omittingEmptySubsequences: false)
                .map(String.init)
            guard folder.isRealFolder, parts.count == 3 || parts.count == 4, Identifier.isValid(parts[0]),
                  let date = try? stampStyle.parse("\(parts[1]) \(parts[2])") else { return nil }
            let number = parts.count == 4 ? Int(parts[3]) : 1
            guard let number, number >= 1 else { return nil }
            return (Copy(folder: folder, bundleIdentifier: parts[0], date: date), number)
        }
        .sorted { $0.copy.date != $1.copy.date ? $0.copy.date > $1.copy.date : $0.number > $1.number }
        .map(\.copy)
    }

    /// Makes a new folder in `directory` for a copy of `bundleIdentifier`'s settings, named for the time, or throws
    /// what macOS answered. A copy already made in that second keeps its folder, and this one takes the next number.
    private static func newFolder(for bundleIdentifier: String, in directory: URL) throws -> URL {
        let name = "\(bundleIdentifier) \(stamp())"
        var number = 1
        while true {
            let folder = directory.appending(path: number == 1 ? name : "\(name) \(number)", directoryHint: .isDirectory)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                return folder
            } catch where folder.isThere && number < 100 {
                number += 1
            }
        }
    }

    static func fileName(for domain: PreferenceCleanup.Domain) -> String {
        domain.isByHost ? "\(domain.name).ByHost.plist" : "\(domain.name).plist"
    }

    static func domain(from fileName: String) -> PreferenceCleanup.Domain? {
        guard fileName.hasSuffix(".plist") else { return nil }
        var name = String(fileName.dropLast(".plist".count))
        let isByHost = name.hasSuffix(".ByHost")
        if isByHost {
            name = String(name.dropLast(".ByHost".count))
        }
        guard PreferenceCleanup.isUsableName(name) else { return nil }
        return PreferenceCleanup.Domain(name: name, isByHost: isByHost)
    }

    /// Formats a time as `2026-09-20 093000`, in local time, since people read the folder name in Finder.
    private static let stampStyle = Date.ISO8601FormatStyle(
        dateSeparator: .dash,
        dateTimeSeparator: .space,
        timeSeparator: .omitted,
        timeZone: .current
    )
        .year().month().day().time(includingFractionalSeconds: false)

    private static func stamp() -> String {
        Date.now.formatted(stampStyle)
    }

    /// Runs `defaults`: yes when it exits with status 0, no for any other status, and no answer when it did not
    /// run to its end. `save` checks that a domain exists with `read`, because `export` succeeds even for a domain
    /// that does not exist.
    private static func run(_ arguments: [String]) async -> Answer {
        guard case .success(let output) = await Subprocess.run("/usr/bin/defaults", arguments, timeout: 10) else {
            return .noAnswer
        }
        return output.status == 0 ? .yes : .no
    }
}
