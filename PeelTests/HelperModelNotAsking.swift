@testable import Peel
import PeelCore

extension HelperModel {
    /// A model of a helper that isn't installed, whose checks ask neither macOS nor the helper.
    static func notAsking() -> HelperModel {
        HelperModel(status: .notRegistered, reading: {
            Reading(status: .notRegistered, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false)
        })
    }

    /// A model of a helper that is installed and answers, read without asking macOS or the helper.
    static func answering() -> HelperModel {
        HelperModel(status: .enabled, reading: {
            Reading(status: .enabled, isAdministrator: true, isResponding: true, isRegisteredByAnotherCopy: false)
        })
    }
}

/// The status a test gives its helper models, which their checks read as it is then.
final class StatusOfAHelper {
    var value: PrivilegedHelper.Status

    init(_ value: PrivilegedHelper.Status) {
        self.value = value
    }

    func helper() -> HelperModel {
        HelperModel(status: value, reading: { [self] in
            .init(
                status: value, isAdministrator: true, isResponding: value == .enabled ? true : nil,
                isRegisteredByAnotherCopy: false
            )
        })
    }
}
