public import Foundation

/// Renames one of Peel's own files that cannot be read, so the next save does not overwrite it.
public enum DamagedFile {
    public static func setAside(_ url: URL) -> URL? {
        try? settingAside(url)
    }

    /// Renames `url` as `setAside` does, or throws what macOS answered.
    @discardableResult
    public static func settingAside(_ url: URL) throws -> URL {
        let folder = url.deletingLastPathComponent()
        let name = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        let stamp = Date.now.formatted(stamp)
        var destination = folder.appending(path: "\(name)-damaged-\(stamp).\(ext)")
        var attempt = 2
        while FileManager.default.fileExists(atPath: destination.path(percentEncoded: false)) {
            destination = folder.appending(path: "\(name)-damaged-\(stamp)-\(attempt).\(ext)")
            attempt += 1
        }
        try FileManager.default.moveItem(at: url, to: destination)
        return destination
    }

    /// What `setAside` made of `url`, known by the name it gives, or nil when the folder can't be listed. A folder or a
    /// link that stood in the place of the file is renamed as it is, so a copy can be either.
    public static func copies(of url: URL) -> [URL]? {
        let folder = url.deletingLastPathComponent()
        let path = folder.path(percentEncoded: false)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
            var info = stat()
            return lstat(path, &info) != 0 && errno == ENOENT ? [] : nil
        }
        let prefix = "\(url.deletingPathExtension().lastPathComponent)-damaged-"
        let suffix = ".\(url.pathExtension)"
        return names.filter { name in
            guard name.hasPrefix(prefix), name.hasSuffix(suffix) else { return false }
            let stamp = name.dropFirst(prefix.count).dropLast(suffix.count)
            return stamp.wholeMatch(of: /[0-9]{4,}-[0-9]{2}-[0-9]{2}-[0-9]{6}(-[0-9]+)?/) != nil
        }.map { folder.appending(path: $0) }
    }

    private static let stamp = Date.VerbatimFormatStyle(
        format: """
            \(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)-\
            \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)\(second: .twoDigits)
            """,
        timeZone: .current,
        // The user's own calendar would put a Buddhist or Japanese year in the name.
        calendar: Calendar(identifier: .gregorian)
    )
}
