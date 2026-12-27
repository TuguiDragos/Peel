import Foundation

/// The newest build of the helper that has run on this Mac, in a file only root can change: an older helper serves
/// nothing afterward.
public struct NewestHelper: Sendable {
    private let path: String
    /// A Debug build runs beside newer and older ones, so it neither leaves the file nor is stopped by it.
    private let isADebugBuild: Bool

    public init() {
        self.init(at: HelperLedger.earlierFolder, isADebugBuild: CodeSigning.isADebugBuild)
    }

    init(at path: String, isADebugBuild: Bool) {
        self.path = path
        self.isADebugBuild = isADebugBuild
    }

    /// Whether the helper of `build` may serve. A file that holds no build stops nobody: only root writes it, and
    /// refusing over it would stop the newest helper too.
    public func allows(_ build: @autoclosure () -> String?) -> Bool {
        guard !isADebugBuild, let noted else { return true }
        return build().map { $0.compare(noted, options: .numeric) != .orderedAscending } ?? false
    }

    /// Writes `build`, which `allows` let through, by way of a file in `folder`, the ledger's own.
    func note(_ build: String, through folder: String) {
        guard !isADebugBuild, noted != build else { return }
        _ = HelperLedger.write(Data((build + "\n").utf8), to: path, through: folder + "/newest", mode: 0o644)
    }

    private var noted: String? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        let build = text.trimmingCharacters(in: .newlines)
        return build.wholeMatch(of: /[0-9]+(\.[0-9]+)*/) == nil ? nil : build
    }
}
