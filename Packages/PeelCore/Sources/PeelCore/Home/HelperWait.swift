public import Foundation

/// How far the wait for the person to allow the helper has gone, from what Peel saw since it began.
public enum HelperWait: Sendable, Equatable {
    case toBeAllowed
    /// Peel read it still waiting after System Settings came forward, so the switch may be on already.
    case afterSystemSettings
    case afterARestart

    /// `stillWaitingIn` is the start of the Mac in which Peel first read it still waiting after System Settings came
    /// forward, kept across a restart while it waits, and `start` the one the Mac runs in now (`SystemBoot.session`).
    public init(
        waitingSince: Date, readAt: Date, systemSettingsShownAt: Date?, stillWaitingIn: String?, start: String?
    ) {
        if let stillWaitingIn {
            self = if let start, start != stillWaitingIn { .afterARestart } else { .afterSystemSettings }
        } else if let shown = systemSettingsShownAt, shown > waitingSince, readAt > shown {
            self = .afterSystemSettings
        } else {
            self = .toBeAllowed
        }
    }
}

/// The start of the Mac Peel runs in, by the name the kernel gives each (`kern.bootsessionuuid`, `kern_sysctl.c` in
/// Apple's xnu). The time of the start says less: the kernel moves it whenever the clock is set.
public enum SystemBoot {
    public static var session: String? {
        var size = 0
        guard sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var name = [UInt8](repeating: 0, count: size)
        guard sysctlbyname("kern.bootsessionuuid", &name, &size, nil, 0) == 0 else { return nil }
        return String(decoding: name.prefix { $0 != 0 }, as: UTF8.self)
    }
}
