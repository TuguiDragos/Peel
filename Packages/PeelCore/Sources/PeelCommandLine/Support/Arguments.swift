import ArgumentParser
import Foundation
import PeelCore
import Synchronization

/// What goes with a command's own `--remove`, which each command declares with the help that says what it moves.
struct RemovalOptions: ParsableArguments {
    /// The help of `--remove` for a command that moves what Peel suggests.
    static let movesWhatPeelSuggests: ArgumentHelp = "Move what Peel suggests to the Trash."

    @Flag(name: .customLong("dry-run"), help: "Show what would go without moving anything.")
    var dryRun = false

    @Flag(name: .shortAndLong, help: "Don't ask for confirmation.")
    var yes = false

    func validate(removing remove: Bool, with output: OutputOptions) throws {
        guard remove || (!dryRun && !yes) else {
            throw ValidationError("--dry-run and --yes only go with --remove.")
        }
        if remove, !yes, !dryRun {
            // A question asked while JSON is written would have no list to answer.
            if output.json {
                throw ValidationError("With --json, Peel shows no plan to answer. Add --yes, or --dry-run to see what would go.")
            }
            try Output.requireConfirmable()
        }
    }
}

struct OutputOptions: ParsableArguments {
    @Flag(help: "Print JSON instead of text.")
    var json = false
}

enum KindArgument: String, CaseIterable, ExpressibleByArgument {
    case documents
    case images
    case movies
    case audio
    case archives
    case diskImages = "disk-images"

    /// What `--help` and the manual page say beside each value.
    var defaultValueDescription: String {
        switch self {
        case .documents: "Text files, PDFs, and other documents, not source code"
        case .images: "Pictures and photos"
        case .movies: "Videos"
        case .audio: "Music and other sound"
        case .archives: "Zip files and other archives"
        case .diskImages: "Disk images, such as .dmg files"
        }
    }

    var fileKind: FileKind {
        switch self {
        case .documents: .documents
        case .images: .images
        case .movies: .movies
        case .audio: .audio
        case .archives: .archives
        case .diskImages: .diskImages
        }
    }
}

enum FormatArgument: String, CaseIterable, ExpressibleByArgument {
    case text
    case json
    case csv
    case brewfile

    /// What `--help` and the manual page say beside each value.
    var defaultValueDescription: String {
        switch self {
        case .text: "A line per app, with its version and where it came from"
        case .json: "Every detail, for scripts"
        case .csv: "A table for a spreadsheet"
        case .brewfile: "What Homebrew can install again, for `brew bundle`"
        }
    }

    var format: Inventory.Format {
        switch self {
        case .text: .text
        case .json: .json
        case .csv: .csv
        case .brewfile: .brewfile
        }
    }
}

/// A size in bytes, written as a number with an optional decimal unit such as 500KB or 1.5GB.
struct ByteSize: ExpressibleByArgument, Equatable {
    private static let units: [(suffix: String, multiplier: Double)] = [
        ("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("KB", 1e3), ("T", 1e12), ("G", 1e9), ("M", 1e6), ("K", 1e3), ("B", 1),
    ]

    let bytes: Int64

    init(bytes: Int64) {
        self.bytes = bytes
    }

    init?(argument: String) {
        let text = argument.trimmingCharacters(in: .whitespaces).uppercased()
        let unit = Self.units.first { text.hasSuffix($0.suffix) }
        let number = unit.map { String(text.dropLast($0.suffix.count)) } ?? text
        guard let value = Double(number.trimmingCharacters(in: .whitespaces)), value.isFinite, value >= 0 else {
            return nil
        }
        let bytes = (value * (unit?.multiplier ?? 1)).rounded()
        guard bytes < Double(Int64.max) else { return nil }
        self.bytes = Int64(bytes)
    }
}

/// Refuses an empty path, which `URL(argument:)` reads as the folder the command runs from: a script whose variable was
/// never set has to stop rather than work there.
func refuseEmptyPaths(_ paths: [String]) throws {
    guard paths.contains(where: \.isEmpty) else { return }
    throw ValidationError("A path can't be empty. Write . for the current folder.")
}

/// What `read` answers, read on a thread of its own, or nil when it doesn't come within `budget`: a path on a network
/// volume that stopped answering would hold the command for as long as its server stays away.
func answeredInTime<T: Sendable>(
    within budget: TimeInterval = FileSize.budget, _ read: @escaping @Sendable () -> T
) -> T? {
    answersInTime(for: [()], within: budget) { _ in read() }[0]
}

/// What `read` answers for each of `items`, each read on a thread of its own, as `answeredInTime` reads one.
func answersInTime<Item: Sendable, T: Sendable>(
    for items: [Item], within budget: TimeInterval = FileSize.budget, _ read: @escaping @Sendable (Item) -> T
) -> [T?] {
    let answers = Mutex([T?](repeating: nil, count: items.count))
    let group = DispatchGroup()
    for (index, item) in items.enumerated() {
        group.enter()
        let thread = Thread {
            let value = read(item)
            answers.withLock { $0[index] = value }
            group.leave()
        }
        thread.stackSize = 512 * 1_024
        thread.start()
    }
    _ = group.wait(timeout: .now() + budget)
    return answers.withLock { $0 }
}

/// Returns whether `url` is an existing folder, so a wrong path gets an error rather than an empty result.
func isAFolder(_ url: URL) -> Bool {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
        && isDirectory.boolValue
}

extension URL {
    /// A file, folder, or app given on the command line, relative to the current directory. What is there is
    /// named as a file or as a folder, as the disk says, so it compares equal to the same item named anywhere else.
    init(argument: String) {
        self.init(argument: argument, relativeTo: .currentFolder)
    }

    init(argument: String, relativeTo folder: URL) {
        let path = (argument as NSString).expandingTildeInPath
        // As its names say when its disk doesn't answer in time.
        self = answeredInTime {
            URL(filePath: path, directoryHint: .checkFileSystem, relativeTo: folder).standardizedFileURL
        } ?? URL(filePath: path, directoryHint: .inferFromPath, relativeTo: folder).absoluteURL
    }

    /// The folder the command was run from.
    static var currentFolder: URL {
        URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
    }
}
