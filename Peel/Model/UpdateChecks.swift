import Foundation
import PeelCore

/// Whether Check for app updates is on. It follows the setting as it changes, from either pane of Settings or from a
/// profile, so what shows updates changes at once.
@Observable
final class UpdateChecks: NSObject {
    @ObservationIgnored private let defaults: UserDefaults
    private var revision = 0

    var isOn: Bool {
        _ = revision
        return defaults.isOn(SettingsKey.checksForAppUpdates, whenNeverSet: true)
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        super.init()
        defaults.addObserver(self, forKeyPath: SettingsKey.checksForAppUpdates, context: nil)
    }

    isolated deinit {
        defaults.removeObserver(self, forKeyPath: SettingsKey.checksForAppUpdates)
    }

    nonisolated override func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?,
        context: UnsafeMutableRawPointer?
    ) {
        Task { @MainActor in self.revision += 1 }
    }
}
