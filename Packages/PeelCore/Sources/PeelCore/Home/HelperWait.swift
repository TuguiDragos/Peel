public import Foundation

/// How far the wait for the person to allow the helper has gone, from what Peel saw since it began.
public enum HelperWait: Sendable, Equatable {
    case toBeAllowed
    /// Peel read it still waiting after System Settings came forward, so the switch may be on already.
    case afterSystemSettings
    case afterARestart

    /// `stillWaitingSince` is when Peel first read it still waiting after System Settings came forward, kept across a
    /// restart while it waits.
    public init(
        waitingSince: Date, readAt: Date, systemSettingsShownAt: Date?, stillWaitingSince: Date?, bootedAt: Date?
    ) {
        if let stillWaitingSince {
            self = if let bootedAt, bootedAt > stillWaitingSince { .afterARestart } else { .afterSystemSettings }
        } else if let shown = systemSettingsShownAt, shown > waitingSince, readAt > shown {
            self = .afterSystemSettings
        } else {
            self = .toBeAllowed
        }
    }
}

/// When macOS last started, as the kernel keeps it (`kern.boottime`, `sys/sysctl.h`), which sleep leaves as it was.
public enum SystemBoot {
    public static var date: Date? {
        var time = timeval()
        var size = MemoryLayout<timeval>.size
        var name: [Int32] = [CTL_KERN, KERN_BOOTTIME]
        guard sysctl(&name, 2, &time, &size, nil, 0) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(time.tv_sec) + TimeInterval(time.tv_usec) / 1_000_000)
    }
}
