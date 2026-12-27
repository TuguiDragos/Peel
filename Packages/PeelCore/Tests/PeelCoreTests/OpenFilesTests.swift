import AppKit
import Darwin
import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

struct OpenFilesTests {
    @Test func aDiskImageStaysWhileTheAttachedImagesAreNotKnown() throws {
        let directory = try TemporaryDirectory()
        let image = try directory.file("Tool.dmg", bytes: 16)
        let notes = try directory.file("notes.txt", bytes: 16)
        let notKnown = OpenFiles(excluding: nil, attachedImages: nil)

        #expect(notKnown.refusal(of: image, lettingItsProgramsRun: false) == .attachedImagesNotKnown)
        #expect(notKnown.refusal(of: notes, lettingItsProgramsRun: false) == nil)
        #expect(OpenFiles(excluding: nil, attachedImages: []).refusal(of: image, lettingItsProgramsRun: false) == nil)
    }

    @Test func aQuestionCostsAboutTheSameHoweverManyFilesAreOpen() {
        func cost(of open: OpenFiles) -> Duration {
            processorTime {
                for index in 0..<200 {
                    _ = open.refusal(of: URL(filePath: "/org.example/held/\(index)"), lettingItsProgramsRun: false)
                }
            }
        }
        let few = OpenFiles(holdingOpen: (0..<1_000).map { "/org.example/open/\($0)" })
        let many = OpenFiles(holdingOpen: (0..<100_000).map { "/org.example/open/\($0)" })
        _ = cost(of: few)

        #expect(cost(of: many) / cost(of: few) < 5)
        #expect(many.holders(of: URL(filePath: "/org.example/open")) == ["Probe"])
        #expect(many.holders(of: URL(filePath: "/org.example/open/42")) == ["Probe"])
        #expect(many.holders(of: URL(filePath: "/org.example/held")).isEmpty)
    }

    @Test func seesAFileHeldOpenInsideAFolder() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("Cache/inner/store.db")
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }

        let folder = directory.url.appending(path: "Cache", directoryHint: .isDirectory)
        #expect(!OpenFiles(excluding: nil).holders(of: folder).isEmpty)
        #expect(!OpenFiles(excluding: nil).holders(of: file).isEmpty)
        #expect(OpenFiles(excluding: nil).holders(of: directory.url.appending(path: "Other")).isEmpty)
    }

    private struct TwoOpenFiles {
        let film: URL, notes: URL, disk: URL
        let question: ProcessQuestion
        private let handles: [FileHandle]

        init(in directory: borrowing TemporaryDirectory) throws {
            film = try directory.file("film.mov")
            notes = try directory.file("notes.txt")
            disk = try directory.directory("Disk")
            handles = try [film, notes].map(FileHandle.init(forReadingFrom:))
            question = ProcessQuestion(pid: getpid(), subject: .file(handles[0].fileDescriptor))
        }

        func read(waitingFor answer: DispatchSemaphore, asked: @escaping @Sendable () -> Void = {}) -> OpenFiles {
            OpenFilesTests.whileWaiting(question, for: answer, asked: asked) { OpenFiles(excluding: nil) }
        }
    }

    private static func whileWaiting<T>(
        _ question: ProcessQuestion, for answer: DispatchSemaphore, asked: @escaping @Sendable () -> Void = {},
        _ read: () -> T
    ) -> T {
        ProcessQuestion.$limit.withValue(0.2) {
            ProcessQuestion.$waits.withValue({
                guard $0 == question else { return }
                asked()
                answer.wait()
                answer.signal()
            }, operation: read)
        }
    }

    @Test func aProgramOnADiskThatDoesNotAnswerHidesNoOther() throws {
        let directory = try TemporaryDirectory()
        let disk = try directory.directory("Disk")
        let programs = try directory.runningPrograms(["Bin/silent", "Bin/tide"])
        defer { programs.forEach { $0.terminate() } }
        let answer = DispatchSemaphore(value: 0)
        defer { answer.signal() }
        let folder = PathPattern.comparablePath(of: PathPattern.canonical(directory.url.appending(path: "Bin")))

        let seen = UnansweringDisk.mounted(at: [disk]) {
            let silent = ProcessQuestion(pid: programs[0].processIdentifier, subject: .program)
            return Self.whileWaiting(silent, for: answer) { RunningProgram.running(inside: folder) }
        }

        #expect(Set(seen.keys) == [programs[1].processIdentifier])
        #expect(RunningProgram.running(inside: folder)[programs[1].processIdentifier]?.hasSuffix("/tide") == true)
    }

    @Test func aFileOnADiskThatDoesNotAnswerHoldsUpNoOther() async throws {
        let directory = try TemporaryDirectory()
        let open = try TwoOpenFiles(in: directory)
        let answer = DispatchSemaphore(value: 0)
        let asked = Mutex(0)
        let readings = UnansweringDisk.mounted(at: [open.disk]) {
            (0..<2).map { _ in open.read(waitingFor: answer) { asked.withLock { $0 += 1 } } }
        }

        for files in readings {
            #expect(files.holders(of: open.film).isEmpty)
            #expect(!files.holders(of: open.notes).isEmpty)
        }
        #expect(asked.withLock { $0 } == 1, "a question that still waits is not asked again")

        answer.signal()
        try await until("the film is seen again once its disk answers", asking: {
            !OpenFiles(excluding: nil).holders(of: open.film).isEmpty
        })
    }

    @Test(arguments: [ProcessQuestion.Subject.program, .named(on: nil)])
    func aScriptIsSeenWhileItsProgramOrItsFolderDoesNotAnswer(waiting: ProcessQuestion.Subject) throws {
        let directory = try TemporaryDirectory()
        let disk = try directory.directory("Disk")
        let script = try directory.file("home/.npm/_npx/0123abcd/node_modules/.bin/server")
        let arguments = ["-", script.path(percentEncoded: false)]
        let errors = try directory.file("errors.log")
        let node = try directory.runningProgram("bin/node", arguments: arguments, writingTo: errors)
        defer { node.terminate() }
        let answer = DispatchSemaphore(value: 0)
        defer { answer.signal() }

        let files = UnansweringDisk.mounted(at: [disk]) {
            let question = ProcessQuestion(pid: node.processIdentifier, subject: waiting)
            return Self.whileWaiting(question, for: answer) { OpenFiles(excluding: nil) }
        }

        #expect(files.holders(of: directory.url.appending(path: "home/.npm/_npx")) == ["node"])
        #expect(files.holders(of: directory.url.appending(path: "bin")) == ["node"])
    }

    /// An external disk takes seconds to wake.
    @Test func anAnswerThatTakesSecondsIsWaitedForWhileAnotherDiskIsSilent() throws {
        let directory = try TemporaryDirectory()
        let open = try TwoOpenFiles(in: directory)

        let files = UnansweringDisk.mounted(at: [open.disk]) {
            ProcessQuestion.$waits.withValue({
                if $0 == open.question { Thread.sleep(forTimeInterval: 1.5) }
            }) { OpenFiles(excluding: nil) }
        }

        #expect(!files.holders(of: open.film).isEmpty)
    }

    @Test func aLateAnswerIsWaitedForWhileEveryDiskAnswers() throws {
        let directory = try TemporaryDirectory()
        let open = try TwoOpenFiles(in: directory)
        let answer = DispatchSemaphore(value: 0)
        let asked = Mutex(0)
        // Each round asks twice, so by the third time every disk has answered once and the question still waits.
        let files = UnansweringDisk.mounted(at: [open.disk], while: {
            if asked.withLock({ $0 += 1; return $0 }) == 3 { answer.signal() }
            return false
        }) { open.read(waitingFor: answer) }

        #expect(!files.holders(of: open.film).isEmpty)
        #expect(!files.holders(of: open.notes).isEmpty)
    }

    @Test func seesASocketAProgramListensAtAndANamedPipeItHoldsOpen() throws {
        let directory = try TemporaryDirectory()
        let daemon = "Library/Caches/org.example.daemon-that-listens-at-a-path-longer-than-a-socket-address-holds"
        let socket = try directory.listeningSocket(at: "\(daemon)/control.sock")
        _ = try directory.listeningSocket(at: "Library/Caches/org.example.gone/control.sock")
        let pipe = try directory.directory("Library/Caches/org.example.feed").appending(path: "feed")
        #expect(mkfifo(pipe.path(percentEncoded: false), 0o600) == 0)
        let reading = open(pipe.path(percentEncoded: false), O_RDONLY | O_NONBLOCK)
        defer { close(reading) }

        let files = OpenFiles(excluding: nil)

        #expect(!files.holders(of: directory.url.appending(path: daemon)).isEmpty)
        #expect(!files.holders(of: pipe.deletingLastPathComponent()).isEmpty)
        #expect(files.holders(of: directory.url.appending(path: "Library/Caches/org.example.gone")).isEmpty)
        #expect(socket.descriptor >= 0 && reading >= 0)
    }

    @Test func seesASocketAProgramListensAtByANameFromItsFolder() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Library/Caches/org.example.relative")
        let perl = Process()
        perl.executableURL = URL(filePath: "/usr/bin/perl")
        perl.arguments = [
            "-MIO::Socket::UNIX", "-e",
            "my $s = IO::Socket::UNIX->new(Local => 'control.sock', Listen => 1) or die; $| = 1; print qq(ready\\n); <STDIN>",
        ]
        perl.currentDirectoryURL = folder
        let input = Pipe()
        let output = Pipe()
        perl.standardInput = input
        perl.standardOutput = output
        try perl.run()
        defer { perl.terminate() }

        #expect(try output.fileHandleForReading.read(upToCount: 6) == Data("ready\n".utf8))
        #expect(OpenFiles().holders(of: folder) == ["perl"])
    }

    @Test func aWatchOrAnOpenFolderHoldsNothing() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.file("Cache/store.db")
        let folder = file.deletingLastPathComponent()
        let watch = open(file.path(percentEncoded: false), O_EVTONLY)
        let opened = open(folder.path(percentEncoded: false), O_RDONLY)
        defer { close(watch); close(opened) }
        #expect(watch >= 0 && opened >= 0)

        let holders = OpenFiles(excluding: nil).holders(of: folder)
        #expect(holders.isEmpty, "held by \(holders)")
    }

    @Test func leavesOutItsOwnProcess() throws {
        let directory = try TemporaryDirectory()
        let handle = try FileHandle(forReadingFrom: try directory.file("Cache/store.db"))
        defer { try? handle.close() }

        #expect(OpenFiles().holders(of: directory.url.appending(path: "Cache")).isEmpty)
    }

    @Test func leavesOutACopyOfItsOwnProcess() throws {
        let directory = try TemporaryDirectory()
        let handle = try FileHandle(forReadingFrom: try directory.file("Cache/store.db"))
        defer { try? handle.close() }
        let copy = try Self.copyOfThisProcess(holdingOnly: handle.fileDescriptor)
        defer { Self.end(copy) }

        #expect(OpenFiles().holders(of: directory.url.appending(path: "Cache")).isEmpty)
    }

    @Test func anotherProcessRunningItsProgramHolds() throws {
        let directory = try TemporaryDirectory()
        let handle = try FileHandle(forReadingFrom: try directory.file("Cache/store.db"))
        defer { try? handle.close() }
        let copy = try Self.copyOfThisProcess(holdingOnly: handle.fileDescriptor, madeByACopy: true)
        defer { Self.end(copy) }

        let holders = OpenFiles().holders(of: directory.url.appending(path: "Cache"))
        #expect(holders == [OpenFiles.name(of: getpid())])
    }

    /// A program running from inside a folder holds it, as an agent an app keeps in its support folder does.
    @Test func seesAProgramRunningFromInsideAFolder() throws {
        let directory = try TemporaryDirectory()
        let process = try directory.runningProgram("Support/Agent.app/Contents/MacOS/agent")
        defer { process.terminate() }

        let folder = directory.url.appending(path: "Support", directoryHint: .isDirectory)
        #expect(OpenFiles(excluding: nil).holders(of: folder) == ["agent"])
    }

    /// Inside an app, a file another program only reads holds nothing, as Safari reads the code of an app's Safari
    /// extension: code loses nothing when it moves. A file open for writing still holds the app.
    @Test func insideAnAppOnlyAFileOpenForWritingHoldsIt() throws {
        let directory = try TemporaryDirectory()
        let code = try directory.file("Example.app/Contents/PlugIns/Open.appex/Contents/MacOS/Open")
        let state = try directory.file("Example.app/Contents/Resources/state.db")
        try directory.file("Example.app/Contents/Info.plist")
        let app = directory.url.appending(path: "Example.app", directoryHint: .isDirectory)
        let reading = try FileHandle(forReadingFrom: code)
        defer { try? reading.close() }

        #expect(OpenFiles(excluding: nil).holders(of: app).isEmpty)

        let writing = try FileHandle(forWritingTo: state)
        defer { try? writing.close() }
        #expect(!OpenFiles(excluding: nil).holders(of: app).isEmpty)
        #expect(!OpenFiles(excluding: nil).holders(of: app, lettingItsProgramsRun: true).isEmpty)
    }

    @Test func aFolderOnlyNamedLikeAnAppIsHeldByAFileOpenForReading() throws {
        let directory = try TemporaryDirectory()
        let store = try directory.file("Library/WebKit/org.example.tool.app/WebsiteData/LocalStorage/store.db")
        let reading = try FileHandle(forReadingFrom: store)
        defer { try? reading.close() }

        let folder = directory.url.appending(path: "Library/WebKit/org.example.tool.app", directoryHint: .isDirectory)
        #expect(!OpenFiles(excluding: nil).holders(of: folder).isEmpty)
    }

    /// Nothing is written into the app here: once a program inside it starts, macOS revokes a descriptor open for
    /// writing on a file in the app and may refuse a new one.
    @Test func aProgramRunningFromInsideAnAppHoldsItUnlessItsProgramsMayRun() throws {
        let directory = try TemporaryDirectory()
        let process = try directory.runningProgram("Example.app/Contents/Resources/daemon")
        defer { process.terminate() }
        let app = directory.url.appending(path: "Example.app", directoryHint: .isDirectory)

        #expect(OpenFiles(excluding: nil).holders(of: app) == ["daemon"])
        #expect(OpenFiles(excluding: nil).holders(of: app, lettingItsProgramsRun: true).isEmpty)
    }

    /// A process of another account, root's included, can't be asked its name, but the program it runs says it.
    @Test func namesAProcessOfAnotherAccountByItsProgram() {
        #expect(OpenFiles.name(of: 1) == "launchd")
    }

    @Test func namesAProcessByItsWholeProgramName() throws {
        let directory = try TemporaryDirectory()
        let name = "org.example.agent.with.a.long.program.name"
        let process = try directory.runningProgram("Example.app/Contents/MacOS/\(name)")
        defer { process.terminate() }

        #expect(OpenFiles.name(of: process.processIdentifier) == name)
    }

    /// An app extension runs on its app's behalf and macOS ends it once the app goes, so it holds nothing.
    @Test func anAppExtensionRunningFromInsideAnAppHoldsNothing() throws {
        let directory = try TemporaryDirectory()
        let process = try directory.runningProgram("Example.app/Contents/PlugIns/Share.appex/Contents/MacOS/share")
        defer { process.terminate() }

        #expect(OpenFiles(excluding: nil).holders(of: directory.url.appending(path: "Example.app")).isEmpty)
    }

    @Test func namesMacOSWhenOnlyItsOwnProgramsHoldAnItem() throws {
        let directory = try TemporaryDirectory()
        let digest = try directory.file("Cache/digest.txt")
        let md5 = try Self.macOSProgram(writingTo: digest)
        defer { md5.terminate() }

        let refusal = OpenFiles().refusal(of: digest.deletingLastPathComponent(), lettingItsProgramsRun: false)
        #expect(refusal == .inUseByMacOS(by: ["md5"]))
    }

    @Test func leavesMacOSOutWhileAProgramThatCanQuitHoldsTheItemToo() throws {
        let directory = try TemporaryDirectory()
        let digest = try directory.file("Support/digest.txt")
        let md5 = try Self.macOSProgram(writingTo: digest)
        defer { md5.terminate() }
        let agent = try directory.runningProgram("Support/agent")
        defer { agent.terminate() }

        let refusal = OpenFiles().refusal(of: digest.deletingLastPathComponent(), lettingItsProgramsRun: false)
        #expect(refusal == .heldOpen(by: ["agent"]))
    }

    @Test func tellsAnotherUserOfThisMacFromTheSystem() {
        #expect(OpenFiles.owner(ofAccount: 0) == .system)
        #expect(OpenFiles.owner(ofAccount: 89) == .system)
        #expect(OpenFiles.owner(ofAccount: uid_t(bitPattern: -2)) == .system)
        #expect(OpenFiles.owner(ofAccount: nil) == .system)
        #expect(OpenFiles.owner(ofAccount: 502) == .anotherUser)
        #expect(OpenFiles.uid(of: 1) == 0)
        #expect(OpenFiles.uid(of: getpid()) == getuid())
    }

    @Test func anAppOpenInAnotherUsersAccountIsQuitThereNotInBackgroundItems() {
        let open = OpenFiles.Holder(process: "Spotify", owner: .anotherUser, isMacOSsOwn: false)
        let daemon = OpenFiles.Holder(process: "updater", owner: .system, isMacOSsOwn: false)
        let mine = OpenFiles.Holder(process: "agent", owner: .thisAccount, isMacOSsOwn: false)

        #expect(OpenFiles.refusal(heldBy: [open, daemon]) == .openForAnotherUser(by: ["Spotify"]))
        #expect(OpenFiles.refusal(heldBy: [daemon]) == .heldByAnotherAccount(by: ["updater"]))
        #expect(OpenFiles.refusal(heldBy: [mine]) == .heldOpen(by: ["agent"]))
        #expect(OpenFiles.refusal(heldBy: []) == nil)
    }

    @Test func onlyAJobIsSaidToStopInBackgroundItems() {
        let program = OpenFiles.Holder(process: "node", owner: .thisAccount, isMacOSsOwn: false)
        let job = OpenFiles.Holder(process: "agent", owner: .thisAccount, isMacOSsOwn: false, isAJob: true)

        #expect(OpenFiles.refusal(heldBy: [program]) == .heldOpen(by: ["node"]))
        #expect(OpenFiles.refusal(heldBy: [job]) == .heldOpenByAJob(by: ["agent"]))
        #expect(OpenFiles.refusal(heldBy: [program, job]) == .heldOpenByAJob(by: ["agent", "node"]))
    }

    /// Control Center and Finder run on every Mac: one with no icon in the Dock, the other with one.
    @Test func namesAnAppAsFinderDoesAndSendsOneWithNoDockIconToActivityMonitor() throws {
        let controlCenter = try #require(
            NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first
        )
        let finder = try #require(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first)
        let folder = URL(filePath: "/org.example/held")
        let held = { (pid: pid_t) in
            OpenFiles(holdingOpen: ["/org.example/held/file"], by: pid).refusal(of: folder, lettingItsProgramsRun: false)
        }

        #expect(held(controlCenter.processIdentifier)
            == .heldOpenWithoutADockIcon(by: [try #require(controlCenter.localizedName)]))
        #expect(held(finder.processIdentifier)
            == .heldOpen(by: [AppInspector.displayName(of: try #require(finder.bundleURL))]))
        #expect(held(1) == .heldOpen(by: ["Probe"]))
    }

    @Test func anAppInTheDockIsNamedByItsBundleAndOneWithNoIconByTheNameItGivesItself() throws {
        let directory = try TemporaryDirectory()
        let info: [String: Any] = [
            "CFBundleIdentifier": "org.example.visualeditor", "CFBundleName": "Editor", "CFBundlePackageType": "APPL",
        ]
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        let app = try directory.file("Visual Editor.app/Contents/Info.plist", contents: plist)
            .deletingLastPathComponent().deletingLastPathComponent()

        #expect(OpenFiles.name(ofAppAt: app, calledByItself: "Editor", hasNoDockIcon: false) == "Visual Editor")
        #expect(OpenFiles.name(ofAppAt: app, calledByItself: "Editor", hasNoDockIcon: true) == "Editor")
        #expect(OpenFiles.name(ofAppAt: nil, calledByItself: "editord", hasNoDockIcon: false) == "editord")
        #expect(OpenFiles.name(ofAppAt: nil, calledByItself: nil, hasNoDockIcon: false) == nil)
    }

    @Test func whatEndsWithAnAppThatHoldsTheItemTooIsNotNamed() {
        let tide = "/Applications/Tide.app"
        func holder(_ process: String, app: String? = nil, isAJob: Bool = false) -> OpenFiles.Holder {
            OpenFiles.Holder(
                process: process, owner: .thisAccount, isMacOSsOwn: false, isAJob: isAJob,
                hasNoDockIcon: app != nil && app != tide, app: app, outermostApp: tide
            )
        }
        let app = holder("Tide", app: tide)
        let launcher = holder("Tide Launcher", app: tide + "/Contents/Library/LoginItems/Tide Launcher.app")
        let crashHandler = holder("crash_handler")
        let agent = holder("agent", isAJob: true)
        let server = OpenFiles.Holder(process: "node", owner: .thisAccount, isMacOSsOwn: false)

        #expect(OpenFiles.refusal(heldBy: [app, launcher, crashHandler]) == .heldOpen(by: ["Tide"]))
        #expect(OpenFiles.refusal(heldBy: [launcher, crashHandler]) == .heldOpenWithoutADockIcon(by: ["Tide Launcher"]))
        #expect(OpenFiles.refusal(heldBy: [app, crashHandler, server]) == .heldOpen(by: ["Tide", "node"]))
        #expect(OpenFiles.refusal(heldBy: [app, agent]) == .heldOpenByAJob(by: ["Tide", "agent"]))
        #expect(OpenFiles.refusal(heldBy: [crashHandler]) == .heldOpen(by: ["crash_handler"]))
    }

    @Test func onlyAppsWithNoDockIconAreSentToActivityMonitor() {
        let program = OpenFiles.Holder(process: "node", owner: .thisAccount, isMacOSsOwn: false)
        let hidden = OpenFiles.Holder(process: "jetbrainsd", owner: .thisAccount, isMacOSsOwn: false, hasNoDockIcon: true)
        let job = OpenFiles.Holder(
            process: "agent", owner: .thisAccount, isMacOSsOwn: false, isAJob: true, hasNoDockIcon: true
        )

        #expect(OpenFiles.refusal(heldBy: [hidden]) == .heldOpenWithoutADockIcon(by: ["jetbrainsd"]))
        #expect(OpenFiles.refusal(heldBy: [hidden, program]) == .heldOpen(by: ["jetbrainsd", "node"]))
        #expect(OpenFiles.refusal(heldBy: [hidden, job]) == .heldOpenByAJob(by: ["agent", "jetbrainsd"]))
    }

    @Test func aBuildToolsDaemonIsNamedByItsToolWithTheCommandThatStopsIt() throws {
        let directory = try TemporaryDirectory()
        let log = try directory.file("home/.gradle/daemon/9.2/daemon-1.out.log")
        let main = "org.gradle.launcher.daemon.bootstrap.GradleDaemon"
        let daemon = try directory.runningProgram("jdk/bin/java", arguments: ["-", main, "9.2"], writingTo: log)
        defer { daemon.terminate() }

        let refusal = OpenFiles().refusal(of: log.deletingLastPathComponent(), lettingItsProgramsRun: false)

        #expect(OpenFiles.start(of: daemon.processIdentifier)?.arguments.suffix(3) == ["-", main, "9.2"])
        #expect(refusal == .heldByABuildTool(by: ["Gradle"]))
    }

    @Test func anInputSourceInUseIsRemovedInSystemSettings() throws {
        let directory = try TemporaryDirectory()
        let programs = try directory.runningPrograms([
            "home/Library/Input Methods/Example.app/Contents/MacOS/example",
            "home/Library/Application Support/Example.app/Contents/MacOS/example",
        ])
        defer { programs.forEach { $0.terminate() } }
        let files = OpenFiles()

        let inputSource = directory.url.appending(path: "home/Library/Input Methods/Example.app")
        let elsewhere = directory.url.appending(path: "home/Library/Application Support/Example.app")
        #expect(files.refusal(of: inputSource, lettingItsProgramsRun: false) == .inUseAsAnInputSource)
        #expect(files.refusal(of: elsewhere, lettingItsProgramsRun: false) == .heldOpen(by: ["example"]))
    }

    @Test func anInputMethodOnlyItsJobsKeepSaysTheJob() throws {
        let directory = try TemporaryDirectory()
        let inputMethod = "home/Library/Input Methods/Kana.app"
        let programs = try directory.runningPrograms([
            "\(inputMethod)/Contents/MacOS/Kana",
            "\(inputMethod)/Contents/Resources/Converter.app/Contents/MacOS/Converter",
        ])
        defer { programs.forEach { $0.terminate() } }
        let url = directory.url.appending(path: inputMethod)
        let job = programs[1].processIdentifier
        let refusal = { OpenFiles(jobs: [job]).refusal(of: url, lettingItsProgramsRun: false) }

        #expect(refusal() == .inUseAsAnInputSource)
        programs[0].terminate()
        programs[0].waitUntilExit()
        #expect(refusal() == .heldOpenByAJob(by: ["Converter"]))
    }

    @Test func aScriptAProgramRunsHoldsTheFolderItRunsFrom() throws {
        let directory = try TemporaryDirectory()
        let script = try directory.file("home/.npm/_npx/0123abcd/node_modules/.bin/server")
        let errors = try directory.file("errors.log")
        let arguments = ["-", script.path(percentEncoded: false)]
        let node = try directory.runningProgram("bin/node", arguments: arguments, writingTo: errors)
        defer { node.terminate() }
        let viewer = try directory.runningProgram("bin/viewer", arguments: arguments, writingTo: errors)
        defer { viewer.terminate() }

        let refusal = OpenFiles().refusal(of: directory.url.appending(path: "home/.npm/_npx"), lettingItsProgramsRun: false)

        #expect(refusal == .heldOpen(by: ["node"]))
    }

    @Test func aPythonHoldsItsScriptAndTheEnvironmentItRunsFrom() throws {
        let directory = try TemporaryDirectory()
        let script = Data("import sys\nprint('ready', flush=True)\nsys.stdin.read()\n".utf8)
        try directory.file("Code/web/server.py", contents: script)
        try directory.file("Code/other/server.py", contents: script)
        let project = directory.url.appending(path: "Code/web", directoryHint: .isDirectory)
        for folder in ["Code/web/.venv", "Code/other/.venv"] {
            let environment = directory.url.appending(path: folder).path(percentEncoded: false)
            let arguments = ["-I", "-m", "venv", "--without-pip", environment]
            try Process.run(URL(filePath: "/usr/bin/python3"), arguments: arguments).waitUntilExit()
        }

        let files = try whileRunning(project.appending(path: ".venv/bin/python3"), ["-I", "-B", "server.py"], in: project) {
            OpenFiles()
        }

        #expect(files.holders(of: project.appending(path: "server.py")) == ["Python"])
        #expect(files.holders(of: project.appending(path: ".venv")) == ["Python"])
        #expect(files.holders(of: directory.url.appending(path: "Code/other")).isEmpty)
    }

    @Test func aProgramStartedThroughALinkHoldsTheLink() throws {
        let directory = try TemporaryDirectory()
        let bin = try directory.directory("Code/api/env/bin")
        let link = bin.appending(path: "perl")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(filePath: "/usr/bin/perl"))
        let program = ["-e", "$| = 1; print qq(ready\n); <STDIN>;"]
        let environment = directory.url.appending(path: "Code/api/env")

        let named = try whileRunning(link, program, in: directory.url) { OpenFiles().holders(of: environment) }
        let relative = try whileRunning(
            URL(filePath: "/bin/zsh"), ["-fc", "exec bin/perl \"$@\"", "zsh"] + program, in: environment
        ) { OpenFiles().holders(of: environment) }

        #expect(named == ["perl"] && relative == ["perl"])
    }

    private func whileRunning<Answer>(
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

    @Test func aScriptNamedFromTheFolderItsProgramWorksInHoldsIt() throws {
        let directory = try TemporaryDirectory()
        let script = Data("$| = 1; print qq(ready\\n); <STDIN>;\n".utf8)
        let project = try directory.directory("Code/web")
        let other = try directory.directory("Elsewhere")
        try directory.directory("Code/web/bin")
        for file in ["Code/web/server.pl", "Code/web/bin/serve.pl", "Elsewhere/server.pl"] {
            try script.write(to: directory.url.appending(path: file))
        }
        func holders(running script: String, from folder: URL, of item: URL) throws -> [String] {
            try whileRunning(URL(filePath: "/usr/bin/perl"), [script], in: folder) { OpenFiles().holders(of: item) }
        }

        #expect(try holders(running: "server.pl", from: project, of: project) == ["perl"])
        #expect(try holders(running: "./bin/serve.pl", from: project, of: project.appending(path: "bin")) == ["perl"])
        let bin = project.appending(path: "bin", directoryHint: .isDirectory)
        #expect(try holders(running: "../server.pl", from: bin, of: project.appending(path: "server.pl")) == ["perl"])
        #expect(try holders(running: "server.pl", from: other, of: project).isEmpty)
    }

    @Test func knowsEachBuildToolsDaemonByHowTheToolStartsIt() {
        let gradle = ["/jdk/bin/java", "-Xmx512m", "-cp", "/x/gradle-launcher-9.2.jar",
                      "org.gradle.launcher.daemon.bootstrap.GradleDaemon", "9.2"]
        let kotlin = ["/jdk/bin/java", "-cp", "/x/kotlin-compiler-embeddable.jar",
                      "org.jetbrains.kotlin.daemon.KotlinCompileDaemon", "--daemon-runFilesPath=/x"]
        let bazel = ["bazel(project)", "-Xverify:none", "-jar", "/x/install/0123/A-server.jar", "--output_base=/x"]
        let mvnd = ["/jdk/bin/java", "-Dmvnd.id=5a2c", "org.codehaus.plexus.classworlds.launcher.Launcher"]
        let maven = ["/jdk/bin/java", "org.codehaus.plexus.classworlds.launcher.Launcher", "install"]

        #expect(BuildDaemon.running(with: gradle) == .gradle)
        #expect(BuildDaemon.running(with: kotlin) == .kotlin)
        #expect(BuildDaemon.running(with: bazel) == .bazel)
        #expect(BuildDaemon.running(with: mvnd) == .mavenDaemon)
        #expect(BuildDaemon.running(with: maven) == nil)
        #expect(BuildDaemon.allCases.map(\.stop) == ["gradle --stop", "gradle --stop", "bazel shutdown", "mvnd --stop"])
    }

    @Test func knowsMacOSsOwnProgramsByWhereTheyRun() {
        let macOSs = [
            "/usr/libexec/appleaccountd", "/usr/sbin/cfprefsd", "/sbin/launchd",
            "/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/Metadata.framework/Versions/A/Support/mdworker_shared",
            "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock",
            "/System/Volumes/Preboot/Cryptexes/App/usr/libexec/webpushd",
            "/System/iOSSupport/System/Library/PrivateFrameworks/HomeEnergyDaemon.framework/Support/homeenergyd",
            "/Library/Apple/System/Library/CoreServices/XProtect.app/Contents/XPCServices/XProtectPluginService.xpc/Contents/MacOS/XProtectPluginService",
        ]
        let thePersons = [
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
            "/System/Cryptexes/App/System/Applications/Safari.app/Contents/MacOS/Safari",
            "/System/Applications/Utilities/Console.app/Contents/MacOS/Console",
            "/System/Library/CoreServices/Applications/Archive Utility.app/Contents/MacOS/Archive Utility",
            "/System/Volumes/Data/Applications/Example.app/Contents/MacOS/Example",
            "/usr/bin/tail", "/bin/zsh", "/usr/local/bin/node", "/Applications/Example.app/Contents/MacOS/Example",
        ]

        #expect(macOSs.filter { !OpenFiles.isMacOSsOwn($0) } == [])
        #expect(thePersons.filter(OpenFiles.isMacOSsOwn) == [])
    }

    /// `md5`, run from where macOS keeps it, holding `file` open for writing as its output. It reads its input, so it
    /// runs until the test ends it or the suite ends, whatever disks other tests attach meanwhile.
    private static func macOSProgram(writingTo file: URL) throws -> Process {
        let process = Process()
        process.executableURL = URL(filePath: "/sbin/md5")
        process.standardInput = Pipe()
        let output = try FileHandle(forWritingTo: file)
        defer { try? output.close() }
        process.standardOutput = output
        try process.run()
        return process
    }

    /// A copy of this process holding only `descriptor`, made by another copy when `madeByACopy`. A copy calls only C:
    /// another thread may have held a lock of Swift's runtime, and returning into the test would run its cleanup.
    private static func copyOfThisProcess(
        holdingOnly descriptor: Int32,
        madeByACopy: Bool = false
    ) throws -> (copy: pid_t, started: pid_t) {
        // Swift marks `fork` unavailable, so it is found by name, with `RTLD_DEFAULT` (-2 in `dlfcn.h`).
        let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "fork")
        let fork = unsafeBitCast(symbol, to: (@convention(c) () -> pid_t).self)
        var ends: [Int32] = [-1, -1]
        try #require(pipe(&ends) == 0)
        let (reading, writing) = (ends[0], ends[1])
        let limit = getdtablesize()
        let size = MemoryLayout<pid_t>.size
        let started = fork()
        if started == 0 {
            var other: Int32 = 0
            while other < limit {
                if other != writing, other != descriptor { close(other) }
                other += 1
            }
            var holds = true
            if madeByACopy { holds = fork() == 0 }
            if !holds { close(descriptor) }
            alarm(300)
            var copy = getpid()
            if holds { write(writing, &copy, size) }
            while true { pause() }
        }
        close(writing)
        var copy: pid_t = 0
        let got = started > 0 ? read(reading, &copy, size) : 0
        close(reading)
        if got != size || copy <= 0 { end((copy, started)) }
        try #require(got == size && copy > 0)
        return (copy, started)
    }

    /// Ends the copies, signaling only a process: `kill` reads 0 as this process's group and -1 as every process.
    private static func end(_ copy: (copy: pid_t, started: pid_t)) {
        for process in [copy.copy, copy.started] where process > 0 {
            kill(process, SIGKILL)
        }
        if copy.started > 0 { waitpid(copy.started, nil, 0) }
    }
}
