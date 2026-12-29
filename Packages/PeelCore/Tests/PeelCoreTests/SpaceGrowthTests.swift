import Foundation
@testable import PeelCore
import Testing

struct SpaceGrowthTests {
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try #require(Self.utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    private func sizes(_ megabytes: [String: Int64], rule: String = "one") -> [String: SpaceGrowth.Size] {
        megabytes.mapValues { SpaceGrowth.Size(bytes: $0 * 1_000_000, rule: rule) }
    }

    /// `looks` as they come, each kept and read back as when Peel is opened again.
    private func growth(_ looks: [(Date, [String: SpaceGrowth.Size])]) -> SpaceGrowth {
        looks.reduce(SpaceGrowth()) { kept, look in
            var growth = SpaceGrowth(data: kept.data, now: look.0)
            growth.record(look.1, at: look.0, calendar: Self.utc)
            return growth
        }
    }

    @Test func saysHowMuchEachAreaGrewSinceTheLookOfAnotherDay() throws {
        let before = sizes(["caches": 10_000, "logs": 900, "colima": 0, "mail-downloads": 5_000])
        let now = sizes(["caches": 11_200, "logs": 949, "colima": 8_000, "mail-downloads": 700, "tv": 4_000])

        let growth = try growth([(time(22, 10), before), (time(26, 9), now)])

        #expect(try growth.growth(of: "caches") == .init(bytes: 1_200_000_000, since: time(22, 10)))
        #expect(growth.growth(of: "colima")?.bytes == 8_000_000_000)
        for area in ["logs", "mail-downloads", "tv", "parallels"] { #expect(growth.growth(of: area) == nil, "\(area)") }
        #expect(try self.growth([(time(22, 10), before)]).growth(of: "caches") == nil)
    }

    @Test func aRescanKeepsWhatItIsComparedWith() throws {
        let first = try (time(22, 10), sizes(["caches": 10_000])), later = try (time(26, 9), sizes(["caches": 11_000]))
        let rescan = try (time(26, 18), sizes(["caches": 11_500])), next = try (time(27, 9), sizes(["caches": 11_600]))

        #expect(growth([first, later, rescan]).growth(of: "caches") == .init(bytes: 1_500_000_000, since: first.0))
        #expect(growth([first, later, rescan, next]).growth(of: "caches") == .init(bytes: 100_000_000, since: rescan.0))
    }

    @Test func aVisitThatGoesOnPastMidnightIsOneLook() throws {
        let first = try (time(22, 10), sizes(["caches": 10_000])), night = try (time(26, 23, 50), sizes(["caches": 11_000]))
        let pastMidnight = try (time(27, 0, 20), sizes(["caches": 11_000]))
        let nextDay = try (time(28, 8), sizes(["caches": 11_100]))

        #expect(growth([first, night, pastMidnight]).growth(of: "caches")?.since == first.0)
        #expect(growth([first, night, pastMidnight, nextDay]).growth(of: "caches")?.since == pastMidnight.0)
    }

    @Test func neverComparesASizeWithOneThatCountedOtherFolders() throws {
        let growth = try growth([
            (time(22, 10), sizes(["caches": 10_000])), (time(26, 9), sizes(["caches": 12_000], rule: "another")),
        ])

        #expect(growth.growth(of: "caches") == nil)
    }

    @Test func readsBackNothingThatMakesNoSense() throws {
        let now = try time(26, 9)
        let kept = { (json: String) in SpaceGrowth(data: Data(json.utf8), now: now) }
        let look = { (date: Date, bytes: Int64) in
            #"{"date":\#(date.timeIntervalSinceReferenceDate),"sizes":{"caches":{"bytes":\#(bytes),"rule":"one"}}}"#
        }
        let before = try time(22, 10), ahead = try time(28, 9)

        #expect(kept("[\(look(before, 1)),\(look(now, 60_000_000))]").growth(of: "caches")?.bytes == 59_999_999)
        #expect(kept("[\(look(before, -1)),\(look(now, 60_000_000))]").growth(of: "caches") == nil)
        #expect(kept("[\(look(now, 1)),\(look(before, 60_000_000))]").growth(of: "caches") == nil)
        #expect(kept("[\(look(before, 1)),\(look(ahead, 60_000_000))]").growth(of: "caches") == nil)
        for nonsense in ["", "[]", "{}", "[1]"] { #expect(kept(nonsense) == SpaceGrowth(), "\(nonsense)") }
    }
}
