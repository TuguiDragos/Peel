import Foundation

/// Reads a file out of an Electron archive (`.asar`) without running anything.
enum ElectronArchive {
    /// The file named `name` at the top of `archive`, or nil. The archive's own sizes and places are never believed.
    static func file(named name: String, in archive: Data) -> Data? {
        file(named: name, maximumIndex: archive.count, maximumFile: archive.count) { offset, count in
            guard offset >= 0, count >= 0, offset <= archive.count, count <= archive.count - offset else { return nil }
            return Data(archive.dropFirst(offset).prefix(count))
        }
    }

    /// The file named `name` at the top of the archive at `url`, read from its index and that file alone, or nil; an
    /// index over `maximumIndex` bytes or a file over `maximumFile` is not read.
    static func file(
        named name: String, inArchiveAt url: URL, maximumIndex: Int = 32 << 20, maximumFile: Int = 1 << 20
    ) -> Data? {
        file(named: name, maximumIndex: maximumIndex, maximumFile: maximumFile) { offset, count in
            BoundedRead.bytes(of: url, from: offset, count: count)
        }
    }

    /// The file named `name`, read through `read`, which answers the bytes at an offset or nil.
    private static func file(
        named name: String, maximumIndex: Int, maximumFile: Int, read: (_ offset: Int, _ count: Int) -> Data?
    ) -> Data? {
        func number(_ data: Data, at offset: Int) -> Int {
            Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }.littleEndian)
        }
        guard let head = read(0, 16) else { return nil }
        let indexSize = number(head, at: 4), indexLength = number(head, at: 12)
        guard indexLength <= maximumIndex, let json = read(16, indexLength),
              let index = try? JSONSerialization.jsonObject(with: json),
              let files = (index as? [String: Any])?["files"] as? [String: Any],
              let entry = files[name] as? [String: Any], entry["unpacked"] as? Bool != true,
              let size = entry["size"] as? Int, size >= 0, size <= maximumFile,
              let offset = (entry["offset"] as? String).flatMap({ Int($0) }), offset >= 0,
              offset <= Int.max - 8 - indexSize - size
        else { return nil }
        return read(8 + indexSize + offset, size)
    }
}
