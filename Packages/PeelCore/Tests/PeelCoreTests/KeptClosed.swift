import Foundation
@testable import PeelCore

extension FullDiskAccess {
    /// Stands in for the privacy protection of macOS, which no test can turn on for a folder.
    static func keeping(_ folders: [URL], closedWith access: AccessState) -> @Sendable (URL) -> Refusal? {
        let real = listing
        let closed = Set(folders.map(PathPattern.comparablePath(of:)))
        let probes = Set(probes(in: .homeDirectory).map(PathPattern.comparablePath(of:)))
        return { url in
            let path = PathPattern.comparablePath(of: url)
            if closed.contains(path) { return .privacy }
            guard probes.contains(path) else { return real(url) }
            return switch access {
            case .granted: nil
            case .missing: .privacy
            case .unknown: .other
            }
        }
    }
}
