import SwiftUI

/// The alert that says why a change of the helper failed, shown only in the window that asked for the change.
enum HelperFailureAlert {
    static func alert(for failure: HelperModel.Failure?) -> WindowAlerts.Alert? {
        failure.map { WindowAlerts.Alert(title: title(after: $0.action), message: Text(verbatim: $0.reason)) }
    }

    private static func title(after action: HelperModel.Action) -> Text {
        switch action {
        case .install: Text("The Peel helper could not be installed.")
        case .repair: Text("The Peel helper could not be repaired.")
        case .uninstall: Text("The Peel helper could not be uninstalled.")
        }
    }
}
