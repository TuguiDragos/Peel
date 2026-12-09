import Foundation
internal import PeelPrivileged

/// The disk images attached right now, which `hdiutil info` names (`man hdiutil`). macOS's newer disk image service
/// holds one open under an account of its own, so the open files Peel reads can't show that it is in use.
enum AttachedDiskImages {
    /// The path of each, or nil when `hdiutil` didn't answer or one of them is no longer at its path: renamed or moved
    /// while attached, it is a file Peel can't tell, so no disk image is known to be closed.
    @concurrent
    static func paths() async -> [String]? {
        guard case .success(let output) = await Subprocess.run("/usr/bin/hdiutil", ["info", "-plist"], timeout: 10),
              output.status == 0,
              let plist = try? PropertyListSerialization.propertyList(from: output.standardOutput, format: nil),
              let images = (plist as? [String: Any])?["images"] as? [[String: Any]]
        else { return nil }
        return paths(of: images)
    }

    static func paths(of images: [[String: Any]]) -> [String]? {
        let paths = images.compactMap { $0["image-path"] as? String }
        return paths.contains { URL(filePath: $0).isMissing } ? nil : paths
    }

    /// Whether `url` is a kind of file `hdiutil attach` opens (`man hdiutil`): a UDIF image, a CD/DVD master, a
    /// hybrid image, a sparse image or bundle, or an older `.img`.
    static func mayBeAttached(_ url: URL) -> Bool {
        ["dmg", "cdr", "iso", "sparseimage", "sparsebundle", "img"].contains(url.pathExtension.lowercased())
    }
}
