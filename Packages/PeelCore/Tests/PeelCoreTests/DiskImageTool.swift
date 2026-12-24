import Foundation
import Synchronization

/// Runs `hdiutil` and `diskutil` for the tests that make disk images, and throws what the tool said when it fails.
enum DiskImageTool {
    struct Failure: Error, CustomStringConvertible {
        let command: String
        let status: Int32
        let said: String

        var description: String { "\(command) ended with \(status): \(said)" }
    }

    /// Runs `hdiutil` with `arguments`, `input` on its standard input, and answers what it wrote on standard output.
    @discardableResult
    static func hdiutil(_ arguments: String..., input: Data = Data()) async throws -> Data {
        try await hdiutil(arguments, input: input)
    }

    @discardableResult
    static func hdiutil(_ arguments: [String], input: Data = Data()) async throws -> Data {
        if let refusal = refusal(in: ProcessInfo.processInfo.environment) { throw refusal }
        return try await onAThreadOfItsOwn("/usr/bin/hdiutil", arguments, input: input).output
    }

    /// What a test that makes a disk image throws in the part of the tests that makes none.
    struct NoDisksHere: Error, CustomStringConvertible {
        let description = """
            This test makes a disk image in the part of the tests that makes none. Scripts/test_package.sh finds the \
            suites that make them by what their files name: ScratchVolume(, AttachedImage( or DiskImageTool.
            """
    }

    /// `Scripts/test_package.sh` runs the suites that make disk images as a part of their own, and sets this
    /// variable for the other part, so a suite it did not find fails there and says so.
    static func refusal(in environment: [String: String]) -> NoDisksHere? {
        environment["PEEL_TESTS_WITHOUT_DISKS"] == nil ? nil : NoDisksHere()
    }

    @discardableResult
    static func diskutil(_ arguments: String...) async throws -> Data {
        try await diskutil(arguments)
    }

    @discardableResult
    static func diskutil(_ arguments: [String]) async throws -> Data {
        try await onAThreadOfItsOwn("/usr/sbin/diskutil", arguments, input: Data()).output
    }

    /// Takes the disk at `place`, a mount point or a device, away with `diskutil eject`, which `hdiutil` itself names
    /// in place of its `detach` on macOS 27, where `detach` waits on the disk image driver with the volume still
    /// mounted. Answers what the tool said. On a busy Mac `diskutil` can unmount the volume and then fail to eject its
    /// disk, so a disk that is still there is asked for again, by its device once it is unmounted.
    @discardableResult
    static func eject(
        _ place: String, asking diskutil: ([String]) throws -> (output: Data, errors: Data) = diskutilOnThisThread
    ) throws -> String {
        let volume = MountedVolume(at: place)
        var target = place
        var asks = 0
        while true {
            asks += 1
            do {
                let said = try diskutil(["eject", "force", target])
                return String(decoding: said.output + said.errors, as: UTF8.self)
            } catch let failure as Failure {
                guard let volume else { throw failure }
                if MountedVolume(at: place)?.node == volume.node {
                    target = place
                } else {
                    switch volume.standing(asking: diskutil) {
                    case .attached: target = volume.node
                    case .gone: return failure.said
                    case .unknown: break
                    }
                }
                guard asks < ejectAsks else {
                    throw Failure(
                        command: failure.command, status: failure.status,
                        said: failure.said + "\nStill there after \(asks) asks, as \(target)."
                    )
                }
            }
        }
    }

    static let ejectAsks = 10

    static func diskutilOnThisThread(_ arguments: [String]) throws -> (output: Data, errors: Data) {
        try streams("/usr/sbin/diskutil", arguments, input: Data())
    }

    /// The device and the UUID of a mounted volume: macOS gives the name of a device that left to the next disk.
    struct MountedVolume {
        let node: String
        let uuid: String

        /// Nil unless a volume is mounted at `place` itself.
        init?(at place: String) {
            let around = URL(filePath: place).deletingLastPathComponent().path(percentEncoded: false)
            var inside = stat(), outside = stat(), mount = statfs()
            guard stat(place, &inside) == 0, stat(around, &outside) == 0, inside.st_dev != outside.st_dev,
                  statfs(place, &mount) == 0,
                  let uuid = try? URL(filePath: place).resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
            else { return nil }
            node = withUnsafeBytes(of: mount.f_mntfromname) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
            self.uuid = uuid
        }

        enum Standing {
            case attached
            case gone
            case unknown
        }

        func standing(asking diskutil: ([String]) throws -> (output: Data, errors: Data)) -> Standing {
            guard FileManager.default.fileExists(atPath: node) else { return .gone }
            guard let answer = try? diskutil(["info", "-plist", node]),
                  let info = try? PropertyListSerialization.propertyList(from: answer.output, format: nil)
                    as? [String: Any]
            else { return .unknown }
            return info["VolumeUUID"] as? String == uuid ? .attached : .gone
        }
    }

    /// The images attached now, as `hdiutil info` lists them.
    static func attachedImages() async -> [[String: Any]] {
        await attachedImages { try await onAThreadOfItsOwn("/usr/bin/hdiutil", ["info", "-plist"], input: Data()) }
    }

    /// `hdiutil` lists an image that comes or goes while it looks without its disks, and says so only on its
    /// errors, which are empty otherwise. Such a list is asked for again, a few times at most.
    static func attachedImages(
        asking hdiutil: () async throws -> (output: Data, errors: Data)
    ) async -> [[String: Any]] {
        var images: [[String: Any]] = []
        for _ in 0..<10 {
            guard let answer = try? await hdiutil(),
                  let info = try? PropertyListSerialization.propertyList(from: answer.output, format: nil)
                    as? [String: Any]
            else { break }
            images = info["images"] as? [[String: Any]] ?? []
            if answer.errors.isEmpty { break }
        }
        return images
    }

    /// At most one tool per processor.
    private static let turns = Turns(ProcessInfo.processInfo.activeProcessorCount)

    /// Runs the tool on its own thread, so no test thread waits for it.
    private static func onAThreadOfItsOwn(
        _ tool: String, _ arguments: [String], input: Data
    ) async throws -> (output: Data, errors: Data) {
        await turns.take()
        defer { turns.give() }
        return try await withCheckedThrowingContinuation { continuation in
            Thread { continuation.resume(with: Result { try streams(tool, arguments, input: input) }) }.start()
        }
    }

    /// The tool's streams are files rather than pipes, so neither can fill while the other waits to be read.
    private static func streams(
        _ tool: String, _ arguments: [String], input: Data
    ) throws -> (output: Data, errors: Data) {
        let streams = try TemporaryDirectory()
        let given = try streams.file("input", contents: input)
        let output = try streams.file("output", contents: Data())
        let errors = try streams.file("errors", contents: Data())
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.standardInput = try FileHandle(forReadingFrom: given)
        process.standardOutput = try FileHandle(forWritingTo: output)
        process.standardError = try FileHandle(forWritingTo: errors)
        try process.run()
        process.waitUntilExit()
        let answer = try Data(contentsOf: output)
        let complaints = try Data(contentsOf: errors)
        guard process.terminationStatus == 0 else {
            let said = String(decoding: answer + complaints, as: UTF8.self)
            throw Failure(
                command: ([tool] + arguments).joined(separator: " "), status: process.terminationStatus,
                said: said.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return (answer, complaints)
    }

    /// A set number of turns, waited for without holding a thread.
    private final class Turns: Sendable {
        private struct State {
            var free: Int
            var waiting: [CheckedContinuation<Void, Never>] = []
        }

        private let state: Mutex<State>

        init(_ count: Int) {
            state = Mutex(State(free: count))
        }

        func take() async {
            await withCheckedContinuation { continuation in
                let isFree = state.withLock { state in
                    guard state.free > 0 else {
                        state.waiting.append(continuation)
                        return false
                    }
                    state.free -= 1
                    return true
                }
                if isFree { continuation.resume() }
            }
        }

        func give() {
            let next = state.withLock { state -> CheckedContinuation<Void, Never>? in
                guard !state.waiting.isEmpty else {
                    state.free += 1
                    return nil
                }
                return state.waiting.removeFirst()
            }
            next?.resume()
        }
    }
}
