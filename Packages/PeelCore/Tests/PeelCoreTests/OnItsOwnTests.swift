import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

/// A program the account can rewrite runs as its own responsible process, or it doesn't run at all.
struct OnItsOwnTests {
    private typealias Ending = Result<Subprocess.Output, Subprocess.Failure>

    private let environment = ["PATH": "/usr/bin:/bin"]

    /// Waits until `happened` while the run goes on, and answers how the run ended when it ends first: what a
    /// program has not done by then never comes.
    private func wait(until happened: () -> Bool, unless ended: () -> Ending?) async throws -> Ending? {
        var ending: Ending?
        try await until("the program does what the test waits for, or ends", pause: .milliseconds(20)) {
            ending = ended()
            return happened() || ending != nil
        }
        return happened() ? nil : ending
    }

    @Test func readsBothStreamsAndTheStatus() async throws {
        let output = try await Subprocess.runOnItsOwn(
            "/bin/sh", ["-c", "echo out; echo err >&2; exit 3"], environment: environment, timeout: 30
        ).get()

        #expect(output.status == 3)
        #expect(output.text == "out\n")
        #expect(output.errorText == "err\n")
    }

    @Test func aProgramsErrorsCanBeReadInTheOrderItWroteThemAndFollowedAsTheyCome() async throws {
        let seen = Mutex("")
        let output = try await Subprocess.runOnItsOwn(
            "/bin/sh", ["-c", "echo first; echo second >&2; echo third"], environment: environment, timeout: nil,
            errorsIntoOutput: true
        ) { data in
            seen.withLock { $0 += String(decoding: data, as: UTF8.self) }
        }.get()

        #expect(output.text == "first\nsecond\nthird\n")
        #expect(output.standardError.isEmpty)
        #expect(seen.withLock { $0 } == output.text)
    }

    @Test func theProgramAnswersForItselfWhileOneStartedPlainlyAnswersToWhoeverStartedIt() throws {
        let system = try #require(Subprocess.Responsibility.system)
        let held = try Subprocess.Held.start("/bin/cat", [], environment: environment, asking: system).get()
        defer {
            kill(held.pid, SIGKILL)
            waitpid(held.pid, nil, 0)
            close(held.output)
            if let errors = held.errors { close(errors) }
        }
        let plain = Process()
        plain.executableURL = URL(filePath: "/bin/cat")
        plain.standardInput = Pipe()
        try plain.run()
        defer { plain.terminate() }

        #expect(system.responsible(held.pid) == held.pid)
        #expect(system.responsible(plain.processIdentifier) != plain.processIdentifier)
        var state = proc_bsdinfo()
        try #require(proc_pidinfo(held.pid, PROC_PIDTBSDINFO, 0, &state, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0)
        #expect(state.pbi_status == SSTOP, "the program runs before macOS was asked who answers for it")
    }

    @Test func nothingRunsThatMacOSDidNotStartApartFromPeel() async throws {
        let system = try #require(Subprocess.Responsibility.system)
        let directory = try TemporaryDirectory()
        let unmarked = Subprocess.Responsibility(disclaim: { _ in 0 }, responsible: system.responsible)
        let refused = Subprocess.Responsibility(disclaim: { _ in EINVAL }, responsible: system.responsible)

        for (name, asking) in [("unmarked", unmarked), ("refused", refused), ("not offered", nil)] {
            let mark = directory.url.appending(path: name)
            let result = await Subprocess.runOnItsOwn(
                "/usr/bin/touch", [mark.path(percentEncoded: false)], environment: environment, timeout: 30,
                asking: asking
            )

            #expect(result == .failure(.couldNotStart(Subprocess.notOnItsOwn)), "\(name)")
            #expect(mark.isMissing, "\(name): the program ran")
        }
    }

    @Test func aProgramThatIsNotThereFailsAsAValue() async {
        let result = await Subprocess.runOnItsOwn("/no/such/tool", [], environment: environment, timeout: 30)

        guard case .failure(.couldNotStart) = result else {
            Issue.record("a missing program gave \(result)")
            return
        }
    }

    @Test func givesTheProgramOnlyTheEnvironmentItIsHanded() async throws {
        let handed = ["PATH": "/usr/bin:/bin", "PEEL_TEST_NAME": "a value with spaces"]

        let output = try await Subprocess.runOnItsOwn("/usr/bin/env", [], environment: handed, timeout: 30).get()

        #expect(output.text.split(separator: "\n").sorted() == ["PATH=/usr/bin:/bin", "PEEL_TEST_NAME=a value with spaces"])
    }

    @Test func handsDownNoOpenFileOfWhoeverStartsIt() async throws {
        let file = open("/dev/null", O_RDONLY)
        let kept = fcntl(file, F_DUPFD, 200)
        defer {
            close(file)
            close(kept)
        }
        try #require(kept >= 200)

        let output = try await Subprocess.runOnItsOwn(
            "/bin/sh", ["-c", "echo /dev/fd/*"], environment: environment, timeout: 30
        ).get()

        #expect(output.text.contains("/dev/fd/1"))
        #expect(!output.text.split(separator: " ").contains("/dev/fd/\(kept)"))
    }

    @Test func aProgramThatRunsPastItsTimeIsStoppedEvenWhenItIgnoresBeingAsked() async {
        let script = "trap '' TERM; while :; do sleep 1; done"

        let result = await Subprocess.runOnItsOwn("/bin/sh", ["-c", script], environment: environment, timeout: 0.2)

        #expect(result == .failure(.timedOut))
    }

    @Test func aProgramThatStopsWhatItStartedOnlyWhenInterruptedTakesItAlong() async throws {
        let child = Mutex<pid_t?>(nil)
        let (started, said) = AsyncStream.makeStream(of: Void.self)
        let run = Task {
            let result = await Subprocess.runOnItsOwn(
                "/bin/sh", ["-c", SubprocessTests.stopsItsChildOnlyWhenInterrupted], environment: environment,
                timeout: nil, interruptsFirst: true
            ) { data in
                let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
                guard let pid = lines.lazy.compactMap({ pid_t($0) }).first else { return }
                child.withLock { $0 = $0 ?? pid }
                said.yield()
            }
            said.finish()
            return result
        }
        for await _ in started { break }
        run.cancel()

        let ending = await run.value
        #expect(ending == .failure(.canceled))
        let pid = try #require(child.withLock { $0 })
        let isGone = kill(pid, 0) == -1 && errno == ESRCH
        if !isGone { kill(pid, SIGKILL) }
        #expect(isGone)
    }

    @Test func aProgramIsStoppedWhenWhoeverAskedGoesAway() async throws {
        let directory = try TemporaryDirectory()
        let mark = directory.url.appending(path: "started")
        let environment = environment
        let ended = Mutex<Ending?>(nil)
        let task = Task {
            let ending = await Subprocess.runOnItsOwn(
                "/bin/sh", ["-c", #"touch "$0"; exec /bin/sleep 600"#, mark.path(percentEncoded: false)],
                environment: environment, timeout: 3_600
            )
            ended.withLock { $0 = ending }
            return ending
        }
        // However the test ends, its program ends with it.
        defer { task.cancel() }
        let early = try await wait(until: { !mark.isMissing }, unless: { ended.withLock { $0 } })
        try #require(early == nil, "the run ended before the program started")

        task.cancel()

        let ending = await task.value
        #expect(ending == .failure(.canceled))
    }

    @Test func aProgramThatStopsIsNotTakenForOneThatEnded() async throws {
        let directory = try TemporaryDirectory()
        let started = directory.url.appending(path: "started")
        let resumed = directory.url.appending(path: "resumed")
        let environment = environment
        let ended = Mutex<Ending?>(nil)
        let task = Task {
            let ending = await Subprocess.runOnItsOwn(
                "/bin/sh", ["-c", #"echo $$ > "$0"; kill -STOP $$; touch "$1"; exec /bin/sleep 600"#,
                            started.path(percentEncoded: false), resumed.path(percentEncoded: false)],
                environment: environment, timeout: 3_600
            )
            ended.withLock { $0 = ending }
            return ending
        }
        defer { task.cancel() }
        let hasEnded = { ended.withLock { $0 } }
        var program: pid_t?
        var early = try await wait(until: {
            program = (try? String(contentsOf: started, encoding: .utf8)).flatMap {
                pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return program != nil
        }, unless: hasEnded)
        try #require(early == nil, "the run ended before the program said its number")
        let stopped = try #require(program)
        var wasStopped = false
        early = try await wait(until: {
            wasStopped = Self.isStopped(stopped)
            return wasStopped || !resumed.isMissing
        }, unless: hasEnded)
        try #require(early == nil, "the run ended before the program stopped, so nothing was asked of the wait")
        try #require(wasStopped, "the program went on without stopping, so nothing was asked of the wait")
        try await Task.sleep(for: .milliseconds(200))
        kill(stopped, SIGCONT)
        early = try await wait(until: { !resumed.isMissing }, unless: hasEnded)
        try #require(early == nil, "the run ended before the program went on")

        task.cancel()

        let ending = await task.value
        #expect(ending == .failure(.canceled))
    }

    @Test func aProgramThatOutlivesItsStopIsReapedOnceItEnds() async throws {
        let system = try #require(Subprocess.Responsibility.system)
        let held = try Subprocess.Held.start("/bin/sleep", ["600"], environment: environment, asking: system).get()
        defer {
            close(held.output)
            if let errors = held.errors { close(errors) }
        }
        // The signals do nothing here, as for a program stuck in the kernel, which outlives even SIGKILL.
        let run = Subprocess.OwnRun(held.pid, signal: { _, _ in 0 }, grace: 0.01)
        run.watch()
        kill(held.pid, SIGCONT)
        run.stop(because: .timedOut)
        await run.wait()
        #expect(ProcessEnds.isRunning(held.pid))

        kill(held.pid, SIGKILL)

        var reaped = false
        for _ in 0..<1_500 where !reaped {
            try await Task.sleep(for: .milliseconds(20))
            reaped = ProcessEnds.startTime(of: held.pid) == nil
        }
        #expect(reaped, "the program stays a zombie")
    }

    /// macOS hangs up every member of a group of processes it takes for orphaned while one of them is stopped, and a
    /// program starts stopped here. In a session of its own, so in a group of its own, that never reaches whoever
    /// started it, and the program has no terminal to take from them.
    @Test func aProgramStartsStoppedInASessionOfItsOwn() throws {
        let system = try #require(Subprocess.Responsibility.system)
        let held = try Subprocess.Held.start("/bin/sleep", ["600"], environment: environment, asking: system).get()
        defer {
            kill(held.pid, SIGKILL)
            waitpid(held.pid, nil, 0)
            close(held.output)
            if let errors = held.errors { close(errors) }
        }

        #expect(Self.isStopped(held.pid))
        #expect(getsid(held.pid) == held.pid)
        #expect(getpgid(held.pid) == held.pid)
    }

    private static func isStopped(_ pid: pid_t) -> Bool {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        return sysctl(&name, 4, &info, &size, nil, 0) == 0 && Int32(info.kp_proc.p_stat) == SSTOP
    }

    @Test func aCanceledTaskStartsNothing() async {
        let environment = environment
        let task = Task { () -> Result<Subprocess.Output, Subprocess.Failure> in
            withUnsafeCurrentTask { $0?.cancel() }
            return await Subprocess.runOnItsOwn("/no/such/tool", [], environment: environment, timeout: 30)
        }

        let ending = await task.value
        #expect(ending == .failure(.canceled))
    }
}
