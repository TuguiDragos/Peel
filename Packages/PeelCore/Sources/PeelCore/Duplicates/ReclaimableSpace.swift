import Darwin
import Foundation

enum ReclaimableSpace {
    /// The bytes the file's blocks take on disk, which for a compressed or sparse file is less than its size.
    static func allocated(_ url: URL) -> Int64 {
        var info = stat()
        guard lstat(url.path(percentEncoded: false), &info) == 0 else { return 0 }
        return blockBytes(info)
    }

    /// The bytes `info` says the file's blocks take, capped: a server can report any number of blocks.
    private static func blockBytes(_ info: stat) -> Int64 {
        Int64(info.st_blocks).multipliedCapped(by: 512)
    }

    /// The bytes the file holds: its length less its holes, so a file made only of holes holds nothing. APFS
    /// keeps holes, while HFS+, FAT, and exFAT fill them in. A compressed file counts at its full length, since
    /// its few blocks (none when its bytes sit in an extended attribute) come from compression, not holes.
    static func held(_ info: stat) -> Int64 {
        info.st_flags & UInt32(UF_COMPRESSED) != 0 ? info.st_size : min(info.st_size, blockBytes(info))
    }

    /// A file's full clones, itself among them, which all hold the same blocks (`getattrlist(2)`).
    struct Clones: Sendable, Hashable {
        let id: UInt64
        let disk: dev_t
        let count: Int
    }

    /// The bytes removing the file would free: none while it has other hard links, and otherwise every block it
    /// does not share with an APFS clone.
    static func of(_ url: URL) -> Int64 {
        let file = file(at: url)
        return file.names > 1 ? 0 : file.alone
    }

    /// What `url` holds alone, whatever other names it has, and its full clones when there are others.
    static func file(at url: URL) -> (alone: Int64, names: Int, clones: Clones?) {
        let path = url.path(percentEncoded: false)
        var info = stat()
        guard lstat(path, &info) == 0 else { return (0, 1, nil) }
        // exFAT and FAT answer the private size with zero, though they share no block.
        guard canShareBlocks(path) else { return (blockBytes(info), Int(info.st_nlink), nil) }
        let blocks = forkAttributes(of: path)
        let alone = freed(
            allocated: blockBytes(info), privateSize: blocks?.privateSize, mayBeShared: blocks?.mayBeShared,
            isCompressed: info.st_flags & UInt32(UF_COMPRESSED) != 0
        )
        let clones = blocks?.clones.map { Clones(id: $0.id, disk: info.st_dev, count: $0.count) }
        return (alone, Int(info.st_nlink), clones)
    }

    /// What removing a file with one name frees, from what `getattrlist(2)` says of it. A file that was never
    /// cloned frees every block it takes, those a snapshot keeps included, since they come back once macOS deletes
    /// the snapshot.
    static func freed(allocated: Int64, privateSize: Int64?, mayBeShared: Bool?, isCompressed: Bool) -> Int64 {
        guard mayBeShared == true else { return allocated }
        // The private size counts only the data fork, while a compressed file keeps its bytes in its resource fork or
        // an extended attribute, which the private size leaves out: a clone may hold them all.
        return isCompressed ? 0 : privateSize ?? allocated
    }

    /// Whether the disk `path` is on can clone a file or keep a snapshot, the only ways its files share blocks. True
    /// when the disk does not say.
    private static func canShareBlocks(_ path: String) -> Bool {
        guard let interfaces = VolumeInterfaces(of: path), let clones = interfaces.says(VOL_CAP_INT_CLONE),
              let keepsSnapshots = interfaces.says(VOL_CAP_INT_SNAPSHOT)
        else { return true }
        return clones || keepsSnapshots
    }

    private static func forkAttributes(
        of path: String
    ) -> (privateSize: Int64?, mayBeShared: Bool?, clones: (id: UInt64, count: Int)?)? {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS)
        request.forkattr = attrgroup_t(
            ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_CLONEID | ATTR_CMNEXT_EXT_FLAGS | ATTR_CMNEXT_CLONE_REFCNT
        )

        // Layout, with a place kept for each attribute asked for: UInt32 length, attribute_set_t of returned
        // attributes, then the private size, the clone's number, the extended flags, and the count of clones.
        let returnedExtendedOffset = MemoryLayout<UInt32>.size * 5
        let sizeOffset = MemoryLayout<UInt32>.size * 6
        let cloneOffset = sizeOffset + MemoryLayout<Int64>.size
        let flagsOffset = cloneOffset + MemoryLayout<UInt64>.size
        let countOffset = flagsOffset + MemoryLayout<UInt64>.size
        var buffer = [UInt8](repeating: 0, count: 64)
        let status = buffer.withUnsafeMutableBytes { bytes in
            getattrlist(
                path,
                &request,
                bytes.baseAddress,
                bytes.count,
                UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW | FSOPT_PACK_INVAL_ATTRS)
            )
        }
        guard status == 0 else { return nil }
        return buffer.withUnsafeBytes { bytes in
            let returned = bytes.loadUnaligned(fromByteOffset: returnedExtendedOffset, as: UInt32.self)
            let mapping = UInt32(ATTR_CMNEXT_CLONEID | ATTR_CMNEXT_CLONE_REFCNT)
            // Zero for a compressed file, whose clones macOS does not count.
            let count = returned & mapping == mapping
                ? Int(bytes.loadUnaligned(fromByteOffset: countOffset, as: UInt32.self)) : 0
            return (
                returned & UInt32(ATTR_CMNEXT_PRIVATESIZE) != 0
                    ? bytes.loadUnaligned(fromByteOffset: sizeOffset, as: Int64.self)
                    : nil,
                returned & UInt32(ATTR_CMNEXT_EXT_FLAGS) != 0
                    ? bytes.loadUnaligned(fromByteOffset: flagsOffset, as: UInt64.self)
                        & UInt64(EF_MAY_SHARE_BLOCKS) != 0
                    : nil,
                count > 1 ? (bytes.loadUnaligned(fromByteOffset: cloneOffset, as: UInt64.self), count) : nil
            )
        }
    }
}
