import Foundation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

@MainActor
struct SpaceLibraryTests {
    @Test func readsTheDisksAgainWithoutScanning() async {
        let space = SpaceLibrary()

        await space.readDisks()

        #expect(!space.disks.isEmpty && space.disks.allSatisfy { $0.storage.total > 0 })
        #expect(space.report == nil)
    }

    @Test func measuresTheModelsTheDeveloperPageListsOnEveryMacOS() async {
        let models = [1_000, 2_000].map { (size: Int64) in
            DeveloperEnvironment.Location(
                url: URL(filePath: "/tmp/org.example.model\(size)"), kind: .models, size: size,
                source: "https://example.com"
            )
        }
        let space = SpaceLibrary(measuringModels: { _ in models })

        await space.measureModels()

        #expect(space.models == SizeTotal(known: 3_000, isComplete: true))
        #expect(space.modelsNotMeasured.isEmpty)
    }

    private nonisolated static let model = DeveloperEnvironment.Location(
        url: URL(filePath: "/tmp/org.example.model"), kind: .models, size: 1_000, source: "https://example.com"
    )

    @Test(.untilItIsAHang) func whetherThereAreModelsIsKnownWithTheAreas() async throws {
        let (measuring, measured) = AsyncStream.makeStream(of: Void.self)
        let space = SpaceLibrary(listingModels: { _ in true }, measuringModels: { _ in
            for await _ in measuring { break }
            return [Self.model]
        }, scanning: { _, _ in Self.report(ranOutOfTime: false) })
        let scan = Task { await space.refresh() }

        try await until("the areas show") { space.report != nil }
        #expect(space.hasModels && space.models == nil)

        measured.yield()
        await scan.value
        #expect(space.hasModels && space.models?.known == 1_000)
    }

    @Test(.untilItIsAHang) func modelsThatWentAreMissedOnlyOnceTheAreasAreFound() async throws {
        let unmeasured = DeveloperEnvironment.Location(
            url: URL(filePath: "/tmp/org.example.slow"), kind: .models, size: nil, source: "https://example.com"
        )
        let found = Mutex([Self.model, unmeasured]), measurements = Mutex(0)
        let (areas, areFound) = AsyncStream.makeStream(of: Void.self)
        let space = SpaceLibrary(listingModels: { _ in found.withLock { !$0.isEmpty } }, measuringModels: { _ in
            measurements.withLock { $0 += 1 }
            return found.withLock { $0 }
        }, scanning: { _, _ in
            for await _ in areas { break }
            return Self.report(ranOutOfTime: false)
        })
        areFound.yield()
        await space.refresh()
        #expect(space.hasModels && !space.modelsNotMeasured.isEmpty)

        found.withLock { $0 = [] }
        let scan = Task { await space.refresh() }
        try await until("the models are measured again") { measurements.withLock { $0 == 2 } }
        #expect(space.hasModels && space.models?.known == 1_000)

        areFound.yield()
        await scan.value
        #expect(!space.hasModels && space.models == nil && space.modelsNotMeasured.isEmpty)
    }

    @Test func modelsWhoseDiskWasSlowToSayAreKnownOnceMeasured() async {
        let space = SpaceLibrary(
            listingModels: { _ in nil }, measuringModels: { _ in [Self.model] },
            scanning: { _, _ in Self.report(ranOutOfTime: false) }
        )

        await space.refresh()

        #expect(space.hasModels && space.models?.known == 1_000)
    }

    @Test(.untilItIsAHang) func stoppingTheScanStopsTheMeasurementOfTheModelsToo() async throws {
        let running = Mutex<Set<String>>([]), stopped = Mutex<Set<String>>([]), both: Set = ["areas", "models"]
        let wait: @Sendable (String) async -> Void = { what in
            _ = running.withLock { $0.insert(what) }
            try? await Task.sleep(for: waitLimit)
            if Task.isCancelled { _ = stopped.withLock { $0.insert(what) } }
        }
        let space = SpaceLibrary(listingModels: { _ in true }, measuringModels: { _ in
            await wait("models")
            return []
        }, scanning: { _, _ in
            await wait("areas")
            return Self.report(ranOutOfTime: false)
        })
        let scan = Task { await space.refresh() }
        try await until("both run") { running.withLock { $0 == both } }

        space.scanRun.stop()

        try await until("both are stopped") { stopped.withLock { $0 == both } }
        await scan.value
        #expect(space.models?.reading == .unknown)
    }

    @Test(.untilItIsAHang) func theModelsAreMeasuredWhileTheAreasAreLookedFor() async throws {
        let (areas, found) = AsyncStream.makeStream(of: Void.self)
        let space = SpaceLibrary(measuringModels: { _ in [Self.model] }, scanning: { _, _ in
            for await _ in areas { break }
            return Self.report(ranOutOfTime: false)
        })
        let scan = Task { await space.refresh() }

        try await until("the models are measured") { space.models != nil }
        #expect(space.report == nil)

        found.yield()
        await scan.value
        #expect(space.report != nil)
        #expect(space.models?.known == 1_000)
    }

    @Test func keepsWhyAModelsFolderWasntMeasured() async {
        func location(_ name: String, closed: Bool = false, unread: Bool = false) -> DeveloperEnvironment.Location {
            var location = DeveloperEnvironment.Location(
                url: URL(filePath: "/tmp/org.example.\(name)"), kind: .models, size: nil, source: "https://example.com"
            )
            location.couldNotBeRead = unread || closed
            location.closedByPermissions = closed
            return location
        }
        let models = [location("slow"), location("closed", closed: true), location("unread", unread: true)]
        let space = SpaceLibrary(measuringModels: { _ in models })

        await space.measureModels()

        #expect(space.models?.reading == .unknown)
        #expect(space.modelsNotMeasured == [.notMeasured, .closedByPermissions, .couldNotBeRead])
    }

    @Test func aPlanThatStartedEarlierAndEndedLaterIsDropped() async throws {
        let older = URL(filePath: "/Users/x/Library/Caches/org.example.moved")
        let newer = URL(filePath: "/Users/x/Library/Caches/org.example.left")
        let waiting = Mutex<[CheckedContinuation<SpaceRemoval.Plan, Never>]>([])
        let space = SpaceLibrary(makingPlans: { _, _, _ in
            await withCheckedContinuation { continuation in waiting.withLock { $0.append(continuation) } }
        })
        let item = SpaceItem(
            id: "caches", category: .library, urls: [URL(filePath: "/Users/x/Library/Caches")],
            size: SizeTotal(known: 0, isComplete: true), handling: .trash
        )
        func plan(_ url: URL) -> SpaceRemoval.Plan {
            SpaceRemoval.Plan(removable: [url], inUse: [], leftToDeveloper: [], sizes: [url: 1])
        }

        let first = Task { await space.plan(item) }
        try await until("the first area waits", yielding: true) { waiting.withLock { $0.count } >= 1 }
        let second = Task { await space.plan(item) }
        try await until("both areas wait", yielding: true) { waiting.withLock { $0.count } >= 2 }
        let (one, two) = waiting.withLock { ($0[0], $0[1]) }

        two.resume(returning: plan(newer))
        await second.value
        one.resume(returning: plan(older))
        await first.value

        #expect(space.plans["caches"]?.removable == [newer])
    }

    @Test func asksOnceMoreWithoutTurningBusyForAnAreaThatRanOutOfTime() async {
        let library = Mutex<SpaceLibrary?>(nil)
        let scans = Mutex<[Bool]>([])
        let space = SpaceLibrary(measuringModels: { _ in [] }, scanning: { _, _ in
            let busy = await MainActor.run { library.withLock { $0 }?.scanRun.isRunning ?? false }
            let first = scans.withLock { scans in
                scans.append(busy)
                return scans.count == 1
            }
            return Self.report(ranOutOfTime: first)
        }, askingAgainAfter: .zero)
        library.withLock { $0 = space }
        await space.refresh()

        await space.askAgainForWhatRanOutOfTime()
        await space.askAgainForWhatRanOutOfTime()

        #expect(scans.withLock { $0 } == [true, false])
        #expect(space.report?.items.first?.ranOutOfTime == false)
        #expect(space.scansShown == 1)
    }

    @Test func asksNothingMoreWhenEveryAreaWasMeasured() async {
        let scans = Mutex(0)
        let space = SpaceLibrary(measuringModels: { _ in [] }, scanning: { _, _ in
            scans.withLock { $0 += 1 }
            return Self.report(ranOutOfTime: false)
        }, askingAgainAfter: .zero)
        await space.refresh()

        await space.askAgainForWhatRanOutOfTime()

        #expect(scans.withLock { $0 } == 1)
    }

    @Test(.untilItIsAHang) func aListingOfSnapshotsThatEndsAfterANewerOneIsDropped() async throws {
        let (answers, answered) = AsyncStream.makeStream(of: Void.self)
        let kept = DiskSnapshots(volume: "/Volumes/Example", snapshots: nil), calls = Mutex(0)
        let space = SpaceLibrary(listingSnapshots: {
            let call = calls.withLock { $0 += 1; return $0 }
            guard call == 1 else { return [kept] }
            for await _ in answers { break }
            return []
        })
        let first = Task { await space.listSnapshots() }
        try await until("the first listing waits") { calls.withLock { $0 } == 1 }

        await space.listSnapshots()
        answered.yield()
        await first.value

        #expect(space.snapshots == [kept])
    }

    @Test func saysHowMuchAnAreaGrewSinceAnEarlierDayAndKeepsWhatItMeasured() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let size = Mutex<Int64>(4_000_000_000)
        let earlier = Date.now.addingTimeInterval(-3 * 24 * 60 * 60)
        var kept = SpaceGrowth()
        kept.record(["caches": .init(bytes: 2_800_000_000, rule: "one")], at: earlier)
        madeUp.defaults.set(kept.data, forKey: "space.growth")
        let library = {
            SpaceLibrary(listingModels: { _ in false }, measuringModels: { _ in [] }, scanning: { _, _ in
                var report = Self.report(ranOutOfTime: false)
                report.sizes = ["caches": .init(bytes: size.withLock { $0 }, rule: "one")]
                return report
            }, defaults: madeUp.defaults)
        }

        let space = library()
        #expect(space.growth.growth(of: "caches") == nil)
        await space.refresh()
        #expect(space.growth.growth(of: "caches")?.bytes == 1_200_000_000)

        size.withLock { $0 += 300_000_000 }
        await space.rescan()
        let openedAgain = library()
        for growth in [space.growth, openedAgain.growth] {
            let caches = try #require(growth.growth(of: "caches"))
            #expect(caches.bytes == 1_500_000_000 && abs(caches.since.timeIntervalSince(earlier)) < 1)
        }
    }

    private nonisolated static func report(ranOutOfTime: Bool) -> SpaceReport {
        var item = SpaceItem(
            id: "caches", category: .library, urls: [URL(filePath: "/Users/x/Library/Caches")],
            size: SizeTotal(known: ranOutOfTime ? 0 : 60_000_000, isComplete: !ranOutOfTime), handling: .trash
        )
        item.ranOutOfTime = ranOutOfTime
        return SpaceReport(items: [item], needsFullDiskAccess: false)
    }
}
