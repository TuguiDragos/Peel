import Observation
import PeelCore

/// The copies of settings that app resets kept, newest first. Read when first asked for, so Settings draws them in
/// its first frame, then again by whatever makes or removes a copy, and by Settings when it appears or Peel comes
/// forward, since a copy can also be removed in Finder.
@Observable
final class SavedSettings {
    static let shared = SavedSettings()

    /// Nil while the folder that keeps them can't be read.
    private(set) var copies = PreferenceBackup.copies()
    /// What macOS answered while `copies` is nil.
    private(set) var whyUnreadable: SystemError?
    /// The copy being put back or moved, whichever page of Settings asked.
    var workingOn: PreferenceBackup.Copy.ID?

    private init() {
        whyUnreadable = copies == nil ? PreferenceBackup.whyCopiesCannotBeRead() : nil
    }

    func reload() {
        copies = PreferenceBackup.copies()
        whyUnreadable = copies == nil ? PreferenceBackup.whyCopiesCannotBeRead() : nil
    }
}
