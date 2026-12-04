import Darwin

/// What the volume a path is on says of the interfaces it implements: the word of `getattrlist(2)`'s
/// ATTR_VOL_CAPABILITIES that holds cloning, snapshots and native extended attributes.
enum VolumeInterfaces {
    /// Whether the volume does `capability` (a `VOL_CAP_INT_` bit), or nil when it does not say.
    static func say(_ capability: Int32, of path: String) -> Bool? {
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
        let bit = UInt32(capability)
        guard capabilities.valid.1 & bit != 0 else { return nil }
        return capabilities.capabilities.1 & bit != 0
    }
}
