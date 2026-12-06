import Darwin

/// What the volume a path is on says of the interfaces it implements: the word of `getattrlist(2)`'s
/// ATTR_VOL_CAPABILITIES that holds cloning, snapshots and native extended attributes, read once for every question.
struct VolumeInterfaces {
    private let valid: UInt32
    private let implemented: UInt32

    /// Nil when the volume does not answer.
    init?(of path: String) {
        var request = attrlist()
        request.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        request.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES)
        // Layout: UInt32 length, then the capabilities, whose second word is the interfaces.
        var buffer = [UInt8](
            repeating: 0,
            count: MemoryLayout<UInt32>.size + MemoryLayout<vol_capabilities_attr_t>.size
        )
        let status = buffer.withUnsafeMutableBytes { bytes in
            getattrlist(path, &request, bytes.baseAddress, bytes.count, 0)
        }
        guard status == 0 else { return nil }
        let capabilities = buffer.withUnsafeBytes { bytes in
            bytes.loadUnaligned(fromByteOffset: MemoryLayout<UInt32>.size, as: vol_capabilities_attr_t.self)
        }
        valid = capabilities.valid.1
        implemented = capabilities.capabilities.1
    }

    /// Whether the volume does `capability` (a `VOL_CAP_INT_` bit), or nil when it does not say.
    func says(_ capability: Int32) -> Bool? {
        let bit = UInt32(capability)
        guard valid & bit != 0 else { return nil }
        return implemented & bit != 0
    }
}
