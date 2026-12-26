import Foundation
@testable import PeelCore
import PeelPrivileged

/// A network disk that does not answer, mounted at each of `places` while `test` runs: no Mac can make one on demand.
/// It answers again whenever `isSilent` says so.
enum UnansweringDisk {
    static func mounted<T>(
        at places: [URL], while isSilent: @escaping @Sendable () -> Bool = { true }, _ test: () async throws -> T
    ) async rethrows -> T {
        let (mounts, asked) = standIn(for: places)
        return try await MountTable.$alsoMounted.withValue(mounts) {
            try await SlowRead.$isSilent.withValue({ asked.contains($0) && isSilent() }, operation: test)
        }
    }

    static func mounted<T>(
        at places: [URL], while isSilent: @escaping @Sendable () -> Bool = { true }, _ test: () throws -> T
    ) rethrows -> T {
        let (mounts, asked) = standIn(for: places)
        return try MountTable.$alsoMounted.withValue(mounts) {
            try SlowRead.$isSilent.withValue({ asked.contains($0) && isSilent() }, operation: test)
        }
    }

    /// A place is asked about as it is written and as the kernel names it.
    private static func standIn(for places: [URL]) -> (mounts: [MountTable.Mount], asked: Set<String>) {
        let written = places.map(PathPattern.comparablePath)
        let named = written.map { PathPattern.locatedWithoutOpening($0) ?? $0 }
        return (
            named.map { .init(place: PathComponents.of($0), isTheAutomounters: false, isOnTheNetwork: true) },
            Set(written + named)
        )
    }
}
