import PeelCore
import SwiftUI

/// A command an app's removal leaves to the person, with the sentence that says when and why to run it.
struct CommandToRun: Identifiable {
    let app: String
    let said: Text
    let command: String
    /// True for one still to run once the app is gone, which the alert after the move gives again.
    let isForAfterwards: Bool
    var isInsteadOfTheMove = false
    /// What more there is to know, in the circled i beside `said`.
    var more: Text?
    /// What of the person's the command deletes, which `said` ends with and the alert says again.
    var deletes: [LocalizedStringResource] = []

    var id: String { "\(app)\n\(command)" }

    var left: RemovalOutcome.CommandLeft {
        .init(app: app, command: command, deletes: deletes.map { String(localized: $0) })
    }

    /// The commands of `app` going, in the order its page lists them: the step for its root certificate,
    /// `first`, what it leaves in the system, and Homebrew's uninstall for `cask`, which is nil while Homebrew's
    /// record of the app goes with it. `naming`, as several apps' page names the app, goes before Homebrew's
    /// sentence, which doesn't say which app it is.
    static func of(
        _ app: InstalledApp, first: CommandToRunFirst?, leftInTheSystem: LeftInTheSystem?, cask: HomebrewPackage?,
        folders: [FolderHomebrewDeletes] = [], brew: String, isAdministrator: Bool, naming: String? = nil,
        uninstallsItself: UninstallsItself? = nil
    ) -> [CommandToRun] {
        let name = naming ?? app.name
        var commands: [CommandToRun] = []
        if let uninstallsItself, case .logsOut(let command?) = uninstallsItself.uninstaller {
            commands.append(CommandToRun(
                app: name, said: Text("\(app.name) removes itself once it leaves Applications."), command: command,
                isForAfterwards: false, isInsteadOfTheMove: true, more: uninstallsItself.warning
            ))
        }
        if let root = TrustedRoot.of(app), case .command(let command) = root.step {
            let stays = Text("\(app.name)’s root certificate stays trusted on this Mac after the app goes.")
            commands.append(CommandToRun(
                app: name, said: Text("\(stays)\n\n\(Text(TrustedRoot.stepAboveItsCommand))"), command: command,
                isForAfterwards: false
            ))
        }
        if let first {
            let said = Text(first.noteAboveItsCommand(for: app.name))
            commands.append(CommandToRun(
                app: name,
                said: AdministratorCommand.needsAnAdministrator(first.command, isAdministrator: isAdministrator)
                    ? Text("\(said)\n\n\(AdministratorCommand.note)") : said,
                command: first.command,
                isForAfterwards: false
            ))
        }
        if let left = leftInTheSystem {
            commands.append(leaving(left, app: app, naming: name, isAdministrator: isAdministrator))
        }
        if let cask {
            let said = Text(homebrewKeepsListingIt), deletes = folders.flatMap(\.whatHomebrewDoes)
            commands.append(CommandToRun(
                app: name,
                said: deletes.reduce(naming.map { Text("\($0): \(said)") } ?? said) { Text("\($0)\n\n\(Text($1))") },
                command: takingOffHomebrewsList(cask, brew: brew), isForAfterwards: true, deletes: deletes
            ))
        }
        return commands
    }

    /// The commands of `app` when `uninstaller`, its maker's, removes it: what that uninstaller leaves in the system.
    static func of(
        _ app: InstalledApp, removedBy uninstaller: MakersUninstaller, isAdministrator: Bool
    ) -> [CommandToRun] {
        uninstaller.leftBehind.map { [leaving($0, app: app, naming: app.name, isAdministrator: isAdministrator)] } ?? []
    }

    private static func leaving(
        _ left: LeftInTheSystem, app: InstalledApp, naming name: String, isAdministrator: Bool
    ) -> CommandToRun {
        let said = left.whatStays(after: app.name)
        return CommandToRun(
            app: name,
            said: AdministratorCommand.needsAnAdministrator(left.command, isAdministrator: isAdministrator)
                ? Text("\(said)\n\n\(AdministratorCommand.note)") : said,
            command: left.command,
            isForAfterwards: true
        )
    }

    /// Homebrew's record of a cask whose app Peel moved, said above the command that takes the app off its list.
    static let homebrewKeepsListingIt: LocalizedStringResource = "Homebrew installed this app and will keep listing it as installed. To take it off that list, run this command. Homebrew then carries out the uninstall steps the cask defines, which can delete files for good."

    /// `brew` is the word that runs that Homebrew in Terminal (`Homebrew.wordForTerminal`).
    private static func takingOffHomebrewsList(_ cask: HomebrewPackage, brew: String) -> String {
        "\(brew) uninstall --cask \(Homebrew.lastWord(naming: cask.name))"
    }
}

struct ToKnowFirstSection: View {
    let notes: [Text]

    var body: some View {
        if !notes.isEmpty {
            Section {
                ForEach(notes.indices, id: \.self) { index in
                    notes[index]
                        .barInSkeleton()
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 6)
                .listRowSeparator(.hidden)
            } header: {
                Text("What to Know Before They Go")
            }
        }
    }
}

/// The commands an app's removal leaves to the person, each with a way to copy it, since the words of the question
/// before the move can't be selected.
struct CommandsToRunSection: View {
    let commands: [CommandToRun]

    var body: some View {
        if !commands.isEmpty {
            Section {
                ForEach(commands) { command in
                    CommandToRunRow(command: command)
                }
                // More room between two commands than between a command and its sentence.
                .padding(.vertical, 6)
                .listRowSeparator(.hidden)
            } header: {
                heading(
                    "Commands to Run",
                    "Peel never runs these itself. Copy each one and run it in Terminal, before the app goes or after, as its sentence says."
                )
            }
        }
    }
}

/// The sentence, then the command alone on the line under it, with Copy beside it.
struct CommandToRunRow: View {
    let command: CommandToRun

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                command.said
                    .barInSkeleton()
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let more = command.more {
                    InfoNote(name: command.app, detail: more).beside(.callout)
                }
            }
            CopyableLines(caption: nil, lines: [command.command])
        }
    }
}
