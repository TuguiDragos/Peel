import Darwin
public import Foundation
internal import PeelPrivileged

/// Works with paths Peel is given: expands `~` and shell wildcards into the files that exist, and finds the
/// names and spellings one file answers to, so paths can be compared safely.
public enum PathPattern {
    /// A path read from its names as the kernel reads them (`//` as `/`, `..` taking the name before it), `/var`,
    /// `/tmp` and `/etc` short as macOS links them: asking the disk would wait for a network disk that went silent.
    public static func comparablePath(of url: URL) -> String {
        var names: [String] = []
        for name in PathComponents.of(url.path(percentEncoded: false)) {
            switch name {
            case ".": continue
            case "..": _ = names.popLast()
            default: names.append(name)
            }
        }
        let path = "/" + names.joined(separator: "/")
        let isUnderALink = ["/private/var", "/private/tmp", "/private/etc"].contains {
            path == $0 || path.utf8.starts(with: ($0 + "/").utf8)
        }
        return isUnderALink ? String(path.dropFirst("/private".count)) : path
    }

    /// `url` with `.` and `..` followed on the disk, as the kernel follows them through a link, for a path someone gave
    /// Peel; asked away from the caller's actor, since a network disk that went silent holds whoever asks.
    @concurrent
    public static func followedOnDisk(_ url: URL) async -> URL {
        url.standardizedFileURL
    }

    /// Whether `path` is inside the copy macOS runs an app from while it is still marked as downloaded (App
    /// Translocation).
    public static func isInATranslocatedCopy(_ path: String) -> Bool {
        path.contains("/AppTranslocation/")
    }

    /// The name the kernel gives the file at `url`: one spelling, with links resolved, or `url` unchanged when
    /// no name can be found. A path Peel is told about (by a cask, by an installer receipt) goes through this
    /// before it can become something to remove.
    static func canonical(_ url: URL) -> URL {
        name(of: url.path(percentEncoded: false)).map { URL(filePath: $0) } ?? url
    }

    /// The name `canonical` finds, without opening anything, for a path Peel only compares and nobody asked it to
    /// touch: opening one in Downloads, Documents, or Desktop makes macOS ask the person, and waits for the answer.
    static func canonicalWithoutOpening(_ url: URL) -> URL {
        guard let real = realName(of: url.path(percentEncoded: false)) else { return url }
        // `realpath` keeps the data volume's name for what a firmlink shows elsewhere, and the kernel's name doesn't.
        let dataVolume = "/System/Volumes/Data"
        guard real.hasPrefix(dataVolume + "/") else { return URL(filePath: real) }
        let shown = String(real.dropFirst(dataVolume.count))
        var there = stat()
        var here = stat()
        let isOneItem = lstat(real, &there) == 0 && lstat(shown, &here) == 0
            && there.st_dev == here.st_dev && there.st_ino == here.st_ino
        return URL(filePath: isOneItem ? shown : real)
    }

    /// The name the kernel gives what `path` leads to, read back from an open descriptor. macOS also accepts
    /// paths that name a file indirectly: `/.nofollow/` or `/.resolve/<flags>/` before any path, and
    /// `/.vol/<device>/<inode>` for a file by its numbers. On macOS 26, `realpath` resolves none of these,
    /// `getattrlist` only the last, and the Trash accepts a file under each. A descriptor names the object
    /// itself, however it was reached.
    static func kernelName(of path: String, followingLinks: Bool = true) -> String? {
        // Only what opens without consequence: a device has side effects, and a pipe waits for its other end.
        var info = stat()
        guard (followingLinks ? stat(path, &info) : lstat(path, &info)) == 0 else { return nil }
        guard [S_IFDIR, S_IFREG, S_IFLNK].contains(info.st_mode & S_IFMT) else { return nil }
        let descriptor = open(path, O_EVTONLY | O_NONBLOCK | O_CLOEXEC | (followingLinks ? 0 : O_SYMLINK))
        guard descriptor >= 0 else { return nil }
        defer { close(descriptor) }
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// The kernel's name when `path` can be opened, or `realpath`'s when it cannot: a folder macOS keeps from
    /// Peel (Mail, without Full Disk Access) does not open, but `realpath` still resolves its links.
    private static func name(of path: String) -> String? {
        kernelName(of: path) ?? realName(of: path)
    }

    /// `realpath`'s name for `path`: links resolved and each name spelled as on disk, found without opening anything.
    private static func realName(of path: String) -> String? {
        guard let real = realpath(path, nil) else { return nil }
        defer { free(real) }
        return String(cString: real)
    }

    /// Where the item at `path` sits, or would sit. The deepest existing folder on the way is named by the
    /// kernel (links resolved, spelled as on disk), and the rest is appended as written. The last component is
    /// never followed, since a move takes a link and not what it points to. Nil when the part appended holds
    /// `.` or `..`, which cannot be resolved without the folders.
    static func located(_ path: String) -> String? {
        located(path, naming: name(of:))
    }

    /// `located`, with `realpath` naming the folders. Opening a folder inside another app's container makes macOS ask
    /// the person for that app's data, and looking a path up there does not, so this is what the guard asks of the
    /// places it protects. `realpath` gives the kernel's answer for any path but one that begins with `/.vol/`,
    /// `/.nofollow/` or `/.resolve/`, and a place named from a home folder never does.
    static func locatedWithoutOpening(_ path: String) -> String? {
        located(path, naming: realName(of:))
    }

    private static func located(_ path: String, naming name: (String) -> String?) -> String? {
        guard path != "/" else { return path }
        var ancestor = (path as NSString).deletingLastPathComponent
        var rest = [(path as NSString).lastPathComponent]
        while true {
            if let folder = name(ancestor) {
                guard !rest.contains(where: { $0 == "." || $0 == ".." }) else { return nil }
                return (folder == "/" ? "" : folder) + "/" + rest.reversed().joined(separator: "/")
            }
            guard ancestor != "/", !ancestor.isEmpty else { return nil }
            rest.append((ancestor as NSString).lastPathComponent)
            ancestor = (ancestor as NSString).deletingLastPathComponent
        }
    }

    /// True when `url`, as written or as the kernel names it, is data `ProtectedData` refuses (mail, keys,
    /// iCloud Drive and the like). Whatever a pattern says, such a path is never a leftover.
    static func isIrreplaceable(_ url: URL, home: String) -> Bool {
        let path = url.path(percentEncoded: false)
        return ProtectedData.refuses(path, home: home)
            || ProtectedData.refuses(canonical(url).path(percentEncoded: false), home: home)
    }

    /// Where a pattern comes from, which says how it is read.
    enum Source {
        /// Peel's own, a shell pattern for a tool's folders: every match counts.
        case peel
        /// A cask's, read as Homebrew reads it with Ruby's `Dir.glob`: `{a,b}` for each alternative, a backslash
        /// quoting the next character, and `**/` for any number of folders but hidden ones and links. Being data from
        /// elsewhere, it keeps `glob`'s limits: 128 paths on macOS whatever `gl_matchc` says (`GLOB_LIMIT_STAT` in
        /// Libc's `glob.c`), and as many entries read as `GLOB_LIMIT_READDIR`, for a `**/` too.
        case cask
    }

    /// `name` written into a `.peel` pattern so that it matches only itself. Peel's patterns are read without
    /// backslash escapes, so each `*`, `?` and `[` goes inside brackets of its own.
    static func literal(_ name: String) -> String {
        name.reduce(into: "") { text, character in
            if "*?[".contains(character) {
                text += "[\(character)]"
            } else {
                text.append(character)
            }
        }
    }

    static let entriesAStarReads = 16_384

    /// What the `**/` of a cask's pattern did not read, for whoever shows what it found.
    struct LeftUnread: Sendable, Equatable {
        /// The folders that hold more entries than a `**/` reads: counted, not read, and nothing in them matched.
        var crowded: [CrowdedFolder] = []
        /// The folders a pattern's first `**/` started from, where it or a later one had no entries left to read before
        /// it reached every folder below.
        var cutShort: [URL] = []

        var isEmpty: Bool { crowded.isEmpty && cutShort.isEmpty }
    }

    /// The existing files `pattern` names, leaving out irreplaceable ones (`isIrreplaceable`). A pattern without a
    /// leading `/` or `~` is read relative to `home`.
    static func expand(_ pattern: String, home: URL, from source: Source) -> [URL] {
        var left = LeftUnread()
        return expand(pattern, home: home, from: source, leaving: &left)
    }

    /// `expand`, with what a `**/` did not read added to `left`.
    static func expand(_ pattern: String, home: URL, from source: Source, leaving left: inout LeftUnread) -> [URL] {
        let root = comparablePath(of: home)
        var path = pattern
        if path.hasPrefix("~") {
            path = root + path.dropFirst()
        } else if !path.hasPrefix("/") {
            path = root + "/" + path
        }
        guard source == .cask, path.contains("/**/") else { return matches(of: path, root: root, source: source) }
        var toRead = entriesAStarReads
        return matchesThroughStars(of: path, root: root, toRead: &toRead, left: &left)
    }

    /// What a cask's `path` names when its first `**/` stands for the folder before it and every folder below.
    private static func matchesThroughStars(
        of path: String, root: String, toRead: inout Int, left: inout LeftUnread
    ) -> [URL] {
        guard let star = path.range(of: "/**/") else { return matches(of: path, root: root, source: .cask) }
        let rest = path[star.upperBound...]
        var found: [URL] = []
        for start in matches(of: String(path[..<star.lowerBound]), root: root, source: .cask) where start.isRealFolder {
            var below = LeftUnread()
            for folder in folders(from: start, toRead: &toRead, left: &below) {
                let inside = quoted(comparablePath(of: folder)) + "/" + rest
                found += matchesThroughStars(of: inside, root: root, toRead: &toRead, left: &below)
            }
            left.crowded += below.crowded
            // A later `**/` starts inside this one, at as many folders as this one found: `start` names them all.
            if !below.cutShort.isEmpty { left.cutShort.append(start) }
        }
        return found
    }

    /// `start` and every folder below it, level by level, but hidden ones and links, each counted before it is read.
    /// One holding more than a `**/` reads at all is left out, with what is in it, and noted as crowded; one holding
    /// only more than is left `toRead` ends the walk, noted as cut short at `start`.
    private static func folders(from start: URL, toRead: inout Int, left: inout LeftUnread) -> [URL] {
        var found = [start]
        var level = [start]
        var ranOut = false
        while !level.isEmpty, !ranOut {
            var below: [URL] = []
            for folder in level {
                guard toRead > 0 else {
                    ranOut = true
                    break
                }
                switch ScanReads.listing(of: folder, limit: toRead) {
                case .names(let names):
                    toRead -= names.count
                    below += names.filter { !$0.hasPrefix(".") }
                        .map { folder.appending(path: $0, directoryHint: .notDirectory) }
                        .filter(\.isRealFolder)
                case .holdsTooMany(let count):
                    // Where the file system keeps no count, the names read until the limit tell: they were a whole
                    // walk's worth only when nothing had been read before.
                    let isTooFull = count.map { $0 > entriesAStarReads } ?? (toRead == entriesAStarReads)
                    if isTooFull {
                        left.crowded.append(CrowdedFolder(url: folder, entries: count))
                        found.removeAll { $0 == folder }
                    }
                    if count == nil || !isTooFull { toRead = 0 }
                    if !isTooFull { ranOut = true }
                case .missing, .unreadable:
                    break
                }
            }
            found += below
            level = below
        }
        if ranOut { left.cutShort.append(start) }
        return found
    }

    /// `path` with every character `glob` reads as a pattern quoted, so a folder's own name is taken as written.
    private static func quoted(_ path: String) -> String {
        path.reduce(into: "") { text, character in
            if "\\*?[]{}".contains(character) { text.append("\\") }
            text.append(character)
        }
    }

    private static func matches(of path: String, root: String, source: Source) -> [URL] {
        // A path with no wildcard (`*`, `?`, and for a cask `{`) that exists is taken as written, so a bracket in a
        // real name (`App [Beta]`) is not read as a character class.
        let isPattern = path.contains("*") || path.contains("?") || (source == .cask && path.contains("{"))
        if !isPattern, FileManager.default.fileExists(atPath: path) {
            let url = entry(named: path)
            return isIrreplaceable(url, home: root) ? [] : [url]
        }
        guard isPattern || path.contains("[") else { return [] }

        var results = glob_t()
        defer { globfree(&results) }
        let flags = switch source {
        case .peel: GLOB_NOSORT | GLOB_NOESCAPE
        case .cask: GLOB_NOSORT | GLOB_BRACE | GLOB_LIMIT
        }
        // At its limit, `glob` returns GLOB_NOSPACE with the paths found so far.
        let code = glob(path, flags, nil, &results)
        guard code == 0 || code == GLOB_NOSPACE, results.gl_pathv != nil else { return [] }
        return (0..<Int(results.gl_pathc)).compactMap { index in
            guard let pointer = results.gl_pathv[index] else { return nil }
            let url = entry(named: String(cString: pointer))
            return isIrreplaceable(url, home: root) ? nil : url
        }
    }

    /// The entry `path` names. A path that ends in `/` names folders only, and the kernel follows a link to what it
    /// leads to when the slash is kept, so the entry is named without it.
    private static func entry(named path: String) -> URL {
        spelledOnDisk(URL(filePath: path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path))
    }

    /// `url` with each name the disk holds written as the disk writes it. The disk answers to a name in other
    /// capitals, as a cask or a receipt's identifier may write one, and an item named that way would be shown, recorded
    /// and put back under a name that is not its own. Read without opening anything or following a link.
    static func spelledOnDisk(_ url: URL) -> URL {
        var spelled: [String] = []
        var isOnDisk = true
        for name in PathComponents.of(url.path(percentEncoded: false)) {
            let place = URL(filePath: "/" + (spelled + [name]).joined(separator: "/"), directoryHint: .notDirectory)
            let onDisk = isOnDisk ? (try? place.resourceValues(forKeys: [.nameKey]))?.name : nil
            isOnDisk = onDisk != nil
            spelled.append(onDisk ?? name)
        }
        let path = "/" + spelled.joined(separator: "/")
        return URL(filePath: path, directoryHint: url.hasDirectoryPath ? .isDirectory : .notDirectory)
    }
}
