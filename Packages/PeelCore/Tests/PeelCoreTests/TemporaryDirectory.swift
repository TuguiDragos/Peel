import Foundation
import Testing

struct TemporaryDirectory: ~Copyable {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "PeelCoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// Writes a Finder alias at `alias` that leads to `target`. Making the alias of something named as an app registers
    /// it with Launch Services, so it is made while the target has another name, which the alias follows back.
    func finderAlias(to target: URL, at alias: URL) throws {
        let aside = target.deletingLastPathComponent().appending(path: target.lastPathComponent + "-aside")
        try FileManager.default.moveItem(at: target, to: aside)
        defer { try? FileManager.default.moveItem(at: aside, to: target) }
        try URL.writeBookmarkData(try aside.bookmarkData(options: .suitableForBookmarkFile), to: alias)
    }

    @discardableResult
    func file(_ path: String, bytes: Int = 16) throws -> URL {
        let fileURL = url.appending(path: path)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(count: bytes).write(to: fileURL)
        return fileURL
    }

    @discardableResult
    func file(_ path: String, contents: Data) throws -> URL {
        let fileURL = url.appending(path: path)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try contents.write(to: fileURL)
        return fileURL
    }

    /// Random bytes already on the disk: a file still in memory takes no blocks yet.
    func savedFile(_ path: String, bytes: Int) throws -> URL {
        let fileURL = try file(path, contents: Data((0..<bytes).map { _ in UInt8.random(in: 0...255) }))
        let handle = try FileHandle(forWritingTo: fileURL)
        try handle.synchronize()
        try handle.close()
        return fileURL
    }

    /// Clones a file, or a folder with everything inside it, as Finder and `clonefile(2)` do on APFS.
    func clone(_ original: URL, to copy: URL) throws {
        try #require(clonefile(original.path(percentEncoded: false), copy.path(percentEncoded: false), 0) == 0)
    }

    @discardableResult
    func directory(_ path: String) throws -> URL {
        let directoryURL = url.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        return directoryURL
    }

    @discardableResult
    func rcloneKnows(_ path: String, hasToUpload: Bool) throws -> URL {
        let lines = [
            "{", "\t\"ModTime\": \"2026-12-24T10:00:00.123456789+01:00\",",
            "\t\"ATime\": \"2026-12-24T10:00:01.123456789+01:00\",", "\t\"Size\": 4096,", "\t\"Rs\": [", "\t\t{",
            "\t\t\t\"Pos\": 0,", "\t\t\t\"Size\": 4096", "\t\t}", "\t],",
            "\t\"Fingerprint\": \"4096,2026-12-24 09:00:00 +0000 UTC\",", "\t\"Dirty\": \(hasToUpload)", "}", "",
        ]
        return try file(path, contents: Data(lines.joined(separator: "\n").utf8))
    }

    /// Writes 240 KB of text at `path`, compressed into its resource fork by `ditto`, as macOS compresses a file.
    @discardableResult
    func compressedTextFile(_ path: String) throws -> URL {
        let fileURL = url.appending(path: path)
        let source = fileURL.deletingLastPathComponent().appending(path: ".source-\(fileURL.lastPathComponent)")
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(String(repeating: "hello world ", count: 20_000).utf8).write(to: source)
        try compressedCopy(of: source, to: fileURL)
        try FileManager.default.removeItem(at: source)
        var info = stat()
        guard lstat(fileURL.path(percentEncoded: false), &info) == 0, info.st_flags & UInt32(UF_COMPRESSED) != 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: fileURL.path])
        }
        return fileURL
    }

    /// Copies `source`, a file or a folder, to `destination` compressed by `ditto`, as macOS compresses a file.
    func compressedCopy(of source: URL, to destination: URL) throws {
        // A ditto that can clone does so on the same volume, and a clone is never compressed, so it is told not to.
        let noClone = Self.dittoKnowsNoClone ? ["--noclone"] : []
        let ditto = try Process.run(
            URL(filePath: "/usr/bin/ditto"),
            arguments: noClone + ["--hfsCompression", source.path, destination.path]
        )
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: destination.path])
        }
    }

    private static let dittoKnowsNoClone: Bool = {
        let output = Pipe()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-h"]
        process.standardOutput = output
        process.standardError = output
        guard (try? process.run()) != nil else { return false }
        let help = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: help, as: UTF8.self).contains("--noclone")
    }()

    /// A UNIX socket this process listens at `path`, as a daemon does, closed when the value goes. Its address is
    /// longer than `sockaddr_un` holds, as the kernel allows up to 255 bytes, since this folder is deep.
    func listeningSocket(at path: String) throws -> ListeningSocket {
        let file = url.appending(path: path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let name = Array(file.path(percentEncoded: false).utf8)
        let length = 2 + name.count + 1
        guard length <= 255 else { throw CocoaError(.fileWriteInvalidFileName) }
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        var address = [UInt8](repeating: 0, count: length)
        address[0] = UInt8(length)
        address[1] = UInt8(AF_UNIX)
        address.replaceSubrange(2..<(2 + name.count), with: name)
        let bound = address.withUnsafeBytes { raw in
            bind(socket, raw.baseAddress!.assumingMemoryBound(to: sockaddr.self), socklen_t(length))
        }
        guard socket >= 0, bound == 0, listen(socket, 1) == 0 else {
            close(socket)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: file.path])
        }
        return ListeningSocket(descriptor: socket)
    }

    /// macOS kills a copy of one of its own programs started from anywhere else (a launch constraint), so the copy of
    /// `cat` is signed ad hoc first. It runs until the test ends it, or until the suite ends and its input closes.
    func runningProgram(_ path: String) throws -> Process {
        try runningPrograms([path])[0]
    }

    /// `runningProgram(_:)` started with `arguments`, its standard error going to `errors`, which it holds open while
    /// it runs. With `-` first, `cat` reads its input and never reaches the files named after it.
    func runningProgram(_ path: String, arguments: [String], writingTo errors: URL) throws -> Process {
        let program = try signedCopyOfCat(at: path)
        let handle = try FileHandle(forWritingTo: errors)
        defer { try? handle.close() }
        return try Self.echoed([Self.start(program, arguments: arguments, errors: handle)])[0]
    }

    /// Every copy is made before any starts: once a program inside an app starts, macOS may refuse to write into it.
    /// Each is returned once it has echoed a line, so macOS has let it run: until then Gatekeeper reads it where it
    /// started, and ends it if the test has moved it.
    func runningPrograms(_ paths: [String]) throws -> [Process] {
        var programs: [URL] = []
        for path in paths {
            programs.append(try signedCopyOfCat(at: path))
        }
        return try Self.echoed(programs.map { try Self.start($0) })
    }

    private static let line = Data("running\n".utf8)

    private func signedCopyOfCat(at path: String) throws -> URL {
        let program = url.appending(path: path)
        try FileManager.default.createDirectory(
            at: program.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try FileManager.default.copyItem(at: URL(filePath: "/bin/cat"), to: program)
        let signing = try Process.run(
            URL(filePath: "/usr/bin/codesign"),
            arguments: ["--force", "--sign", "-", program.path(percentEncoded: false)]
        )
        signing.waitUntilExit()
        guard signing.terminationStatus == 0 else {
            throw CocoaError(.executableLoad, userInfo: [NSFilePathErrorKey: program.path])
        }
        return program
    }

    private static func start(
        _ program: URL, arguments: [String] = [], errors: FileHandle? = nil
    ) throws -> (process: Process, echo: FileHandle) {
        let input = Pipe()
        let output = Pipe()
        try input.fileHandleForWriting.write(contentsOf: line)
        let process = Process()
        process.executableURL = program
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        if let errors { process.standardError = errors }
        try process.run()
        return (process, output.fileHandleForReading)
    }

    private static func echoed(_ started: [(process: Process, echo: FileHandle)]) throws -> [Process] {
        for (process, echo) in started {
            guard try echo.read(upToCount: line.count) == line else {
                throw CocoaError(.executableLoad, userInfo: [NSFilePathErrorKey: process.executableURL?.path ?? ""])
            }
        }
        return started.map(\.process)
    }

    func setPermissions(_ permissions: Int, of path: String) throws {
        try setPermissions(permissions, of: url.appending(path: path))
    }

    func setPermissions(_ permissions: Int, of item: URL) throws {
        if geteuid() == 0, permissions & 0o600 != 0o600 {
            Issue.record("this test takes permissions away, which root ignores, so it needs .permissionsHold")
        }
        let path = item.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
    }
}

func setAttribute(_ name: String, _ value: Data, on url: URL) throws {
    let status = value.withUnsafeBytes {
        setxattr(url.path(percentEncoded: false), name, $0.baseAddress, value.count, 0, XATTR_NOFOLLOW)
    }
    try #require(status == 0)
}

/// The answer while `program` runs with `arguments` in `folder`, once it has printed `ready`.
func whileRunning<Answer>(
    _ program: URL, _ arguments: [String], in folder: URL, answer: () throws -> Answer
) throws -> Answer {
    let process = Process()
    process.executableURL = program
    process.arguments = arguments
    process.currentDirectoryURL = folder
    let input = Pipe()
    let output = Pipe()
    process.standardInput = input
    process.standardOutput = output
    try process.run()
    defer { process.terminate() }
    #expect(try output.fileHandleForReading.read(upToCount: 6) == Data("ready\n".utf8))
    return try answer()
}

/// Writes a rule that denies this account the right to delete `url`, and what is in it when it is a folder (`chmod +a`,
/// `man chmod`), or takes the rules off.
func denyDeletion(_ isDenied: Bool, of url: URL) throws {
    let rule = "\(NSUserName()) deny delete" + (url.hasDirectoryPath ? ",delete_child" : "")
    let process = Process()
    process.executableURL = URL(filePath: "/bin/chmod")
    process.arguments = (isDenied ? ["+a", rule] : ["-N"]) + [url.path(percentEncoded: false)]
    try process.run()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
}

func quarantineEvents(at url: URL, _ inserting: [String]) throws {
    let create = "CREATE TABLE LSQuarantineEvent (LSQuarantineEventIdentifier TEXT PRIMARY KEY NOT NULL, LSQuarantineTimeStamp REAL, LSQuarantineAgentBundleIdentifier TEXT, LSQuarantineAgentName TEXT, LSQuarantineDataURLString TEXT, LSQuarantineSenderName TEXT, LSQuarantineSenderAddress TEXT, LSQuarantineTypeNumber INTEGER, LSQuarantineOriginTitle TEXT, LSQuarantineOriginURLString TEXT, LSQuarantineOriginAlias BLOB)"
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/sqlite3")
    process.arguments = [url.path(percentEncoded: false), ([create] + inserting).joined(separator: ";") + ";"]
    try process.run()
    process.waitUntilExit()
    try #require(process.terminationStatus == 0)
}

struct ListeningSocket: ~Copyable {
    let descriptor: Int32

    deinit {
        close(descriptor)
    }
}
