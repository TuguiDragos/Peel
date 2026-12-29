import AppKit
import PeelCore
import SwiftUI

/// The alert every tool shows when a removal fails for some items: which ones, and why, with a button that
/// fixes the cause when there is one. It also reports the privacy resets worth telling about, the audio drivers that
/// wait for a restart, what stays for an administrator, the background items macOS still starts from the Trash, and the
/// icons that stayed in the Dock, since two alerts cannot be up at once.
struct RemovalFailureAlert: ViewModifier {
    /// How many items the alert lists by path. The rest are only counted, to keep the alert short.
    static let mostListed = 4

    /// The first entries of a list, as many as an alert lists, and then how many items the others are.
    static func firstItems(_ entries: [String]) -> [String] {
        guard entries.count > mostListed else { return entries }
        return entries.prefix(mostListed) + [String(inflecting: "And ^[\(entries.count - mostListed) more item](inflect: true).")]
    }

    /// Apps named in one sentence: the first ones, as many as an alert lists, and then how many the others are.
    static func listed(_ names: [String]) -> String {
        listed(names, atMost: mostListed)
    }

    static func listed(_ names: [String], atMost limit: Int) -> String {
        listed(names, atMost: limit) { String(inflecting: "^[\($0) more app](inflect: true)") }
    }

    /// `items` under their reasons, each reason once and in the order it first comes. With `limit`, at most that many
    /// items in all, taken in turn from each reason so that one with many items hides none of the others, and how many
    /// items are left out.
    static func grouped<Item>(
        _ items: [Item], limit: Int? = mostListed, reason: (Item) -> String
    ) -> (groups: [(reason: String, items: [Item])], more: Int) {
        var reasons: [String] = []
        var byReason: [String: [Item]] = [:]
        for item in items {
            let said = reason(item)
            if byReason[said] == nil { reasons.append(said) }
            byReason[said, default: []].append(item)
        }
        let allowed = min(limit ?? items.count, items.count)
        var shown: [String: Int] = [:]
        var count = 0
        var round = 0
        while count < allowed {
            for said in reasons where count < allowed && byReason[said, default: []].count > round {
                shown[said, default: 0] += 1
                count += 1
            }
            round += 1
        }
        let groups = reasons.compactMap { said in
            shown[said].map { (reason: said, items: Array(byReason[said, default: []].prefix($0))) }
        }
        return (groups, items.count - count)
    }

    /// Paragraphs of `entries` under their reasons, a reason, its items a line each and how many of its items are left
    /// out, and then how many items the reasons not named hold. A reason is given as its words for a number of items:
    /// entries that share the words for one item stand together, under the words for as many items as they are.
    static func underTheirReasons(
        _ entries: [(item: String, reason: (Int) -> String)], limit: Int? = mostListed
    ) -> [String] {
        let (groups, more) = grouped(entries, limit: limit) { $0.reason(1) }
        var unnamed = more
        let paragraphs = groups.map { group in
            let all = entries.count { $0.reason(1) == group.reason }
            let left = all - group.items.count
            unnamed -= left
            let leftOut = left > 0 ? [String(inflecting: "And ^[\(left) more item](inflect: true).")] : []
            return ([group.items[0].reason(all)] + group.items.map(\.item) + leftOut).joined(separator: "\n")
        }
        return unnamed > 0
            ? paragraphs + [String(inflecting: "And ^[\(unnamed) more item](inflect: true).")]
            : paragraphs
    }

    /// Folders named in one sentence, the same way.
    static func listedFolders(_ paths: [String]) -> String {
        listed(paths) { String(inflecting: "^[\($0) more folder](inflect: true)") }
    }

    /// Homebrew formulae named in one sentence, the same way.
    static func listedFormulae(_ names: [String]) -> String {
        listed(names) { String(inflecting: "^[\($0) more formula](inflect: true)") }
    }

    /// Folders and files named in one sentence, the same way.
    static func listedItems(_ paths: [String]) -> String {
        listed(paths) { String(inflecting: "^[\($0) more item](inflect: true)") }
    }

    private static func listed(
        _ names: [String], atMost limit: Int = mostListed, others: (Int) -> String
    ) -> String {
        guard names.count > limit else { return names.formatted(.list(type: .and)) }
        return (names.prefix(limit) + [others(names.count - limit)]).formatted(.list(type: .and))
    }

    @Environment(RemovalOutcome.self) private var outcome
    @Environment(OrphanLibrary.self) private var orphans
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content.alert(Self.title(for: outcome), isPresented: isPresented) {
            if Self.needsAppManagement(outcome) {
                Button("Open System Settings") { SystemSettings.page(AppManagement.settingsURL).open() }
            } else if outcome.putBackFailures.contains(where: { $0.failure == .needsFullDiskAccess }) {
                Button("Open System Settings") { SystemSettings.fullDiskAccess.open() }
            }
            if Self.needsHelper(outcome) {
                Button("Open Peel Settings") { SettingsPane.helper.open(with: openSettings) }
            }
            if !outcome.appsStartingFromTheTrash.isEmpty {
                Button("Open Login Items & Extensions") { SystemSettings.loginItems.open() }
            }
            if Self.needsBackgroundItems(outcome) {
                Button("Open Background Items") { Navigator.shared.requestedTool = .backgroundItems }
            }
            if outcome.leftForAnAdministrator > 0 {
                Button("Open Orphaned Files") {
                    orphans.selection = .forAnAdministrator
                    Navigator.shared.requestedTool = .orphans
                }
            }
            if !outcome.commandsLeft.isEmpty {
                Button(outcome.commandsLeft.count == 1 ? "Copy Command" : "Copy Commands") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.commandsToCopy(for: outcome), forType: .string)
                }
            }
            if Self.offersDetails(for: outcome) {
                Button("Copy Details") { Self.copyDetails(of: outcome) }
            }
            // The alert reports, so Return closes it. Otherwise the first other button would be the default, and Return
            // would copy the details or open Settings.
            Button("OK") {}
                .keyboardShortcut(.defaultAction)
        } message: {
            Text(verbatim: Self.message(for: outcome))
        }
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { !outcome.isEmpty },
            set: { if !$0 { outcome.clear() } }
        )
    }

    static func title(for outcome: RemovalOutcome) -> Text {
        if outcome.historyCouldNotRecord {
            return Text("History couldn’t record this removal.")
        }
        if !outcome.putBackFailures.isEmpty, outcome.failures.isEmpty {
            return Text(verbatim: RestoreFailure.title(stayed: outcome.putBackFailures.count, of: outcome.putBackAsked))
        }
        let jobs = outcome.jobsNotStarted.count + outcome.jobsLeftStopped.count
        if jobs > 0, outcome.failures.isEmpty {
            return Text(verbatim: String(inflecting: "^[\(jobs) job](inflect: true) did not start again."))
        }
        if !outcome.appsStartingFromTheTrash.isEmpty, outcome.failures.isEmpty, outcome.appsToQuit.isEmpty,
           outcome.privacy.isEmpty {
            return outcome.driversAwaitingARestart.isEmpty
                ? Text("Empty the Trash to finish.")
                : Text("Restart your Mac and empty the Trash to finish.")
        }
        if outcome.failures.isEmpty, outcome.appsToQuit.isEmpty, outcome.privacy.isEmpty,
           outcome.driversAwaitingARestart.isEmpty, outcome.leftForAnAdministrator > 0 {
            return Text("Some items stayed for an administrator.")
        }
        if outcome.failures.isEmpty, outcome.appsToQuit.isEmpty, outcome.privacy.isEmpty,
           outcome.driversAwaitingARestart.isEmpty, outcome.appsStartingFromTheTrash.isEmpty,
           !outcome.shellReferences.isEmpty {
            return Text("Your shell files still name what moved.")
        }
        if outcome.failures.isEmpty, outcome.appsToQuit.isEmpty, outcome.privacy.isEmpty,
           outcome.driversAwaitingARestart.isEmpty, outcome.appsStartingFromTheTrash.isEmpty,
           outcome.shellReferences.isEmpty, let icons = outcome.dockIcons {
            return icons.apps.count == 1 ? Text("An icon stayed in the Dock.") : Text("Some icons stayed in the Dock.")
        }
        if Self.hasOnlyCommandsLeft(outcome) {
            return Text(verbatim: Self.runToFinish(outcome))
        }
        if outcome.failures.isEmpty, outcome.appsToQuit.isEmpty, outcome.privacy.isEmpty {
            return Text("Restart your Mac to finish.")
        }
        if outcome.failures.isEmpty, outcome.appsToQuit.isEmpty {
            return outcome.privacy.count == 1 ? Text("Privacy permissions weren’t reset.") : Text("Some privacy permissions weren’t reset.")
        }
        if outcome.movedCount == 0 {
            return Text("Nothing was moved to the Trash.")
        }
        return outcome.failures.count == 1 && outcome.appsToQuit.isEmpty && outcome.keptTheirFiles.isEmpty
            ? Text("An item could not be moved to the Trash.")
            : Text("Some items couldn’t be moved to the Trash.")
    }

    static func message(for outcome: RemovalOutcome) -> String {
        var lines = historyLines(outcome)
            + underTheirReasons(outcome.putBackFailures.map { ($0.url.abbreviatedPath, $0.failure.explanation(for:)) })
            + jobLines(outcome) { Self.listed($0) { String(inflecting: "^[\($0) more job](inflect: true)") } }
            + quitLines(outcome, naming: Self.listed)
            + underTheirReasons(outcome.failures.map { ($0.url.abbreviatedPath, $0.reason.explanation(for:)) })
        lines += keptLines(outcome, naming: Self.listed) + driverLines(outcome) + administratorLines(outcome)
            + shellLines(outcome) { Self.listed($0) { String(inflecting: "^[\($0) more line](inflect: true)") } }
            + appManagementLines(outcome) + privacyLines(outcome, naming: Self.listed)
        lines += trashLines(outcome, naming: Self.listed) + dockLines(outcome, naming: Self.listed)
            + commandLines(outcome, saying: !hasOnlyCommandsLeft(outcome))
        return lines.joined(separator: "\n\n")
    }

    /// True when the commands still to run are all the alert has to tell, so its title says them.
    private static func hasOnlyCommandsLeft(_ outcome: RemovalOutcome) -> Bool {
        !outcome.commandsLeft.isEmpty && outcome.failures.isEmpty && outcome.appsToQuit.isEmpty
            && outcome.privacy.isEmpty && outcome.driversAwaitingARestart.isEmpty
            && outcome.appsStartingFromTheTrash.isEmpty && outcome.leftForAnAdministrator == 0
            && outcome.shellReferences.isEmpty && outcome.dockIcons == nil && !outcome.historyCouldNotRecord
            && outcome.putBackFailures.isEmpty && outcome.jobsNotStarted.isEmpty && outcome.jobsLeftStopped.isEmpty
    }

    /// The jobs a Put Back brought back, or a removal stopped so their app could move, that did not start again.
    private static func jobLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        let back = split(outcome.jobsNotStarted)
        let stopped = split(outcome.jobsLeftStopped)
        var lines = grouped(back.answered, limit: nil) { FixedSentence.translated($0.answer) }.groups.map { group in
            let labels = group.items.map(\.label)
            return labels.count == 1
                ? String(localized: "\(labels[0]) is back, but launchd did not start it again: \(group.reason)")
                : String(localized: "\(naming(labels)) are back, but launchd did not start them again: \(group.reason)")
        }
        if !back.notAsked.isEmpty {
            lines.append(back.notAsked.count == 1
                ? String(localized: "\(back.notAsked[0]) is back, but Peel did not start it again, because macOS did not say whether System Settings allows it to run. To start it, choose View > Background Items, select it, and click Load.")
                : String(localized: "\(naming(back.notAsked)) are back, but Peel did not start them again, because macOS did not say whether System Settings allows them to run. To start one, choose View > Background Items, select it, and click Load."))
        }
        lines += grouped(stopped.answered, limit: nil) { FixedSentence.translated($0.answer) }.groups.map { group in
            let labels = group.items.map(\.label)
            return labels.count == 1
                ? String(localized: "\(labels[0]) was stopped so its app could move, but launchd did not start it again: \(group.reason)")
                : String(localized: "\(naming(labels)) were stopped so their apps could move, but launchd did not start them again: \(group.reason)")
        }
        if !stopped.notAsked.isEmpty {
            lines.append(stopped.notAsked.count == 1
                ? String(localized: "\(stopped.notAsked[0]) was stopped so its app could move, but Peel did not start it again, because macOS did not say whether System Settings allows it to run. To start it, choose View > Background Items, select it, and click Load.")
                : String(localized: "\(naming(stopped.notAsked)) were stopped so their apps could move, but Peel did not start them again, because macOS did not say whether System Settings allows them to run. To start one, choose View > Background Items, select it, and click Load."))
        }
        return lines
    }

    /// The labels of `jobs` with what launchd answered, apart from those Peel did not ask it to start.
    private static func split(
        _ jobs: [JobNotStarted]
    ) -> (answered: [(label: String, answer: String)], notAsked: [String]) {
        var answered: [(label: String, answer: String)] = []
        var notAsked: [String] = []
        for job in jobs {
            switch job.reason {
            case .answered(let answer): answered.append((job.label, answer))
            case .mayRunNotKnown: notAsked.append(job.label)
            }
        }
        return (answered, notAsked)
    }

    private static func runToFinish(_ outcome: RemovalOutcome) -> String {
        outcome.commandsLeft.count == 1
            ? String(localized: "Run this command in Terminal to finish.")
            : String(localized: "Run these commands in Terminal to finish.")
    }

    /// The commands still to run, each after its app's name, under the sentence that says so unless the title does.
    private static func commandLines(_ outcome: RemovalOutcome, saying: Bool) -> [String] {
        guard !outcome.commandsLeft.isEmpty else { return [] }
        let commands = outcome.commandsLeft.flatMap { [String(localized: "\($0.app): \($0.command)")] + $0.deletes }
        return (saying ? [runToFinish(outcome)] : []) + commands
    }

    private static func historyLines(_ outcome: RemovalOutcome) -> [String] {
        guard outcome.historyCouldNotRecord else { return [] }
        return [String(localized: "What moved is in the Trash, and History lists it once History can be written again. Until then, drag it out of the Trash in Finder if you need it.")]
    }

    private static func administratorLines(_ outcome: RemovalOutcome) -> [String] {
        let count = outcome.leftForAnAdministrator
        guard count > 0 else { return [] }
        return count == 1
            ? [String(localized: "One item stayed because only an administrator can move it, and the Peel helper cannot. Orphaned Files lists it under Needs an Administrator, with how to remove it.")]
            : [String(inflecting: "^[\(count) item](inflect: true) stayed because only an administrator can move them, and the Peel helper cannot. Orphaned Files lists them under Needs an Administrator, with how to remove them.")]
    }

    /// One line for the shell startup files that still name what moved: the person edits them, Peel never does.
    private static func shellLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        let references = outcome.shellReferences
        guard !references.isEmpty else { return [] }
        let places = references.map { String(localized: "\($0.file.abbreviatedPath), line \($0.line)") }
        return [String(localized: "Your shell startup files still name what moved, at \(naming(places)). If a new Terminal window shows an error, remove or change those lines: Peel reads these files and never changes them.")]
    }

    private static func driverLines(_ outcome: RemovalOutcome) -> [String] {
        let drivers = outcome.driversAwaitingARestart
        guard !drivers.isEmpty else { return [] }
        let names = drivers.formatted(.list(type: .and))
        return drivers.count == 1
            ? [String(localized: "macOS keeps the audio driver \(names) running until you restart your Mac.")]
            : [String(localized: "macOS keeps the audio drivers \(names) running until you restart your Mac.")]
    }

    /// One line for the apps whose background items macOS still starts from the Trash at each login.
    private static func trashLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        let apps = outcome.appsStartingFromTheTrash
        guard !apps.isEmpty else { return [] }
        let names = naming(apps)
        return [String(localized: "macOS still starts the background items of \(names) from the Trash each time you log in, until you empty the Trash.")]
    }

    /// One line for the apps whose icons stayed in the Dock, and why.
    private static func dockLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        guard let icons = outcome.dockIcons else { return [] }
        let names = naming(icons.apps)
        return switch icons.reason {
        case .notRemembered:
            [String(localized: "The Dock still shows \(names): Peel takes an icon out only once it has saved where to put it back, and it could not save that.")]
        case .notSaved: [String(localized: "The Dock still shows \(names): macOS did not save the change to the Dock.")]
        }
    }

    /// The apps that stayed, since their files, which wait for them, stayed too and are not listed.
    private static func keptLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        let apps = outcome.keptTheirFiles
        return switch apps.count {
        case 0: []
        case 1: [String(localized: "\(apps[0]) stayed, and so did its files.")]
        default: [String(localized: "\(naming(apps)) stayed, and so did their files.")]
        }
    }

    private static func appManagementLines(_ outcome: RemovalOutcome) -> [String] {
        guard movesNeedAppManagement(outcome) else { return [] }
        return [String(localized: "If Peel isn’t allowed under App Management, macOS won’t let it move another developer’s app to the Trash.")]
    }

    /// Offered for a failure, whose full path the alert shortens, for a command left to run, and wherever the alert
    /// names only the first entries of a list, so every name it leaves out can still be read.
    /// Copy Command copies what the alert says when the commands to run are all it has to tell.
    static func offersDetails(for outcome: RemovalOutcome) -> Bool {
        guard !hasOnlyCommandsLeft(outcome) else { return false }
        return !outcome.failures.isEmpty || !outcome.putBackFailures.isEmpty
            || message(for: outcome) != details(for: outcome)
    }

    /// What Copy Command copies: each command as it is run, one to a line, ready to paste into Terminal. The alert
    /// breaks a long command where AppKit breaks lines, after a hyphen too, so a command read off it can be mistyped.
    static func commandsToCopy(for outcome: RemovalOutcome) -> String {
        outcome.commandsLeft.map(\.command).joined(separator: "\n")
    }

    /// Copies every item with its full path, since the alert lists only the first few and its text can't be
    /// selected.
    private static func copyDetails(of outcome: RemovalOutcome) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(details(for: outcome), forType: .string)
    }

    static func details(for outcome: RemovalOutcome) -> String {
        let all: ([String]) -> String = { $0.formatted(.list(type: .and)) }
        var lines = historyLines(outcome)
            + underTheirReasons(
                outcome.putBackFailures.map { ($0.url.fullPath, $0.failure.explanation(for:)) }, limit: nil
            )
            + jobLines(outcome, naming: all) + quitLines(outcome, naming: all)
            + underTheirReasons(outcome.failures.map { ($0.url.fullPath, $0.reason.explanation(for:)) }, limit: nil)
            + keptLines(outcome, naming: all) + driverLines(outcome) + administratorLines(outcome)
            + shellLines(outcome, naming: all) + appManagementLines(outcome) + privacyLines(outcome, naming: all)
        lines += trashLines(outcome, naming: all) + dockLines(outcome, naming: all)
            + commandLines(outcome, saying: true)
        return lines.joined(separator: "\n\n")
    }

    /// The apps whose tools kept what was selected for them, since the apps were open.
    private static func quitLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        let apps = outcome.appsToQuit
        return switch apps.count {
        case 0: []
        case 1: [String(localized: "Quit \(apps[0]) before removing its files.")]
        default: [String(localized: "Quit \(naming(apps)) before removing their files.")]
        }
    }

    /// The apps macOS didn't recognize in one line, since one reason covers them all, the apps reset in another, and
    /// the others under each reason they weren't reset. When a single failed reset is all there is to report, the
    /// title already says so, and its line gives only the reason.
    private static func privacyLines(_ outcome: RemovalOutcome, naming: ([String]) -> String) -> [String] {
        let unrecognized = outcome.privacy.filter { $0.result == .notKnownToTheSystem }.map(\.app)
        let together: [String] = switch unrecognized.count {
        case 0: []
        case 1: [String(localized: "macOS did not recognize \(unrecognized[0]), so its privacy permissions were not reset. If it has access to anything, such as the camera, you can turn it off in System Settings > Privacy & Security.")]
        default: [String(localized: "macOS did not recognize \(naming(unrecognized)), so their privacy permissions were not reset. If they have access to anything, such as the camera, you can turn it off in System Settings > Privacy & Security.")]
        }
        let others = outcome.privacy.filter { $0.result != .notKnownToTheSystem }
        if outcome.failures.isEmpty, outcome.privacy.count == 1, let problem = others.first?.result.explanation {
            return [problem]
        }
        let reset = others.filter { $0.result.explanation == nil }.map(\.app)
        let resetLines: [String] = switch reset.count {
        case 0: []
        case 1: [String(localized: "\(reset[0])’s privacy permissions were reset before the move.")]
        default: [String(localized: "The privacy permissions of \(naming(reset)) were reset before the move.")]
        }
        let failed = others.compactMap { privacy in privacy.result.explanation.map { (app: privacy.app, problem: $0) } }
        return together + resetLines + grouped(failed, limit: nil, reason: \.problem).groups.map { group in
            let apps = group.items.map(\.app)
            return apps.count == 1
                ? String(localized: "\(apps[0])’s privacy permissions weren’t reset. \(group.reason)")
                : String(localized: "The privacy permissions of \(naming(apps)) were not reset. \(group.reason)")
        }
    }

    /// True when App Management kept an app from moving (`AppManagement.refused`) or from going back, which the user
    /// can allow in System Settings.
    private static func needsAppManagement(_ outcome: RemovalOutcome) -> Bool {
        movesNeedAppManagement(outcome) || outcome.putBackFailures.contains { $0.failure == .needsAppManagement }
    }

    private static func movesNeedAppManagement(_ outcome: RemovalOutcome) -> Bool {
        outcome.failures.contains(where: AppManagement.refused)
    }

    /// Whether a job holds something that didn't move, which Background Items can stop.
    static func needsBackgroundItems(_ outcome: RemovalOutcome) -> Bool {
        outcome.failures.contains { failure in
            switch failure.reason {
            case .heldOpenByAJob, .heldByAnotherAccount: true
            default: false
            }
        }
    }

    private static func needsHelper(_ outcome: RemovalOutcome) -> Bool {
        outcome.failures.contains { $0.reason == .needsHelper }
            || outcome.putBackFailures.contains { $0.failure == .needsHelper }
    }
}

extension View {
    func removalFailureAlert() -> some View {
        modifier(RemovalFailureAlert())
    }
}
