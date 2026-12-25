import Foundation
import Observation
import PeelCore

/// The line an account that is not an administrator adds to its shell to run `peel`, as Settings last read it, so a
/// page that opens again has it from its first frame.
@Observable
final class LineForTheShell {
    static let shared = LineForTheShell { @concurrent in
        await CommandLineTool.shellLine(embedded: Bundle.main.bundleURL.appending(path: "Contents/Helpers/peel"))
    }

    private(set) var line: CommandLineTool.ShellLine?
    private let reads: @Sendable () async -> CommandLineTool.ShellLine?
    private let readings = OneRunAtATime()

    init(reads: @escaping @Sendable () async -> CommandLineTool.ShellLine?) {
        self.reads = reads
    }

    func refresh() async {
        await readings.run { line = await reads() }
    }
}
