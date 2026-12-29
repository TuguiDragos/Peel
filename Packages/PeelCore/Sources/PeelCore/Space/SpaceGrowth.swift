public import Foundation

/// How much each area of Space grew since Peel last looked on another day.
public struct SpaceGrowth: Sendable, Equatable {
    public struct Size: Sendable, Equatable, Codable {
        let bytes: Int64
        /// What was counted, so a size is never compared with one that counted other folders.
        let rule: String
    }

    public struct Growth: Sendable, Equatable {
        public let bytes: Int64
        public let since: Date

        public init(bytes: Int64, since: Date) {
            self.bytes = bytes
            self.since = since
        }
    }

    private struct Look: Equatable, Codable {
        let date: Date
        let sizes: [String: Size]
    }

    /// Looks closer than this are one visit, so one that goes on past midnight keeps its comparison.
    private static let visit: TimeInterval = 6 * 60 * 60

    private var earlier: Look?
    private var latest: Look?

    public init() {}

    /// Reads what `data` holds, leaving out what makes no sense: any process can write an app's preferences.
    public init(data: Data?, now: Date = .now) {
        guard let data, let stored = try? JSONDecoder().decode([Look].self, from: data) else { return }
        let looks = stored.suffix(2).filter { $0.date <= now }.map { look in
            Look(date: look.date, sizes: look.sizes.filter { $0.value.bytes >= 0 })
        }
        latest = looks.last
        if looks.count == 2, looks[0].date < looks[1].date { earlier = looks[0] }
    }

    public var data: Data {
        (try? JSONEncoder().encode([earlier, latest].compactMap(\.self))) ?? Data()
    }

    /// Takes what a look measured. The first one of another day is compared with the look before it, and one more that
    /// day, such as a Rescan, keeps that comparison.
    public mutating func record(_ sizes: [String: Size], at date: Date = .now, calendar: Calendar = .current) {
        if let latest, date.timeIntervalSince(latest.date) >= Self.visit,
           !calendar.isDate(latest.date, inSameDayAs: date) {
            earlier = latest
        }
        latest = Look(date: date, sizes: sizes)
    }

    /// Nil for an area that grew by less than Space reports, or that one of the 2 looks did not measure whole.
    public func growth(of area: String) -> Growth? {
        guard let earlier, let before = earlier.sizes[area], let now = latest?.sizes[area], before.rule == now.rule,
              now.bytes - before.bytes >= SpaceInventory.minimumSize
        else { return nil }
        return Growth(bytes: now.bytes - before.bytes, since: earlier.date)
    }
}
