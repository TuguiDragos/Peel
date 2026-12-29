/// The one step Home asks of the person now, chosen from what Peel read. Full Disk Access comes first, since on
/// macOS 26 it reaches only a Peel opened after it, then the helper, then a move macOS refused for App Management.
public enum PermissionStep: Sendable, Equatable {
    case turnOnFullDiskAccess
    /// Still off after System Settings came forward, on macOS 26, which gives it only to a Peel opened after that.
    case reopenForFullDiskAccess
    /// Still off after System Settings came forward, on macOS 27.3, where choosing folders instead gives Peel nothing.
    case fullDiskAccessStillOff
    /// Peel could not tell whether it has Full Disk Access, so nothing is red: the person only looks.
    case checkFullDiskAccess
    case installTheHelper(Installer)
    case allowTheHelper
    /// Still waiting after System Settings came forward, and for an account that is not an administrator on macOS 26
    /// and 27 before 27.3 after a restart too, where the command Peel gives such an account was not seen.
    case helperStillWaiting
    case helperWaitingAfterARestart(isAdministrator: Bool)
    case repairTheHelper
    /// Another copy of Peel registered the helper, which this copy can neither use nor replace.
    case helperOfAnotherCopy
    case helperTooOld
    /// macOS refused to move the app, named when Peel knows it, for want of App Management.
    case appManagementRefused(app: String?)
    /// The same from macOS 27 on, where App Management stops no move: macOS refused Homebrew, which writes in the app.
    case homebrewRefused(app: String?)

    /// Who asks for an administrator name and password when the helper is installed.
    public enum Installer: Sendable, Equatable {
        /// Nobody: the account is an administrator, and macOS asks it once to allow the helper.
        case administrator
        /// Peel, first, for an account that is not an administrator.
        case peelAsks
        /// macOS, for such an account on macOS 27 while it has no record of the helper (`macOSAsksFirst`).
        case macOSAsks
    }

    public enum Subject: Sendable, Equatable {
        case fullDiskAccess
        case helper
        case appManagement
    }

    /// The releases of macOS whose steps differ: 26, 27 before 27.3, and 27.3 on.
    public enum Release: Sendable, Equatable {
        case macOS26
        case macOS27
        case macOS27Point3

        public static var running: Release {
            if #available(macOS 27.3, *) {
                .macOS27Point3
            } else if #available(macOS 27, *) {
                .macOS27
            } else {
                .macOS26
            }
        }
    }

    public struct Readings: Sendable, Equatable {
        public var fullDiskAccess: AccessState
        /// Whether System Settings had come forward since Peel started when Full Disk Access was last read.
        public var systemSettingsCameForward: Bool
        /// Nil until Peel has checked the helper.
        public var helper: PrivilegedHelper.Standing?
        public var helperBelongsToAnotherCopy: Bool
        public var helperWait: HelperWait
        public var isAdministrator: Bool
        public var macOSAsksFirst: Bool
        /// Whether a move macOS refused for want of App Management still stands.
        public var appManagementRefused: Bool
        public var refusedApp: String?

        public init(
            fullDiskAccess: AccessState,
            systemSettingsCameForward: Bool = false,
            helper: PrivilegedHelper.Standing? = nil,
            helperBelongsToAnotherCopy: Bool = false,
            helperWait: HelperWait = .toBeAllowed,
            isAdministrator: Bool = true,
            macOSAsksFirst: Bool = false,
            appManagementRefused: Bool = false,
            refusedApp: String? = nil
        ) {
            self.fullDiskAccess = fullDiskAccess
            self.systemSettingsCameForward = systemSettingsCameForward
            self.helper = helper
            self.helperBelongsToAnotherCopy = helperBelongsToAnotherCopy
            self.helperWait = helperWait
            self.isAdministrator = isAdministrator
            self.macOSAsksFirst = macOSAsksFirst
            self.appManagementRefused = appManagementRefused
            self.refusedApp = refusedApp
        }
    }

    /// The step for `readings` on `release`, or nil when nothing is asked.
    public init?(_ readings: Readings, on release: Release = .running) {
        guard let step = Self.fullDiskAccess(readings, on: release) ?? Self.ofTheHelper(readings, on: release)
            ?? (readings.appManagementRefused ? .refused(app: readings.refusedApp, on: release) : nil)
            ?? (readings.fullDiskAccess == .unknown ? .checkFullDiskAccess : nil)
        else { return nil }
        self = step
    }

    public static func refused(app: String?, on release: Release) -> PermissionStep {
        release == .macOS26 ? .appManagementRefused(app: app) : .homebrewRefused(app: app)
    }

    private static func fullDiskAccess(_ readings: Readings, on release: Release) -> PermissionStep? {
        guard readings.fullDiskAccess == .missing else { return nil }
        if FullDiskAccess.offersReopen(
            readings.fullDiskAccess, systemSettingsWasInFront: readings.systemSettingsCameForward,
            reachesARunningApp: release != .macOS26
        ) {
            return .reopenForFullDiskAccess
        }
        return readings.systemSettingsCameForward && release == .macOS27Point3
            ? .fullDiskAccessStillOff : .turnOnFullDiskAccess
    }

    /// The step the helper asks for, whatever Full Disk Access asks first: what a page that needs the helper says.
    public static func ofTheHelper(_ readings: Readings, on release: Release = .running) -> PermissionStep? {
        switch readings.helper {
        case nil, .ready: nil
        case .notInstalled:
            readings.helperBelongsToAnotherCopy
                ? .helperOfAnotherCopy
                : .installTheHelper(
                    readings.isAdministrator ? .administrator : readings.macOSAsksFirst ? .macOSAsks : .peelAsks
                )
        case .waitingForApproval:
            switch readings.helperWait {
            case .toBeAllowed: .allowTheHelper
            case .afterSystemSettings: .helperStillWaiting
            case .afterARestart:
                readings.isAdministrator || release == .macOS27Point3
                    ? .helperWaitingAfterARestart(isAdministrator: readings.isAdministrator) : .helperStillWaiting
            }
        case .notAnswering: .repairTheHelper
        case .tooOld: .helperTooOld
        }
    }

    public var subject: Subject {
        switch self {
        case .turnOnFullDiskAccess, .reopenForFullDiskAccess, .fullDiskAccessStillOff, .checkFullDiskAccess:
            .fullDiskAccess
        case .installTheHelper, .allowTheHelper, .helperStillWaiting, .helperWaitingAfterARestart, .repairTheHelper,
             .helperOfAnotherCopy, .helperTooOld:
            .helper
        case .appManagementRefused, .homebrewRefused: .appManagement
        }
    }

    /// Whether the step asks the person to act, which makes it red: every step but looking at Full Disk Access.
    public var asksToAct: Bool {
        self != .checkFullDiskAccess
    }
}
