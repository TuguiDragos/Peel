import PeelCore
import SwiftUI

/// Opens a maker's uninstaller once its signature is read again whole and holds, and says why when it doesn't.
struct OpenUninstallerButton: View {
    let uninstaller: URL
    /// The team that signs the app the uninstaller removes.
    let team: String?
    @Environment(\.windowAlerts) private var alerts
    @State private var isChecking = false

    var body: some View {
        Button("Open Uninstaller") {
            isChecking = true
            Task {
                if let why = await Self.open(uninstaller, signedBy: team) {
                    alerts.tell(.init(title: Text("Peel did not open the uninstaller"), message: why))
                }
                isChecking = false
            }
        }
        .disabled(isChecking)
    }

    /// Opens the uninstaller, or says why it didn't.
    private static func open(_ uninstaller: URL, signedBy team: String?) async -> Text? {
        switch await VendorRemoval.opening(uninstaller, signedBy: team) {
        case .gone:
            return Text("It is no longer on this Mac.")
        case .notVouchedFor:
            return Text("It changed after its maker signed it, so Peel cannot vouch for it.")
        case .allowed:
            do {
                _ = try await NSWorkspace.shared.openApplication(
                    at: uninstaller, configuration: NSWorkspace.OpenConfiguration()
                )
                return nil
            } catch {
                return Text(verbatim: error.localizedDescription)
            }
        }
    }
}

/// Opens a new Terminal window at the home folder, where a command is pasted, and says why when it can't.
struct OpenTerminalButton: View {
    @Environment(\.windowAlerts) private var alerts

    var body: some View {
        Button("Open Terminal") {
            let isTerminalOpen = TerminalSettings().isTerminalOpen
            Task {
                do {
                    try await TerminalLibrary.openNewWindow(isTerminalOpen: isTerminalOpen)
                } catch {
                    alerts.tell(.init(
                        title: Text("Peel could not open Terminal"), message: Text(verbatim: error.localizedDescription)
                    ))
                }
            }
        }
    }
}

/// Opens an app whose own window holds its maker's uninstall step, and says why when it can't.
struct OpenAppButton: View {
    let app: URL
    let name: String
    @Environment(\.windowAlerts) private var alerts

    /// What VoiceOver calls it: the words it shows, which Voice Control goes by, then the app.
    static func spokenName(of name: String) -> String {
        String(localized: "\(String(localized: "Open App")): \(name)")
    }

    var body: some View {
        Button("Open App") {
            Task {
                do {
                    _ = try await NSWorkspace.shared.openApplication(
                        at: app, configuration: NSWorkspace.OpenConfiguration()
                    )
                } catch {
                    alerts.tell(.init(
                        title: Text("Peel could not open \(name)"), message: Text(verbatim: error.localizedDescription)
                    ))
                }
            }
        }
        .accessibilityLabel(Text(verbatim: Self.spokenName(of: name)))
    }
}
