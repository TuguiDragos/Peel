import PeelCore
import SwiftUI

/// The note on the page of a security or management agent or a VPN, or of such an uninstaller: its maker's own
/// uninstaller removes it whole, so Peel leaves it and its files where they are and offers the maker's step and
/// instructions. In a list it draws no row line under its box, as every notice there does.
struct MakersUninstallerNotice: View {
    @Environment(HelperModel.self) private var helper
    let app: String
    let uninstaller: MakersUninstaller
    /// The page's own words for why Peel leaves it, in place of the app page's, as on a job's page.
    var saying: Text?
    var isForWhatIsLeft = false
    @State private var whyNotCopied: LocalizedStringResource?

    var body: some View {
        Notice(
            title: Text(Self.title(of: uninstaller, isForWhatIsLeft: isForWhatIsLeft)), detail: explanation,
            kind: .note, step: Self.warning(of: uninstaller),
            link: (uninstaller.instructions, String(localized: "Instructions from \(uninstaller.maker)"))
        ) {
            ForEach(Self.actions(for: uninstaller), id: \.self) { action in
                switch action {
                case .openUninstaller(let url):
                    OpenUninstallerButton(uninstaller: url, team: uninstaller.team)
                case .copyCommand(let command, nil):
                    CopyButton(text: command, title: "Copy Command")
                case .copyCommand(let command, let app?):
                    CopyButton(text: command, title: "Copy Command", onlyIf: { await mayCopy(whatRunsAScriptIn: app) })
                        .alert(
                            "Peel did not copy the command",
                            isPresented: Binding(get: { whyNotCopied != nil }, set: { if !$0 { whyNotCopied = nil } })
                        ) {
                            Button("OK") {}
                        } message: {
                            whyNotCopied.map { Text($0) }
                        }
                case .openTerminal:
                    OpenTerminalButton()
                case .openApp(let url):
                    OpenAppButton(app: url, name: app)
                case .openWebsite(let url):
                    Link("Open Website", destination: url)
                }
            }
        }
        .listRowSeparator(.hidden)
    }

    /// Reads the whole signature of the app again, since a program can have changed the script after Peel read it.
    private func mayCopy(whatRunsAScriptIn app: URL) async -> Bool {
        whyNotCopied = switch await VendorRemoval.opening(app, signedBy: uninstaller.team) {
        case .allowed: nil
        case .gone: Self.isNotOnTheMac(uninstaller.maker)
        case .notVouchedFor: Self.isNotTrusted(uninstaller.maker)
        }
        return whyNotCopied == nil
    }

    /// A button of the note, by the step it takes.
    enum Action: Hashable {
        case openUninstaller(URL)
        case copyCommand(String, runningAScriptIn: URL? = nil)
        case openTerminal
        case openApp(URL)
        case openWebsite(URL)
    }

    /// The buttons for `uninstaller`'s step: what is on the Mac opens, a command is copied for Terminal, and any other
    /// step leads to its maker's page.
    static func actions(for uninstaller: MakersUninstaller) -> [Action] {
        let step: [Action] = switch uninstaller.step {
        case .command(let command):
            [.copyCommand(command, runningAScriptIn: uninstaller.appOfItsScript), .openTerminal]
        case .uninstaller(let url): [.openUninstaller(url)]
        case .inTheApp(let url), .bootScriptsInTheApp(let url, _): [.openApp(url)]
        case .onItsDiskImage, .fromTheMakersPage, .notOnTheMac, .notTrusted: [.openWebsite(uninstaller.instructions)]
        }
        return step + (uninstaller.thenTakingOffHomebrew.map { [.copyCommand($0)] } ?? [])
    }

    /// What the step deletes for good, as its maker warns, said under the title before its command.
    static func warning(of uninstaller: MakersUninstaller) -> LocalizedStringResource? {
        guard !uninstaller.deletesForGood.isEmpty else { return nil }
        let places = uninstaller.deletesForGood.map { URL(filePath: $0).abbreviatedPath.keptWhole }
            .formatted(.list(type: .and))
        return "This step deletes everything in \(places) for good, so back up what you keep there first."
    }

    static func title(of uninstaller: MakersUninstaller, isForWhatIsLeft: Bool) -> LocalizedStringResource {
        if uninstaller.removedByHomebrew { return "Uninstall it with Homebrew" }
        if isForWhatIsLeft { return "Use the uninstaller from its maker" }
        return uninstaller.removes == nil ? "Use its own uninstaller" : "This app is an uninstaller"
    }

    /// What to do, as the maker's step says it: the first sentence of the circled i.
    static func step(of uninstaller: MakersUninstaller, isForWhatIsLeft: Bool) -> LocalizedStringResource? {
        switch uninstaller.step {
        case .command: "Copy the command, paste it into Terminal, and press Return."
        case .uninstaller:
            if uninstaller.removes != nil { nil } else if isForWhatIsLeft {
                "Its maker offers an uninstaller that removes what the app left."
            } else {
                "Its uninstaller removes the app and everything it keeps in the system."
            }
        case .inTheApp: "Open the app and follow the steps its maker gives."
        case .bootScriptsInTheApp(_, let section):
            "Open the app, choose \(section), and remove the scripts it runs when the Mac starts up. Peel then moves the app like any other."
        case .onItsDiskImage: "Its uninstaller is on the disk image the app came on."
        case .fromTheMakersPage: "Its maker offers the uninstaller on its website."
        case .notOnTheMac: isNotOnTheMac(uninstaller.maker)
        case .notTrusted: isNotTrusted(uninstaller.maker)
        }
    }

    private static func isNotOnTheMac(_ maker: String) -> LocalizedStringResource {
        "The uninstaller \(maker) names is not on this Mac, so follow the instructions from \(maker)."
    }

    private static func isNotTrusted(_ maker: String) -> LocalizedStringResource {
        "Peel cannot vouch for the uninstaller on this Mac, since programs not made by \(maker) could have changed it, so follow the instructions from \(maker)."
    }

    static func whatElseGoes(with uninstaller: MakersUninstaller) -> LocalizedStringResource {
        uninstaller.removedByHomebrew
            ? "Homebrew installed the product and removes what the product put on this Mac, which may not all be listed here."
            : "The step from \(uninstaller.maker) also removes what the product put in the system, which may not all be listed here."
    }

    /// The step, what a command run with `sudo` asks for, and why Peel leaves it where it is.
    private var explanation: Text {
        var sentences = [Self.step(of: uninstaller, isForWhatIsLeft: isForWhatIsLeft).map { Text($0) }]
        if case .command(let command) = uninstaller.step, AdministratorCommand.runsWithSudo(command) {
            sentences.append(helper.isAdministrator ? Text("It asks for an administrator password.") : AdministratorCommand.note)
        }
        sentences.append(saying ?? said)
        sentences.append(uninstaller.thenTakingOffHomebrew.map {
            Text("Homebrew installed it, so once that is done, run `\($0)` to take it off the list of what Homebrew installed.")
        })
        sentences.append(uninstaller.changedSetting.map(Self.chooseAgain))
        let parts = sentences.compactMap(\.self)
        return parts.dropFirst().reduce(parts[0]) { Text("\($0)\n\n\($1)") }
    }

    /// The setting of macOS to choose again once the app is gone, as its maker asked to change it for the app. It names
    /// no app, since a job or a group of what an app left may know only its maker.
    private static func chooseAgain(_ setting: ChangedSetting) -> Text {
        switch setting {
        case .timeMachineBacksUpManually:
            Text("If you set Time Machine to back up manually, as the app asks, it backs up only when you ask once the app is gone. To have it back up on its own again, choose a Backup Frequency in System Settings > General > Time Machine > Options.")
        }
    }

    private var said: Text {
        guard !isForWhatIsLeft else { return Text(Self.whatElseGoes(with: uninstaller)) }
        let why = if uninstaller.removedByHomebrew {
            Text("Homebrew installed it and removes it together with what came with it, which a move would leave behind.")
        } else if let product = uninstaller.removes {
            Text("\(uninstaller.maker) documents removing \(product) by opening this app, which then removes itself too. Moving only this app would leave \(product) behind, so Peel leaves it for you to open.")
        } else {
            Text("Peel leaves it where it is, since a move would leave behind what it keeps in the system.")
        }
        guard let left = uninstaller.leftBehind else { return why }
        return [left.whatStays(after: app), left.step].reduce(why) { Text("\($0)\n\n\($1)") }
    }
}
