/// A setting of macOS that the maker of an app asks the person to change for the app, and that stays as it is once the
/// app goes. Peel changes no setting: it names the one to choose again and where.
public enum ChangedSetting: Sendable, Hashable {
    /// Time Machine backing up only when asked, so that the app's own schedule takes the place of the one of macOS.
    case timeMachineBacksUpManually
}
