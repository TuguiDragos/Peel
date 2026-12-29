import SwiftUI

extension View {
    /// The alerts that quit a cask's apps before Homebrew upgrades or uninstalls it, as an app's page does before a
    /// removal.
    func quitBeforeHomebrew(_ quitting: QuitBeforeRemoving, upgrading: Bool) -> some View {
        let (names, several) = (quitting.names, quitting.namesSeveral)
        return alert(
            Text(HomebrewQuitQuestion.title(names: names, several: several, upgrading: upgrading)),
            isPresented: Bindable(quitting).isAsking
        ) {
            Button(several ? "Quit Apps" : "Quit \(names)") { quitting.quit() }
            Button("Cancel", role: .cancel) { quitting.giveUp() }
        } message: {
            Text(verbatim: HomebrewQuitQuestion.text(names: names, several: several, upgrading: upgrading))
        }
        .forceQuitOffer(quitting)
    }
}

enum HomebrewQuitQuestion {
    static func title(names: String, several: Bool, upgrading: Bool) -> LocalizedStringResource {
        if several {
            return upgrading ? "Quit these apps before upgrading." : "Quit these apps before uninstalling."
        }
        return upgrading ? "Quit \(names) before upgrading." : "Quit \(names) before uninstalling."
    }

    static func text(names: String, several: Bool, upgrading: Bool) -> String {
        let reason = String(localized: reason(several: several, upgrading: upgrading))
        return several ? "\(names)\n\n\(reason)" : reason
    }

    static func reason(several: Bool, upgrading: Bool) -> LocalizedStringResource {
        if several {
            return upgrading
                ? "Homebrew replaces what it upgrades, even while it runs, so Peel quits these apps first and opens them again once Homebrew is done."
                : "Homebrew deletes what it uninstalls, even while it runs, so Peel quits these apps first."
        }
        return upgrading
            ? "Homebrew replaces what it upgrades, even while it runs, so Peel quits it first and opens it again once Homebrew is done."
            : "Homebrew deletes what it uninstalls, even while it runs, so Peel quits it first."
    }
}
