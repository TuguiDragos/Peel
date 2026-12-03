import Foundation

/// A date said from now, as "3 days ago", in the reader's language. One later than now, which only a clock set ahead
/// gives, is said as its day, since "in 10 months" reads as a promise; up to a minute later is now.
nonisolated struct SinceNow: FormatStyle {
    var locale: Locale = .autoupdatingCurrent

    static let moment: TimeInterval = 60

    static func isLater(_ date: Date, than now: Date = .now) -> Bool {
        date.timeIntervalSince(now) > moment
    }

    func format(_ date: Date) -> String {
        let now = Date.now
        guard !Self.isLater(date, than: now) else {
            return date.formatted(.dateTime.day().month(.abbreviated).year().locale(locale))
        }
        return min(date, now).formatted(.relative(presentation: .named).locale(locale))
    }

    func locale(_ locale: Locale) -> SinceNow {
        SinceNow(locale: locale)
    }
}

extension FormatStyle where Self == SinceNow {
    nonisolated static var sinceNow: SinceNow { SinceNow() }
}
