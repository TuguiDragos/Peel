import Foundation

/// What a scan reads from the place of a program a job names. It is read once and on a thread of its own, since the
/// place can be a share whose server stopped answering.
struct ProgramPlace: Sendable {
    /// False when its place did not answer in time, or is on a disk that is not connected: nothing else is read there,
    /// and the program is never called gone.
    var answered: Bool
    var isGone = false
    var isOnDisk = false
    var isClosedByItsPermissions = false
    var team: String?
    var app: App?

    /// The outermost app the program sits in. Its name and team are read only for an app that is not installed.
    struct App: Sendable {
        let path: String
        let identifier: String
        let name: String?
        let team: String?
    }

    static let notKnown = ProgramPlace(answered: false)
}

/// How a scan reads the places of the programs its jobs name. `read` stands in for the real read in a test.
struct ProgramReading: Sendable {
    var budget: TimeInterval = FileSize.budget
    var mounts: @Sendable () -> MountTable = { .now() }
    var read: (@Sendable (String) -> ProgramPlace)?
}
