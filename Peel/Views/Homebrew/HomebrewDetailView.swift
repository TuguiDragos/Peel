import PeelCore
import SwiftUI

struct HomebrewDetailView: View {
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(HelperModel.self) private var helper
    @Environment(AppLibrary.self) private var library
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(PeelUpdater.self) private var updater
    @State private var isConfirmingUninstall = false
    /// What uses this package, read when Uninstall is pressed.
    @State private var inUse: PackageInUse?
    @State private var leftInTheSystem: LeftInTheSystem?
    @State private var commandToRunFirst: CommandToRunFirst?
    @State private var deletesForGood = HomebrewPackage.DeletedForGood()
    @State private var isConfirmingUpgrade = false
    @State private var casksToForget: [HomebrewPackage]?
    /// What macOS said of the system extensions the cask's apps carry, with the apps it was asked about.
    @State private var extensionsAnswer: (apps: [URL], removedElsewhere: RemovedElsewhere?)?
    let package: HomebrewPackage

    static let dependencyNote: LocalizedStringResource = "Homebrew installed this for another package, not because you asked for it."
    static let packagesGoneNote: LocalizedStringResource = "Its packages were uninstalled, or their receipts forgotten. If nothing of it is left, Forget Cask moves its Homebrew receipt to the Trash, and History can put it back."
    /// A button of the note on an upgrade that was stopped.
    enum StoppedUpgradeAction: Hashable {
        case copyReinstallCommand(String)
        case openTerminal
    }

    static func stoppedUpgradeActions(reinstalling command: String) -> [StoppedUpgradeAction] {
        [.copyReinstallCommand(command), .openTerminal]
    }

    static let stoppedMidUpgradeNote: LocalizedStringResource = "Its app is still in a Homebrew folder. Reinstalling the cask in Terminal puts it back."
    /// Why Homebrew offers no newer version of a package from a tap it does not trust, and how to trust it. Attributed,
    /// so the command between backticks is drawn as code, which `Text` does not do for a plain string.
    static func untrustedTapNote(of kind: HomebrewPackage.Kind, tap: String, word: String) -> AttributedString {
        switch kind {
        case .cask:
            AttributedString(localized: "Homebrew reads a tap only once you trust it, so it knows only what it recorded when it installed this cask and cannot tell whether a newer version is out. Trusting the cask alone lets Homebrew read it. `\(word) trust \(tap)` would trust every package in the tap.")
        case .formula:
            AttributedString(localized: "Homebrew reads a tap only once you trust it, so it leaves this formula out of its own list and cannot tell whether a newer version is out. Trusting the formula alone lets Homebrew read it. `\(word) trust \(tap)` would trust every package in the tap.")
        }
    }

    static func pinnedNote(unpinning command: String) -> AttributedString {
        AttributedString(localized: "Homebrew neither upgrades nor uninstalls a pinned package. `\(command)` lets it do both again.")
    }

    static let unreadNote: LocalizedStringResource = "Homebrew leaves this formula out of its own list and cannot tell whether a newer version is out. What you see here is what Homebrew recorded when it installed it."

    /// What the badge of a cask outdated by its bundle says. Homebrew goes by the bundle whether the app left it behind
    /// when it updated itself or replaced it, so the sentence holds for both.
    static func bundleNote(latest: String) -> String {
        String(localized: "Homebrew counts this app as outdated by the version in its bundle, not by the version Homebrew installed. Upgrade installs \(latest) from Homebrew again.")
    }

    static let appGoneNote: LocalizedStringResource = "Its app is no longer where Homebrew put it, so Homebrew cannot upgrade it. Forget Cask moves its Homebrew receipt to the Trash, so Homebrew stops listing it, and History can put it back."

    static let peelUpdatesItself: LocalizedStringResource = "Peel updates itself, so it is not upgraded from here: Homebrew would have to quit Peel first."

    var body: some View {
        Form {
            Section {
                HStack(spacing: 18) {
                    Image(systemName: package.kind == .cask ? "macwindow" : "terminal")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                        .frame(width: 56, height: 56)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: package.name)
                            .pageTitle()
                            .textSelection(.enabled)
                            .help(Text(verbatim: package.name))
                        if let summary = package.summary {
                            Text(verbatim: summary)
                                .foregroundStyle(.secondary)
                        }
                        FlowLayout(spacing: 6) {
                            Badge(title: Text(package.kind == .cask ? "Cask" : "Formula"), systemImage: "mug")
                            if let version = package.installedVersion {
                                Badge(title: Text("Version \(version)"), systemImage: "number")
                            }
                            if homebrew.waitsForAnUpgrade(package), let latest = package.latestVersion {
                                Badge(title: Text("Update available: \(latest)"), systemImage: "arrow.down.circle", tint: .accentColor)
                                if let bundle = package.outdatedFrom, bundle != package.installedVersion {
                                    NoteBadge(
                                        title: Text("Bundle \(bundle)"), systemImage: "shippingbox",
                                        name: String(localized: "Bundle \(bundle)"),
                                        detail: Text(Self.bundleNote(latest: latest))
                                    )
                                }
                            }
                            if let advisory {
                                Badge(
                                    title: Text("^[\(advisory.vulnerabilities.count) known vulnerability](inflect: true)"),
                                    systemImage: advisory.highestSeverity.symbol,
                                    tint: advisory.highestSeverity.color
                                )
                            }
                            if package.isPinned {
                                Badge(title: Text("Pinned"), systemImage: "pin")
                            }
                            if !package.isInstalledOnRequest {
                                NoteBadge(
                                    title: Text("Dependency"), systemImage: "link",
                                    name: String(localized: "Dependency"),
                                    detail: Text(Self.dependencyNote)
                                )
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
            }

            if let retirement = package.retirement {
                Notice(
                    title: retirement.title,
                    detail: retirement.explanation(now: .now),
                    kind: .caution,
                    systemImage: "exclamationmark.triangle.fill"
                ) {}
            }

            if package.isMissingWhatItInstalled, !package.isMissingItsApps {
                Notice(
                    title: Text("macOS has no receipt for its packages"),
                    detail: Text(Self.packagesGoneNote),
                    kind: .note
                ) {}
            } else if package.isStoppedMidUpgrade {
                Notice(
                    title: Text("The upgrade was stopped"),
                    detail: Text(Self.stoppedMidUpgradeNote),
                    kind: .caution
                ) {
                    let command = "\(homebrew.wordForTerminal) reinstall --cask "
                        + Homebrew.lastWord(naming: package.fullName)
                    ForEach(Self.stoppedUpgradeActions(reinstalling: command), id: \.self) { action in
                        switch action {
                        case .copyReinstallCommand(let command):
                            CopyButton(text: command, title: "Copy Reinstall Command")
                        case .openTerminal:
                            OpenTerminalButton()
                        }
                    }
                }
            } else if package.isMissingWhatItInstalled {
                Notice(
                    title: Text("The app is already gone"),
                    detail: Text(Self.appGoneNote),
                    kind: .note
                ) {}
            }

            if package.isPinned {
                let command = "\(homebrew.wordForTerminal) unpin \(package.kind.option) "
                    + Homebrew.lastWord(naming: package.fullName)
                Notice(
                    title: Text("Homebrew keeps this package pinned"),
                    detail: Text(Self.pinnedNote(unpinning: command)),
                    kind: .note
                ) {
                    CopyButton(text: command, title: "Copy Unpin Command")
                }
            }

            if let tap = package.untrustedTap {
                Notice(
                    title: Text("Homebrew does not trust the tap \(tap)"),
                    detail: Text(Self.untrustedTapNote(of: package.kind, tap: tap, word: homebrew.wordForTerminal)),
                    kind: .note
                ) {
                    CopyButton(
                        text: "\(homebrew.wordForTerminal) trust \(package.kind.option) "
                            + Homebrew.lastWord(naming: "\(tap)/\(package.name)"),
                        title: "Copy Trust Command"
                    )
                }
            } else if package.isUnread {
                Notice(title: Text("Homebrew cannot read this formula"), detail: Text(Self.unreadNote), kind: .note) {}
            }

            Section {
                if let homepage = package.homepage {
                    LabeledContent("Homepage") {
                        Link(destination: homepage) {
                            Text(verbatim: homepage.host() ?? homepage.absoluteString)
                                .minimumTarget()
                        }
                        .buttonStyle(keptAtRest: .link)
                    }
                }
                if !package.dependencies.isEmpty {
                    LabeledContent("Dependencies") {
                        Text(verbatim: package.dependencies.formatted(.list(type: .and)))
                            .multilineTextAlignment(.trailing)
                    }
                }
            }

            Section {
                if let reason = homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) {
                    NotedStatus(
                        title: Text(reason.noteTitle), note: Text(reason.detail),
                        systemImage: "person.crop.circle.badge.exclamationmark"
                    )
                    if let step = reason.step, let command = reason.command {
                        HStack(spacing: 8) {
                            Text(step)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            CopyButton(text: command)
                        }
                    }
                } else {
                    if package.isMissingWhatItInstalled, !homebrew.waitsForAnUpgrade(package) {
                        RemovalsHeldBanner()
                    }
                    if saysHowPeelUpdatesItself {
                        Text(Self.peelUpdatesItself)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else if mayUpgradeInTerminal, homebrew.overrides.contains(.cleansUp) {
                        Text(HomebrewLibrary.cleansUp)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if mayUpgradeInTerminal, package.isInstalledByHand {
                        Text(Self.installedByHand)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    if homebrew.leavesChangesToTerminal, mayUpgradeInTerminal || isUninstalledInTerminal {
                        SentenceLines(HomebrewLibrary.homebrewElsewhere)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else if mayUpgradeInTerminal && package.upgradeNeedsAnAdministrator || isUninstalledInTerminal {
                        SentenceLines(paragraphs: Self.needsTerminal(isAdministrator: helper.isAdministrator))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    // Nothing asks in Terminal, so what the question of Uninstall says stands beside its command.
                    if isUninstalledInTerminal {
                        uninstallMessage
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if homebrew.whyItCantChange(isAdministrator: helper.isAdministrator) == nil {
                PageActions {
                    let notes = rowNotes
                    if let note = notes.beforeUninstall {
                        view(of: note)
                    }
                    if isUninstalledInTerminal {
                        CopyButton(
                            text: homebrew.terminalCommand(Homebrew.uninstallWords(for: package), on: package),
                            title: "Copy Uninstall Command"
                        )
                    } else {
                        DestructiveButton("Uninstall") {
                            Task {
                                await readWhatUsesIt()
                                readWhatItLeaves()
                                isConfirmingUninstall = true
                            }
                        }
                        .disabled(uninstallRefusal != nil || package.isPinned)
                    }
                    if let note = notes.beforeUpgrade {
                        view(of: note)
                    }
                    upgradeButton
                }
                .disabled(
                    homebrew.runningCommand != nil || homebrew.isForgetting || homebrew.quittingToUpgrade.isWaiting
                        || homebrew.quittingToUninstall.isWaiting
                )
            }

            if let (version, notes) = caskNotes {
                Section {
                    ReleaseNotesView(notes: notes, version: version)
                } header: {
                    Text("What’s New in \(version)")
                }
            }

            if let advisory {
                // With Check for app updates off the page offers no upgrade, so the scan gives the way to its fix.
                HomebrewVulnerabilitySections(
                    advisory: advisory, package: package,
                    upgradeCommand: homebrew.hidesTheUpgrade(of: package)
                        ? homebrew.terminalCommand(Homebrew.upgradeWords(for: package), on: package) : nil
                )
            }
        }
        .groupedForm()
        .dimmedWhileBusy(homebrew.isReadingWhatChanged)
        .navigationTitle(package.name)
        .toolbar(removing: .title)
        // Asked first, as Upgrade All is: an upgrade can run for a long time while Homebrew builds on this Mac.
        .confirmationDialog("Upgrade \(package.name)?", isPresented: $isConfirmingUpgrade) {
            Button("Upgrade") {
                // Checks again, since the exclusions can change while the dialog is open.
                guard upgradeRefusal == nil else { return }
                upgrade()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            HomebrewUpgradeWarning.text(deletesAnApp: package.kind == .cask)
        }
        .forgetCasksDialog(for: $casksToForget)
        .task(id: package.fullName) { await readWhatTheCommandDoes() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await readWhatTheCommandDoes() }
            Task { await readExtensions() }
        }
        .task(id: library.apps(of: package).map(\.url)) { await readExtensions() }
        .confirmationDialog("Uninstall \(package.name)?", isPresented: $isConfirmingUninstall) {
            Button("Uninstall", role: .destructive) {
                // Checks again, since the exclusions can change while the dialog is open.
                guard uninstallRefusal == nil else { return }
                uninstall()
            }
            if let command = inUse?.stopCommand {
                Button("Copy Stop Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(command, forType: .string)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            uninstallMessage
        }
    }

    /// A few words on the row of the buttons: what is under way, or why a button is off.
    enum ButtonNote: Equatable {
        case underWay(LocalizedStringResource)
        case off(LocalizedStringResource)
    }

    /// The notes of the row, each right before the button it is about.
    struct RowNotes: Equatable {
        var beforeUninstall: ButtonNote?
        var beforeUpgrade: ButtonNote?
    }

    /// What is under way stands before both buttons, and why a button is off right before it, once for both when
    /// one reason keeps both off.
    static func rowNotes(
        underWay: LocalizedStringResource?, uninstallRefusal: LocalizedStringResource?,
        upgradeRefusal: LocalizedStringResource?
    ) -> RowNotes {
        if let underWay { return RowNotes(beforeUninstall: .underWay(underWay)) }
        return RowNotes(
            beforeUninstall: uninstallRefusal.map(ButtonNote.off),
            beforeUpgrade: upgradeRefusal == uninstallRefusal ? nil : upgradeRefusal.map(ButtonNote.off)
        )
    }

    private var rowNotes: RowNotes {
        let offersUpgrade = homebrew.waitsForAnUpgrade(package) && !package.isPeelItself
        return Self.rowNotes(
            underWay: underWay, uninstallRefusal: uninstallRefusal,
            upgradeRefusal: offersUpgrade ? upgradeRefusal : nil
        )
    }

    @ViewBuilder
    private func view(of note: ButtonNote) -> some View {
        switch note {
        case .underWay(let words):
            HStack {
                ProgressView()
                    .controlSize(.small)
                Text(words)
                    .foregroundStyle(.secondary)
            }
        case .off(let why):
            Label { Text(why) } icon: { Image(systemName: "hand.raised.fill") }
                .labelStyle(.inline)
                .foregroundStyle(.secondary)
        }
    }

    /// Whether this is the package of Peel waiting for an upgrade. Its page says how Peel updates itself whatever Check
    /// for app updates says, so it asks what Homebrew says of the package and not what the page shows.
    private var saysHowPeelUpdatesItself: Bool {
        package.isPeelItself && package.waitsForAnUpgrade
    }

    static let installedByHand: LocalizedStringResource = "Homebrew does not upgrade a cask that you install by hand. Run the command in Terminal. It removes this version and names the new installer, which you then open."

    static func copyUpgrade(of package: HomebrewPackage) -> LocalizedStringResource {
        package.isInstalledByHand ? "Copy Reinstall Command" : "Copy Upgrade Command"
    }

    /// The step that brings the package up to date.
    private var upgradeButton: some View {
        HStack {
            if package.isMissingWhatItInstalled, !homebrew.waitsForAnUpgrade(package) {
                Button("Forget Cask") { casksToForget = [package] }
                    .buttonStyle(keptAtRest: .borderedProminent)
                    .disabled(!history.mayMove || homebrew.forgettable([package]).isEmpty)
                    .help(homebrew.exclusionRefusal(of: package).map { Text($0) }
                        ?? Text(verbatim: history.holdingReason?.explanation ?? ""))
            } else if saysHowPeelUpdatesItself {
                Button("Check for Updates…") {
                    updater.checkForUpdates()
                }
                .buttonStyle(keptAtRest: .borderedProminent)
                .disabled(!updater.canCheckForUpdates)
            } else if homebrew.waitsForAnUpgrade(package) {
                if mayUpgradeInTerminal,
                   package.upgradeNeedsTerminal || homebrew.overrides.contains(.cleansUp)
                     || homebrew.leavesChangesToTerminal {
                    CopyButton(
                        text: homebrew.terminalCommand(Homebrew.upgradeWords(for: package), on: package),
                        title: Self.copyUpgrade(of: package)
                    )
                } else {
                    Button("Upgrade") {
                        isConfirmingUpgrade = true
                    }
                    .buttonStyle(keptAtRest: .borderedProminent)
                    // A cask's apps, which have to quit first, are known only once they are matched.
                    .disabled(
                        package.isPinned || package.kind == .cask && !library.knowsHomebrewsApps
                            || upgradeRefusal != nil
                    )
                    .help(upgradeRefusal.map { Text($0) } ?? Text(verbatim: ""))
                }
            }
        }
    }

    /// Read as the page shows and as Peel comes forward, so what the page says matches the Mac.
    private func readWhatTheCommandDoes() async {
        readWhatItLeaves()
        if isUninstalledInTerminal { await readWhatUsesIt() }
    }

    private func readWhatItLeaves() {
        leftInTheSystem = LeftInTheSystem.of(package)
        commandToRunFirst = CommandToRunFirst.of(package, apps: library.apps)
        let theMakerWarnsOf = package.kind == .cask ? MakersUninstaller.deletesForGood(ofCask: package.fullName) : []
        deletesForGood = package.deletesForGood()
        deletesForGood.places += theMakerWarnsOf.map { URL(filePath: $0) }
    }

    private func readWhatUsesIt() async {
        switch package.kind {
        case .cask:
            // In Terminal nothing asks its apps to quit.
            let quitting = isUninstalledInTerminal ? [] : QuitBeforeHomebrew([package], library: library).processes
            inUse = await PackageInUse.of(cask: package, quitting: Set(quitting.map(\.processIdentifier)))
        case .formula:
            guard let cellar = homebrew.installation?.cellar else {
                inUse = nil
                return
            }
            inUse = await PackageInUse.of(formula: package.name, cellar: cellar)
        }
    }

    private var uninstallMessage: Text {
        let lines = Self.whatUninstallDoes(
            keepsDependencies: homebrew.overrides.contains(.keepsDependencies), whatUsesIt: whatUsesIt, stays: whatStays
        )
        return lines.dropFirst().reduce(lines[0]) { Text("\($0)\n\n\($1)") }
    }

    /// What the question of Uninstall says, a paragraph each.
    static func whatUninstallDoes(keepsDependencies: Bool, whatUsesIt: Text?, stays: WhatStays) -> [Text] {
        let deletes = keepsDependencies
            ? Text("Homebrew deletes the package for good: nothing goes to the Trash, and History can’t put it back. It won’t do this while another package needs it.")
            : Text("Homebrew deletes the package for good: nothing goes to the Trash, and History cannot put it back. It will not do this while another package needs it, and it also deletes every formula nothing needs anymore, whichever package brought it in.")
        return [whatUsesIt, deletes].compactMap(\.self) + stays.lines
    }

    private var whatStays: WhatStays {
        WhatStays(
            name: package.name, deletesForGood: deletesForGood, dataFolders: inUse?.dataFolders ?? [],
            trustedRoot: TrustedRoot.of(package), commandToRunFirst: commandToRunFirst,
            leftInTheSystem: leftInTheSystem,
            loginItems: Self.loginItemsLeft(by: package, inTerminal: isUninstalledInTerminal)
        )
    }

    /// The login items Homebrew cannot remove from Peel: only Terminal may ask macOS to let it script System Events.
    static func loginItemsLeft(by package: HomebrewPackage, inTerminal: Bool) -> [String] {
        inTerminal ? [] : package.uninstallLoginItems
    }

    /// What Homebrew leaves of a package, which it says nothing of before it deletes the rest, and what of the
    /// person's it deletes with it.
    struct WhatStays: Equatable {
        let name: String
        var deletesForGood = HomebrewPackage.DeletedForGood()
        var dataFolders: [URL] = []
        var trustedRoot: TrustedRoot?
        var commandToRunFirst: CommandToRunFirst?
        var leftInTheSystem: LeftInTheSystem?
        var loginItems: [String] = []

        var lines: [Text] {
            var lines: [Text] = []
            if !deletesForGood.places.isEmpty {
                let places = deletesForGood.places.map(\.abbreviatedPath).formatted(.list(type: .and))
                lines.append(Text("Homebrew also deletes \(places) for good, which may hold what you made with the app."))
            }
            if !deletesForGood.environments.isEmpty {
                lines.append(Text(Self.environmentsNote(deletesForGood.environments)))
            }
            if !dataFolders.isEmpty {
                let places = dataFolders.map(\.abbreviatedPath).formatted(.list(type: .and))
                lines.append(Text("Homebrew leaves \(places), with any data or settings the formula kept there."))
            }
            if let trustedRoot {
                lines.append(Text("\(name) added a root certificate to the certificates this Mac trusts, and Homebrew leaves it trusted."))
                lines.append(trustedRoot.step(in: name))
            }
            if let commandToRunFirst {
                lines.append(commandToRunFirst.note(for: name))
            }
            if let leftInTheSystem {
                lines.append(leftInTheSystem.whatStays(after: name))
                lines.append(leftInTheSystem.step)
            }
            if !loginItems.isEmpty {
                lines.append(Text(Self.loginItemsNote(loginItems)))
            }
            return lines
        }

        static func environmentsNote(_ folders: [URL]) -> LocalizedStringResource {
            let places = folders.map(\.abbreviatedPath).formatted(.list(type: .and))
            return "Homebrew also deletes the environments in \(places) for good. To keep one, save the list of its packages first, for example with `conda env export`."
        }

        static func loginItemsNote(_ items: [String]) -> String {
            items.count == 1
                ? String(localized: "Homebrew may not remove \(items[0]) from your login items from here. If it still opens at login, remove it in System Settings > General > Login Items & Extensions.")
                : String(localized: "Homebrew may not remove \(items.formatted(.list(type: .and))) from your login items from here. If one of them still opens at login, remove it in System Settings > General > Login Items & Extensions.")
        }
    }

    /// What Homebrew won't look at before it deletes a package, said before it does.
    private var whatUsesIt: Text? {
        guard let inUse else { return nil }
        let programs = inUse.programs.formatted(.list(type: .and))
        let said: Text? = switch (inUse.programs.isEmpty, inUse.stopCommand) {
        case (true, nil): nil
        case (false, nil):
            Text("It is in use by \(programs). Homebrew deletes it even so, so quit what uses it first.")
        case (false, let command?):
            Text("It is in use by \(programs), and `brew services` keeps a job for it. Homebrew deletes it even so and leaves the job behind, so stop it first: `\(command)`")
        case (true, let command?):
            Text("`brew services` keeps a job for it. Homebrew leaves the job behind with nothing to run, so stop it first: `\(command)`")
        }
        guard let said, let command = inUse.stopCommand,
              AdministratorCommand.needsAnAdministrator(command, isAdministrator: helper.isAdministrator)
        else { return said }
        return Text("\(said)\n\n\(AdministratorCommand.note)")
    }

    private func upgrade() {
        let quit = QuitBeforeHomebrew([package], library: library)
        homebrew.quittingToUpgrade.check(quit.processes) {
            // Asked again once its apps have quit, since the exclusions can change meanwhile.
            guard upgradeRefusal == nil else { return }
            Task { await homebrew.run(.upgrade(package.id), reopening: quit.reopen) }
        }
    }

    private func uninstall() {
        let quit = QuitBeforeHomebrew([package], library: library)
        homebrew.quittingToUninstall.check(quit.processes) {
            // Asked again once its apps have quit, since the exclusions can change meanwhile.
            guard uninstallRefusal == nil else { return }
            Task { await homebrew.run(.uninstall(package.id), reopening: quit.reopen) }
        }
    }

    private var advisory: HomebrewAdvisory? {
        homebrew.advisory(for: package)
    }

    /// What is new in the version Homebrew offers for a cask, as the app it installed says.
    private var caskNotes: (String, ReleaseNotes)? {
        guard package.kind == .cask, homebrew.waitsForAnUpgrade(package),
              let app = library.apps.first(where: { library.cask(for: $0)?.id == package.id }),
              let notes = library.releaseNotes(of: app),
              let version = library.updateStatuses[app.id]?.displayVersion
        else { return nil }
        return (version, notes)
    }

    /// Said where Peel hands a cask's command to Terminal: `brew` asks for an administrator's password with `sudo`,
    /// which needs a terminal, and Peel runs it without one. `sudo` refuses an account that isn't an administrator's,
    /// so there it also says who can run the command.
    static func needsTerminal(isAdministrator: Bool) -> [LocalizedStringResource] {
        let said = AppPageHeader.homebrewNeedsTerminal
        return isAdministrator ? [said] : [said, sudoRefusesThisAccount]
    }

    static let sudoRefusesThisAccount: LocalizedStringResource = "This account is not an administrator, so `sudo` refuses it and Homebrew stops at the password. The command works from an account that is an administrator and can change this Homebrew."

    /// A cask whose uninstall needs an administrator is offered as a command, unless it may not be uninstalled at all.
    private var isUninstalledInTerminal: Bool {
        (package.uninstallNeedsAnAdministrator || homebrew.leavesChangesToTerminal) && uninstallRefusal == nil
            && !package.isPinned
    }

    /// Whether a command run in Terminal would upgrade the package: Homebrew refuses a pinned one there too.
    private var mayUpgradeInTerminal: Bool {
        homebrew.waitsForAnUpgrade(package) && !package.isPeelItself && upgradeRefusal == nil && !package.isPinned
    }

    /// Why Uninstall is unavailable, or nil when it's allowed. `brew uninstall` deletes permanently, outside
    /// `TrashService` and `RemovalGuard`, so this is where the exclusions are checked.
    private var uninstallRefusal: LocalizedStringResource? {
        if exclusions.exclusions.isUnreadable { return "Exclusions can’t be read: see Settings" }
        if !exclusions.exclusions.hasBeenRead { return "Checking…" }
        // Until then the cask's apps aren't known, and with them neither are the rules their own pages follow.
        if !library.knowsHomebrewsApps { return "Checking…" }
        let apps = library.apps(of: package)
        // Homebrew deletes the app, so an app its own page never removes is never uninstalled from here either.
        if let removedElsewhere = apps.lazy.compactMap(\.removedElsewhere).first { return removedElsewhere.explanation }
        return Self.uninstallRefusal(
            of: package, homebrew: homebrew, extensions: Self.extensionsStanding(of: apps, answer: extensionsAnswer)
        )
    }

    /// Why `package` can't be uninstalled from here once what its apps carry is known. Only its own exclusion keeps
    /// it: an uninstall upgrades nothing with it.
    static func uninstallRefusal(
        of package: HomebrewPackage, homebrew: HomebrewLibrary, extensions: ExtensionsStanding
    ) -> LocalizedStringResource? {
        switch extensions {
        case .waiting: "Checking…"
        case .known(let removedElsewhere?): removedElsewhere.explanation
        case .known(nil): homebrew.exclusionRefusal(of: package)
        }
    }

    /// Asks macOS about the system extensions of every app of the cask, an app inside one included. A system extension
    /// is turned on and off in System Settings, so this is asked again when Peel comes back.
    private func readExtensions() async {
        let apps = library.apps(of: package)
        guard !apps.isEmpty else { return }
        let found = await RemovedElsewhere.first(among: apps)
        extensionsAnswer = (apps.map(\.url), found)
    }

    enum ExtensionsStanding: Equatable {
        case waiting
        case known(RemovedElsewhere?)
    }

    /// What macOS's answer about the apps' system extensions says. Until it comes, only an app whose own folder
    /// carries one waits for it, so a cask page doesn't flash "Checking…" for the rest.
    static func extensionsStanding(
        of apps: [InstalledApp],
        answer: (apps: [URL], removedElsewhere: RemovedElsewhere?)?
    ) -> ExtensionsStanding {
        if let answer, answer.apps == apps.map(\.url) { return .known(answer.removedElsewhere) }
        return apps.contains(where: \.carriesSystemExtensions) ? .waiting : .known(nil)
    }

    private var upgradeRefusal: LocalizedStringResource? {
        homebrew.upgradeRefusal(of: package)
    }

    private var underWay: LocalizedStringResource? {
        Self.underWay(
            isForgetting: homebrew.casksBeingForgotten.contains(package.id), homebrewRunsForIt: homebrewRunsForIt
        )
    }

    /// What the page says while something happens to the package: forgetting a cask is Peel's work, not Homebrew's.
    static func underWay(isForgetting: Bool, homebrewRunsForIt: Bool) -> LocalizedStringResource? {
        if isForgetting { return "Forgetting…" }
        return homebrewRunsForIt ? "Running Homebrew…" : nil
    }

    private var homebrewRunsForIt: Bool {
        switch homebrew.commandHomebrewRuns {
        case .upgrade(let id), .uninstall(let id): id == package.id
        case .upgradeAll: homebrew.upgradable.contains { $0.id == package.id }
        case .update, .cleanup, .clearOlderDownloads, .clearEveryDownload, .repairTaps, .health, .vulnerabilities, nil:
            false
        }
    }
}
