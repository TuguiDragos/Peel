import Dispatch
@testable import PeelCore
import ServiceManagement
import Synchronization
import Testing

@MainActor
struct LoginItemTests {
    @Test func isNotKnownUntilMacOSAnswers() async {
        let item = LoginItem(read: { .enabled }, change: { _ in LoginItem.Answer(status: .enabled) })

        let before = item.isKnown
        await item.refresh()

        #expect(!before)
        #expect(item.isKnown && item.isOn)
    }

    @Test func keepsWhatTheSwitchWasSetToUntilMacOSAnswers() async throws {
        var release: CheckedContinuation<Void, Never>?
        let item = LoginItem(read: { .notRegistered }) { on in
            await withCheckedContinuation { release = $0 }
            return LoginItem.Answer(status: on ? .enabled : .notRegistered)
        }
        await item.refresh()
        #expect(!item.isOn)

        item.set(on: true)
        #expect(item.isOn)
        while release == nil { try await Task.sleep(for: .milliseconds(1)) }
        #expect(item.isOn && item.status == .notRegistered)
        release?.resume()
        while item.status != .enabled { try await Task.sleep(for: .milliseconds(1)) }

        #expect(item.isOn && item.failure == nil)
    }

    @Test func runsOnlyTheLatestOfChangesFlippedQuickly() async throws {
        var release: CheckedContinuation<Void, Never>?
        var changes: [Bool] = []
        let item = LoginItem(read: { .notRegistered }) { on in
            changes.append(on)
            if changes.count == 1 {
                await withCheckedContinuation { release = $0 }
                return LoginItem.Answer(status: .enabled)
            }
            return LoginItem.Answer(status: .enabled, error: "already registered")
        }

        item.set(on: true)
        item.set(on: false)
        item.set(on: true)
        #expect(item.isOn)
        while release == nil { try await Task.sleep(for: .milliseconds(1)) }
        release?.resume()
        while changes.count < 2 { try await Task.sleep(for: .milliseconds(1)) }

        #expect(changes == [true, true])
        #expect(item.isOn && item.status == .enabled && item.failure == nil)
    }

    @Test func dropsAReadThatOverlappedAChange() async throws {
        let asked = Mutex(0)
        let answers = DispatchSemaphore(value: 0)
        let item = LoginItem(
            read: {
                let asking = asked.withLock { asked in
                    asked += 1
                    return asked
                }
                guard asking > 1 else {
                    answers.wait()
                    return .notRegistered
                }
                return .enabled
            },
            change: { _ in LoginItem.Answer(status: .enabled) }
        )
        let reading = Task { await item.refresh() }
        let deadline = ContinuousClock.now + .seconds(900)
        while asked.withLock({ $0 }) == 0, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(asked.withLock { $0 } > 0)

        item.set(on: true)
        while item.status != .enabled, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(item.status == .enabled)
        answers.signal()
        await reading.value

        #expect(item.status == .enabled && item.isOn)
    }

    @Test func aReadMacOSDoesNotAnswerLeavesTheItemNotKnownUntilItAnswers() async throws {
        let asked = Mutex(0)
        let answers = DispatchSemaphore(value: 0)
        let item = LoginItem(
            read: {
                let asking = asked.withLock { asked in
                    asked += 1
                    return asked
                }
                if asking == 1 { answers.wait() }
                return .enabled
            },
            change: { _ in LoginItem.Answer(status: .enabled) }
        )

        await item.refresh()
        #expect(!item.isKnown)

        answers.signal()
        let deadline = ContinuousClock.now + .seconds(900)
        while !item.isKnown, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(item.isOn)
    }

    @Test func aReadAfterAChangeTakesNoAnswerAskedBeforeIt() async throws {
        let asked = Mutex(0)
        let answers = DispatchSemaphore(value: 0)
        let item = LoginItem(
            read: {
                let asking = asked.withLock { asked in
                    asked += 1
                    return asked
                }
                guard asking > 1 else {
                    answers.wait()
                    return .notRegistered
                }
                return .enabled
            },
            change: { _ in LoginItem.Answer(status: .enabled) }
        )
        let before = Task { await item.refresh() }
        let deadline = ContinuousClock.now + .seconds(900)
        while asked.withLock({ $0 }) == 0, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(asked.withLock { $0 } > 0)
        item.set(on: true)
        while item.status != .enabled, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        try #require(item.status == .enabled)
        await before.value

        let after = Task { await item.refresh() }
        answers.signal()
        await after.value

        #expect(item.status == .enabled)
    }

    @Test(.timeLimit(.minutes(15))) func aChangeMacOSDoesNotAnswerLeavesTheItemNotKnownUntilItAnswers() async throws {
        let lane = SlowChange.Lane()
        let changed = Mutex(false)
        let held = Mutex<(@Sendable ((any Error)?) -> Void)?>(nil)
        let item = LoginItem(
            read: { changed.withLock { $0 } ? .enabled : .notRegistered },
            change: { _ in
                do {
                    try await lane.run(within: 0.05, completing: { done in held.withLock { $0 = done } })
                } catch {
                    return nil
                }
                return LoginItem.Answer(status: .enabled)
            },
            lane: lane
        )
        await item.refresh()
        try #require(item.isKnown && !item.isOn)

        item.set(on: true)
        #expect(item.isOn)
        let deadline = ContinuousClock.now + .seconds(900)
        while item.isOn, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(!item.isKnown && item.failure == nil)
        await item.refresh()
        #expect(!item.isKnown, "A read while the change is on its way takes the state from before it")

        changed.withLock { $0 = true }
        try #require(held.withLock { $0 } != nil)
        held.withLock { $0 }?(nil)
        while !item.isKnown, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(item.isOn)
    }

    @Test func saysWhyAChangeFailedOnlyWhileTheItemIsNotAsAsked() async throws {
        let refused = LoginItem(read: { .notRegistered }) { _ in
            LoginItem.Answer(status: .notRegistered, error: "not allowed")
        }
        refused.set(on: true)
        while refused.failure == nil { try await Task.sleep(for: .milliseconds(1)) }
        #expect(!refused.isOn && refused.failure == "not allowed")

        let approved = LoginItem(read: { .notRegistered }) { _ in
            LoginItem.Answer(status: .requiresApproval, error: "already registered")
        }
        approved.set(on: true)
        while approved.status == nil { try await Task.sleep(for: .milliseconds(1)) }
        #expect(approved.isOn && approved.needsApproval && approved.failure == nil)
    }
}
