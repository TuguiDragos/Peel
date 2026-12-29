import Compression
import Foundation

/// Reads the names a ZIP archive lists, or one small file in it, without extracting anything, by the ZIP64 records too,
/// which one past 4 GB or 65,535 entries keeps. Nil for a link, and for an archive that cannot be read in full.
enum ZipDirectory {
    /// 64 MB: far more than the directory of an app's archive needs, while capping what an untrusted file can
    /// make Peel read.
    static let largestDirectory = 64 * 1_048_576
    static let mostEntries = 500_000

    private static let endRecord: UInt32 = 0x0605_4b50
    private static let zip64Locator: UInt32 = 0x0706_4b50
    private static let zip64EndRecord: UInt32 = 0x0606_4b50
    private static let directoryEntry: UInt32 = 0x0201_4b50
    private static let localEntry: UInt32 = 0x0403_4b50

    private struct Entry {
        let name: String
        let isEncrypted: Bool
        let method: UInt16
        let packedSize: UInt64
        let size: UInt64
        let offset: UInt64
    }

    static func names(at url: URL) -> [String]? {
        entries(at: url)?.map(\.name)
    }

    /// The one file in the archive whose name `isWanted` takes. Nil when it takes several, and for a file larger than
    /// `maximum`, encrypted, or packed in any way but the usual one.
    static func file(
        in url: URL, maximum: Int = BoundedRead.maximumBytes, where isWanted: (String) -> Bool
    ) -> (name: String, data: Data)? {
        guard let wanted = entries(at: url)?.filter({ isWanted($0.name) }), wanted.count == 1, let entry = wanted.first,
              !entry.isEncrypted, entry.size <= UInt64(maximum), entry.packedSize <= UInt64(maximum),
              let start = Int(exactly: entry.offset),
              let header = read(url, at: start, count: 30), header.number(UInt32.self, at: 0) == localEntry
        else { return nil }
        let names = Int(header.number(UInt16.self, at: 26)) + Int(header.number(UInt16.self, at: 28))
        guard let packed = read(url, at: start + 30 + names, count: Int(entry.packedSize)) else { return nil }
        switch entry.method {
        case 0: return packed.count == Int(entry.size) ? (entry.name, Data(packed)) : nil
        case 8: return inflated(packed, to: Int(entry.size)).map { (entry.name, $0) }
        default: return nil
        }
    }

    private static func inflated(_ packed: [UInt8], to size: Int) -> Data? {
        // One byte more than it should fill shows data that goes on past the size the archive gives.
        var data = Data(count: size + 1)
        let filled = data.withUnsafeMutableBytes { bytes in
            compression_decode_buffer(
                bytes.baseAddress!.assumingMemoryBound(to: UInt8.self), size + 1, packed, packed.count, nil,
                COMPRESSION_ZLIB
            )
        }
        return filled == size ? data.dropLast() : nil
    }

    private static func entries(at url: URL) -> [Entry]? {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size >= 22
        else { return nil }
        let size = Int(info.st_size)
        // The end record is 22 bytes, and a comment of up to 65,535 bytes may follow it.
        let tailLength = min(size, 22 + 65_535)
        let tailStart = size - tailLength
        guard let tail = read(url, at: tailStart, count: tailLength),
              let end = tail.lastIndex(of: endRecord, from: tail.count - 22) else { return nil }
        var count = UInt64(tail.number(UInt16.self, at: end + 10))
        var directorySize = UInt64(tail.number(UInt32.self, at: end + 12))
        var directoryOffset = UInt64(tail.number(UInt32.self, at: end + 16))
        if count == 0xFFFF || directorySize == 0xFFFF_FFFF || directoryOffset == 0xFFFF_FFFF {
            guard let located = read(url, at: tailStart + end - 20, count: 20),
                  located.number(UInt32.self, at: 0) == zip64Locator,
                  let start = Int(exactly: located.number(UInt64.self, at: 8)),
                  let record = read(url, at: start, count: 56),
                  record.number(UInt32.self, at: 0) == zip64EndRecord else { return nil }
            count = record.number(UInt64.self, at: 32)
            directorySize = record.number(UInt64.self, at: 40)
            directoryOffset = record.number(UInt64.self, at: 48)
        }
        guard count <= UInt64(mostEntries), directorySize <= UInt64(largestDirectory),
              directoryOffset <= UInt64(size), directorySize <= UInt64(size) - directoryOffset,
              let directory = read(url, at: Int(directoryOffset), count: Int(directorySize)) else { return nil }

        var entries: [Entry] = []
        var offset = 0
        for _ in 0..<count {
            guard offset + 46 <= directory.count, directory.number(UInt32.self, at: offset) == directoryEntry else {
                return nil
            }
            let extra = offset + 46 + Int(directory.number(UInt16.self, at: offset + 28))
            let comment = extra + Int(directory.number(UInt16.self, at: offset + 30))
            guard extra <= directory.count else { return nil }
            entries.append(entry(at: offset, extra: extra..<comment, in: directory))
            offset = comment + Int(directory.number(UInt16.self, at: offset + 32))
        }
        return entries
    }

    private static func entry(at offset: Int, extra: Range<Int>, in directory: [UInt8]) -> Entry {
        // In the order in which the ZIP64 field gives those too large for their four bytes.
        var sizes = [24, 20, 42].map { UInt64(directory.number(UInt32.self, at: offset + $0)) }
        var field = extra.lowerBound
        while field + 4 <= min(extra.upperBound, directory.count) {
            let start = field + 4, end = start + Int(directory.number(UInt16.self, at: field + 2))
            if directory.number(UInt16.self, at: field) == 1, end <= min(extra.upperBound, directory.count) {
                var next = start
                for index in sizes.indices where sizes[index] == 0xFFFF_FFFF && next + 8 <= end {
                    sizes[index] = directory.number(UInt64.self, at: next)
                    next += 8
                }
            }
            field = end
        }
        return Entry(
            name: String(decoding: directory[(offset + 46)..<extra.lowerBound], as: UTF8.self),
            isEncrypted: directory.number(UInt16.self, at: offset + 8) & 1 != 0,
            method: directory.number(UInt16.self, at: offset + 10),
            packedSize: sizes[1], size: sizes[0], offset: sizes[2]
        )
    }

    private static func read(_ url: URL, at offset: Int, count: Int) -> [UInt8]? {
        BoundedRead.bytes(of: url, from: offset, count: count).map { [UInt8]($0) }
    }
}

private extension [UInt8] {
    /// Reads the number at `offset`, little-endian like every number in the format.
    func number<Number: FixedWidthInteger>(_: Number.Type, at offset: Int) -> Number {
        (0..<MemoryLayout<Number>.size).reduce(Number.zero) { $0 | Number(self[offset + $1]) << (8 * $1) }
    }

    func lastIndex(of signature: UInt32, from start: Int) -> Int? {
        var index = start
        while index >= 0 {
            if number(UInt32.self, at: index) == signature { return index }
            index -= 1
        }
        return nil
    }
}
