import Darwin
import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct FileLockTests {
    private func isLocked(_ url: URL) -> Bool {
        let descriptor = open(url.path(percentEncoded: false) + ".lock", O_RDWR | O_CLOEXEC)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { return errno == EWOULDBLOCK }
        flock(descriptor, LOCK_UN)
        return false
    }

    @Test func holdsTheLockForTheChangeAndNoLonger() throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "Peel/exclusions.json")

        let heldDuringTheChange = FileLock.whileHeld(beside: url) { isLocked(url) }

        #expect(heldDuringTheChange)
        #expect(!isLocked(url))
        #expect(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path(percentEncoded: false)))
    }

    @Test func theTerminalCannotStopAProcessThatHoldsTheLock() throws {
        let directory = try TemporaryDirectory()

        let ignored = FileLock.whileHeld(beside: directory.url.appending(path: "Peel/removals.json")) {
            SignalDisposition.isIgnored(SIGTSTP)
        }

        #expect(ignored)
    }

    /// Set when the waiting thread takes the signal of the test below.
    private static let signalTaken = Atomic<Bool>(false)

    /// A signal caught while waiting ends `flock` early, with EINTR and without the lock.
    @Test func aSignalWhileWaitingDoesNotLetTheChangeRunUnlocked() throws {
        let directory = try TemporaryDirectory()
        let url = directory.url.appending(path: "Peel/removals.json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let other = open(url.path(percentEncoded: false) + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        defer { close(other) }
        #expect(flock(other, LOCK_EX) == 0)
        Self.signalTaken.store(false, ordering: .relaxed)
        var action = sigaction()
        action.__sigaction_u.__sa_handler = { _ in FileLockTests.signalTaken.store(true, ordering: .relaxed) }
        var previous = sigaction()
        sigaction(SIGUSR1, &action, &previous)
        defer { sigaction(SIGUSR1, &previous, nil) }

        let state = Mutex<(thread: UInt, released: Bool, ranUnlocked: Bool?)>((0, false, nil))
        let finished = DispatchSemaphore(value: 0)
        Thread {
            // A thread starts with the signals its creator blocks, and the test runner's threads block this one.
            var signals = sigset_t()
            sigemptyset(&signals)
            sigaddset(&signals, SIGUSR1)
            pthread_sigmask(SIG_UNBLOCK, &signals, nil)
            state.withLock { $0.thread = UInt(bitPattern: pthread_self()) }
            FileLock.whileHeld(beside: url) { state.withLock { $0.ranUnlocked = !$0.released } }
            finished.signal()
        }.start()
        let waiter = { pthread_t(bitPattern: state.withLock { $0.thread }) }
        let waits = untilNow("the thread waits in flock") { waiter().map(Self.waitsInFlock) == true }
        guard waits, let thread = waiter() else { return }
        pthread_kill(thread, SIGUSR1)
        // Woken by the signal, the thread waits again, or runs the change without the lock.
        untilNow("the thread takes the signal") {
            Self.signalTaken.load(ordering: .relaxed)
                && (Self.waitsInFlock(thread) || state.withLock { $0.ranUnlocked } != nil)
        }
        state.withLock { $0.released = true }
        flock(other, LOCK_UN)

        #expect(finished.wait(timeout: .now() + 5) == .success)
        #expect(state.withLock { $0.ranUnlocked } == false, "the change ran while another held the lock")
    }

    /// Whether `thread` waits inside `flock`: blocked, with its program counter in that function.
    private static func waitsInFlock(_ thread: pthread_t) -> Bool {
        let port = pthread_mach_thread_np(thread)
        var basic = thread_basic_info()
        var basicCount = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.size / MemoryLayout<natural_t>.size)
        let basicRead = withUnsafeMutablePointer(to: &basic) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(basicCount)) {
                thread_info(port, thread_flavor_t(THREAD_BASIC_INFO), $0, &basicCount)
            }
        }
        guard basicRead == KERN_SUCCESS, basic.run_state == TH_STATE_WAITING else { return false }
        #if arch(arm64)
        var registers = arm_thread_state64_t()
        let flavor = ARM_THREAD_STATE64
        #else
        var registers = x86_thread_state64_t()
        let flavor = x86_THREAD_STATE64
        #endif
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: registers) / MemoryLayout<natural_t>.size)
        let read = withUnsafeMutablePointer(to: &registers) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(count)) {
                thread_get_state(port, flavor, $0, &count)
            }
        }
        #if arch(arm64)
        let counter = registers.__pc
        #else
        let counter = registers.__rip
        #endif
        var symbol = Dl_info()
        guard read == KERN_SUCCESS, dladdr(UnsafeRawPointer(bitPattern: UInt(counter)), &symbol) != 0,
            let name = symbol.dli_sname
        else { return false }
        return String(cString: name) == "flock"
    }

    @Test(.permissionsHold) func runsTheChangeWhenNoLockCanBeMade() throws {
        let directory = try TemporaryDirectory()
        try directory.directory("Locked")
        try directory.setPermissions(0o555, of: "Locked")
        defer { try? directory.setPermissions(0o755, of: "Locked") }

        #expect(FileLock.whileHeld(beside: directory.url.appending(path: "Locked/exclusions.json")) { 42 } == 42)
    }

    @Test func runsTheChangeWhenTheLockIsRefused() throws {
        let directory = try TemporaryDirectory()
        let file = directory.url.appending(path: "exclusions.json")
        let lock = file.path(percentEncoded: false) + ".lock"
        try #require(mkfifo(lock, 0o600) == 0)
        let descriptor = open(lock, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        try #require(descriptor >= 0)
        defer { close(descriptor) }
        try #require(flock(descriptor, LOCK_EX | LOCK_NB) != 0)

        #expect(FileLock.whileHeld(beside: file) { 42 } == 42)
    }
}
