import Dispatch
@testable import Peel
import PeelCore
import ServiceManagement
import Synchronization
import Testing

@MainActor
struct HomeLoginItemTests {
    private func read(_ item: LoginItem, defaults: UserDefaults) -> HomeModel {
        HomeModel(
            helper: .notAsking(), loginItem: item, defaults: defaults,
            readsFinderExtension: (isEnabled: { true }, runsFromAnotherCopy: { false }), readsModelName: { nil }
        )
    }

    @Test func homeShowsWhatSettingsTurnedOn() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let item = LoginItem(read: { .notRegistered }) { on in
            LoginItem.Answer(status: on ? .enabled : .notRegistered)
        }
        let home = HomeModel(helper: .notAsking(), loginItem: item, defaults: madeUp.defaults)
        await item.refresh()
        let before = home.state(of: .openAtLogin)

        item.set(on: true)
        try await until("the item is enabled", yielding: true) { item.status == .enabled }

        #expect(before == .off)
        #expect(home.state(of: .openAtLogin) == .on)
    }

    @Test func offersToTurnOnWhatNothingElseOnHomeCan() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let item = LoginItem(read: { .notRegistered }) { on in
            LoginItem.Answer(status: on ? .enabled : .notRegistered)
        }
        let home = read(item, defaults: madeUp.defaults)
        #expect(home.action(for: .openAtLogin) == nil, "Home hasn't read anything yet")

        await home.refresh()
        #expect(home.action(for: .openAtLogin) == "Turn On")

        item.set(on: true)
        try await until("the item is enabled", yielding: true) { item.status == .enabled }
        #expect(home.action(for: .openAtLogin) == nil)
    }

    @Test func sendsAnItemWaitingForApprovalToSystemSettings() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let item = LoginItem(read: { .requiresApproval }, change: { _ in LoginItem.Answer(status: .requiresApproval) })
        let home = read(item, defaults: madeUp.defaults)
        await home.refresh()

        #expect(home.action(for: .openAtLogin) == "Open System Settings")
    }

    @Test func saysWhenThePersonTurnedItOffInSystemSettings() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let item = LoginItem(read: { .requiresApproval }, change: { _ in LoginItem.Answer(status: .requiresApproval) })
        let home = read(item, defaults: madeUp.defaults)
        await home.refresh()

        #expect(home.status(of: .openAtLogin) == "Off in Login Items & Extensions")
    }

    @Test func homeEndsItsReadingWhileMacOSDoesNotAnswerAboutTheLoginItem() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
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
        let home = read(item, defaults: madeUp.defaults)

        await home.refresh()
        #expect(home.hasChecked)
        #expect(home.status(of: .openAtLogin) == "Checking…")
        #expect(home.action(for: .openAtLogin) == nil)

        answers.signal()
        let deadline = ContinuousClock.now + .seconds(900)
        while item.status == nil, .now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(home.state(of: .openAtLogin) == .on)
    }

    @Test func saysWhenTurningItOnFailed() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let item = LoginItem(read: { .notRegistered }) { _ in
            LoginItem.Answer(status: .notRegistered, error: "macOS said no")
        }
        let home = read(item, defaults: madeUp.defaults)
        await home.refresh()

        item.set(on: true)
        try await until("the failure is told", yielding: true) { item.failure != nil }

        #expect(home.status(of: .openAtLogin) == "Couldn’t turn on")
    }
}
