import Darwin
import Foundation

extension ProtectedData {
    /// Whether what is at `inside` in rclone's cache folder, `cache`, exists nowhere else: a file written to a mounted
    /// remote and not uploaded yet, or the listings `rclone bisync` starts its next run from. Without them it runs only
    /// with `--resync`, which brings back what was deleted since. The rest of the folder comes back from the remote.
    static func rcloneKeepsWork(in cache: String, at inside: ArraySlice<String>) -> Finding {
        var left = FolderEntries.lookLimit
        switch inside.first?.lowercased() {
        case nil:
            var finding = rcloneKeepsListings(in: cache + "/bisync")
            guard finding != .found else { return .found }
            let waiting = rcloneHasToUpload(cache + "/vfsMeta", looking: &left)
            guard waiting != .found else { return .found }
            finding.note(waiting)
            return finding
        case "bisync":
            guard let name = inside.dropFirst().first else { return rcloneKeepsListings(in: cache + "/bisync") }
            return isAnRcloneListing(name) ? .found : .nothing
        case "vfs", "vfsmeta":
            let file = ([cache, "vfsMeta"] + inside.dropFirst()).joined(separator: "/")
            return rcloneHasToUpload(file, looking: &left)
        default:
            return .nothing
        }
    }

    private static func isAnRcloneListing(_ name: String) -> Bool { name.contains(".lst") }

    private static func rcloneKeepsListings(in folder: String) -> Finding {
        var finding = Finding.nothing
        let unlisted = eachName(in: folder, followingLinks: false) { name in
            if isAnRcloneListing(name) { finding = .found }
            return finding != .found
        }
        if finding != .found, let unlisted { finding.note(Finding(unlisted)) }
        return finding
    }

    /// `vfsMeta` holds what rclone knows of each file in `vfs`, as JSON under the same path, with `Dirty` true until
    /// the file is uploaded (`vfs/vfscache/item.go`). At most `left` of them are looked at, as many as a look reads.
    private static func rcloneHasToUpload(_ path: String, looking left: inout Int) -> Finding {
        var info = stat()
        guard lstat(path, &info) == 0 else { return [ENOENT, ENOTDIR].contains(errno) ? .nothing : .notKnown }
        switch info.st_mode & S_IFMT {
        case S_IFREG:
            struct CachedFile: Decodable {
                let isToBeUploaded: Bool
                enum CodingKeys: String, CodingKey { case isToBeUploaded = "Dirty" }
            }
            guard let known = contents(ofFileAt: path),
                  let file = try? JSONDecoder().decode(CachedFile.self, from: known)
            else { return .notKnown }
            return file.isToBeUploaded ? .found : .nothing
        case S_IFDIR:
            var finding = Finding.nothing
            let unlisted = eachName(in: path, followingLinks: false) { name in
                guard !isLeftByFinder(name) else { return true }
                left -= 1
                guard left >= 0 || WholeLook.current != nil else {
                    finding.note(.tooMany)
                    return false
                }
                let inside = rcloneHasToUpload(path + "/" + name, looking: &left)
                if inside == .found { finding = .found } else { finding.note(inside) }
                return inside != .found
            }
            if finding != .found, let unlisted { finding.note(Finding(unlisted)) }
            return finding
        default:
            return .nothing
        }
    }

    private static func contents(ofFileAt path: String) -> Data? {
        let file = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 1 << 24 else { return nil }
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        return read(file, &bytes, bytes.count) == bytes.count ? Data(bytes) : nil
    }
}
