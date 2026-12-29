import PeelCore
import SwiftUI
import UserNotifications

struct HomePermissionsContent: View {
    @Environment(HomeModel.self) private var home
    @Environment(HelperModel.self) private var helper
    @Environment(ExclusionsStore.self) private var exclusions
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(\.openSettings) private var openSettings
    @Environment(\.windowAlerts) private var alerts
    @State private var pointingAt: HomeModel.Permission?

    static let markSize: CGFloat = 36
    /// A whole number of points, so the mark's body (30) and edge (3 on each side) fall on whole pixels at
    /// any scale. With a half-point edge, one side of the circle looks thicker on a screen that is not Retina.
    static let markEdge: CGFloat = 3
    static let markBody: CGFloat = markSize - markEdge * 2
    static let tapeAngle: Double = 28
    /// A key of its own, since the same word heads what Peel recommends to remove.
    static let recommended = LocalizedStringResource(
        "Recommended (permissions)", defaultValue: "Recommended",
        comment: "On a strip of tape over the card on Home of the permissions Peel recommends, beside a card named Optional."
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            banner
            RoomForATape(angle: Self.tapeAngle) { TapeHeader(title: Text(Self.recommended)).hidden() }
            card(
                HomeModel.Permission.allCases.filter { $0.isRecommended(on: home.release) },
                named: Self.recommended,
                tapedAt: .topTrailing
            )
            card(
                HomeModel.Permission.allCases.filter { !$0.isRecommended(on: home.release) },
                named: "Optional",
                tapedAt: .bottomLeading,
                fill: Album.cream,
                ink: Album.charcoal
            )
            .padding(.top, 18)
        }
        .padding(EdgeInsets(HomeArrangement.permissionsMargins))
    }

    /// A card for one section, a row under another. A strip of tape across `corner` names the section, so no heading
    /// floats above the card.
    private func card(
        _ permissions: [HomeModel.Permission],
        named title: LocalizedStringResource,
        tapedAt corner: Alignment,
        fill: Color = Album.orange,
        ink: Color = Album.onOrange
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(permissions.enumerated()), id: \.element.id) { index, permission in
                if index > 0 {
                    Perforation().padding(.leading, Self.markSize + 12)
                }
                row(permission)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .sticker(radius: 14)
        .overlay(alignment: corner) {
            TapeHeader(title: Text(title), fill: fill, ink: ink, angle: Self.tapeAngle)
                .alignmentGuide(.top) { $0[.top] + $0.height / 2 }
                .alignmentGuide(.bottom) { $0[.bottom] - $0.height / 2 }
                .alignmentGuide(.leading) { $0[.leading] + $0.width / 4 }
                .alignmentGuide(.trailing) { $0[.trailing] - $0.width / 4 }
        }
    }

    private func row(_ permission: HomeModel.Permission) -> some View {
        let state = home.state(of: permission)
        let offered = home.action(for: permission)
        return Group {
            if let offered {
                WordsAndButton { words(permission, state: state) } button: { action(permission, offered, state: state) }
            } else {
                words(permission, state: state)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 6)
    }

    /// The mark, the name and the state. The state sits under the name, as in System Settings, and a long name wraps
    /// instead of shrinking. A column of its own for the state would leave a translated name almost no room.
    private func words(_ permission: HomeModel.Permission, state: HomeModel.State) -> some View {
        let changing = permission == .helper ? helper.changing : nil
        return HStack(spacing: 12) {
            // The mark opens the same place as the name beside it, and lights up with it. VoiceOver and the
            // keyboard reach that place through the name, so the mark is one more way in for the pointer only.
            Button { show(permission) } label: {
                mark(permission, state: state)
                    .scaleEffect(pointingAt == permission ? 1.07 : 1)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .accessibilityHidden(true)
            .pointerStyle(.link)
            .motion(.touch, .movement, value: pointingAt == permission)
            .onHover { pointingAt = $0 ? permission : nil }
            .help(help(for: permission))
            VStack(alignment: .leading, spacing: 1) {
                let status = changing?.progress ?? home.status(of: permission)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    name(permission, state: state)
                        // VoiceOver hears the state with the name it belongs to, so the line under it is left out.
                        .accessibilityValue(MacOSName.spoken(String(localized: status)))
                    InfoNote(
                        name: String(localized: permission.title),
                        detail: home.detail(of: permission),
                        symbol: permission.symbol,
                        isAlbum: true
                    )
                }
                Text(status)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(state.isMissing && changing == nil ? Album.red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
    }

    private func name(_ permission: HomeModel.Permission, state: HomeModel.State) -> some View {
        let isPointedAt = pointingAt == permission
        return Button { show(permission) } label: {
            Text(permission.title)
                .font(.system(.body, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(state.isMissing ? Album.red : isPointedAt ? Album.orangeInk : Album.ink)
                .minimumTarget()
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .motion(.touch, value: isPointedAt)
        .onHover { pointingAt = $0 ? permission : nil }
        .help(help(for: permission))
    }

    private func help(for permission: HomeModel.Permission) -> Text {
        permission.isInSystemSettings
            ? Text("Show \(permission.nameInSystemSettings) in System Settings")
            : Text("Open Peel Settings")
    }

    /// Opens where the setting is kept: its place in System Settings, or, for the command, which Peel puts on the
    /// path itself, the General tab of Peel's own Settings.
    private func show(_ permission: HomeModel.Permission) {
        if permission.isInSystemSettings {
            reveal(permission)
        } else {
            SettingsPane.general.open(with: openSettings)
        }
    }

    /// Opens the place in System Settings where macOS keeps the setting. The row's button may do something
    /// else, such as install the helper.
    private func reveal(_ permission: HomeModel.Permission) {
        switch permission {
        case .fullDiskAccess: home.openFullDiskAccessSettings()
        case .helper, .openAtLogin: home.openLoginItemsSettings()
        case .appManagement: home.openAppManagementSettings()
        case .notifications: home.openNotificationSettings()
        case .finderExtension: home.openFinderExtensionSettings()
        case .commandLine: break
        }
    }

    @ViewBuilder
    private func action(
        _ permission: HomeModel.Permission, _ action: LocalizedStringResource, state: HomeModel.State
    ) -> some View {
        // The row's line says what to do with the copied command, so the button keeps its title.
        if permission == .commandLine, let command = SettingsKey.commandLineInstallCommand() {
            CopyButton(text: command, title: action, whenCopied: home.noteCommandCopied)
                .labelStyle(.titleOnly)
                .buttonStyle(.stickerQuiet)
                .accessibilityLabel(Text("\(String(localized: action)): \(String(localized: permission.title))", comment: "What VoiceOver reads for a button. The first %@ is the action, such as Install. The second is what it acts on, such as Helper."))
        } else {
            // The card above holds the page's one red button.
            Button { perform(permission, state: state) } label: {
                Text(action)
                    .keepsWordsWhole(String(localized: action))
            }
            .buttonStyle(.stickerQuiet)
            .disabled(permission == .helper && helper.isChanging)
            .accessibilityLabel(Text("\(String(localized: action)): \(String(localized: permission.title))", comment: "What VoiceOver reads for a button. The first %@ is the action, such as Install. The second is what it acts on, such as Helper."))
        }
    }

    private func mark(_ permission: HomeModel.Permission, state: HomeModel.State) -> some View {
        ZStack(alignment: .topTrailing) {
            if state == .on {
                let colors = colors(for: permission)
                Image(systemName: permission.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(colors.ink)
                    .frame(width: Self.markBody, height: Self.markBody)
                    .sticker(radius: Self.markBody / 2, fill: colors.fill, edge: Self.markEdge)
                    .rotationEffect(.degrees(permission.tilt))
            } else {
                // Any state but on is a flat, filled circle, not a dashed ring, which would look unfinished.
                // On is a raised sticker with an edge and a shadow, so the two stay easy to tell apart.
                Circle()
                    .fill(state.isMissing ? Album.red.opacity(0.16) : Album.slot)
                    .overlay(
                        Image(systemName: permission.symbol)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(state.isMissing ? Album.red : Color.secondary)
                    )
            }
            if state.isMissing {
                AttentionBadge(fill: Album.redFill).offset(x: 3, y: -3)
            }
        }
        .frame(width: Self.markSize, height: Self.markSize)
    }

    /// What keeps every move back comes first, as on the pages that move things: until it is gone, nothing moves.
    @ViewBuilder
    private var banner: some View {
        let held = MovesHeld.reason(exclusions: exclusions, history: history)
        if held == .exclusionsUnreadable {
            Notice(
                title: Text("Peel couldn’t read your exclusions"),
                detail: Text(verbatim: exclusions.nothingMovesUntilRead),
                isAlbum: true
            ) {
                Button("Open Peel Settings") { SettingsPane.exclusions.open(with: openSettings) }
                    .buttonStyle(.sticker(fill: Album.redFill, size: 11.5))
            }
        } else if case .historyUnreadable(let why) = held {
            Notice(
                title: Text("Peel couldn’t read History"),
                detail: Text(verbatim: history.nothingMovesUntilRead(why)),
                isAlbum: true
            ) {
                Button("Open History") { Navigator.shared.requestedTool = .history }
                    .buttonStyle(.sticker(fill: Album.redFill, size: 11.5))
            }
        } else if case .historyUnwritable(let problem) = held {
            Notice(title: Text("Peel can’t write History"), detail: Text(problem.explanation()), isAlbum: true) {}
        } else if let step = home.step {
            // The step of now, with the only red button on the page; why Peel needs the permission stays in its row.
            Notice(
                title: Text(step.title),
                detail: nil,
                kind: step.asksToAct ? .problem : .note,
                isAlbum: true,
                step: step.line(on: home.release),
                commandLines: step.command.map { [$0] } ?? []
            ) {
                if let button = step.button {
                    Button { Task { alerts.tell(HelperFailureAlert.alert(for: await home.act(on: step))) } } label: {
                        Text(button)
                            .keepsWordsWhole(String(localized: button))
                    }
                    .buttonStyle(
                        step.isButtonQuiet
                            ? StickerButtonStyle(fill: Album.quietFill, size: 11.5, ink: Album.ink)
                            : .sticker(fill: Album.redFill, size: 11.5)
                    )
                    .disabled(step.subject == .helper && helper.isChanging)
                }
            }
        } else {
            HStack(spacing: 12) {
                Image(.peelGlyph)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(Album.orange)
                    .frame(width: 26, height: 26)
                Text(home.hasChecked && !home.isStillChecking ? "You’re all set" : "Checking what Peel can reach")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Album.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .sticker()
        }
    }

    private func colors(for permission: HomeModel.Permission) -> (fill: Color, ink: Color) {
        switch permission {
        case .fullDiskAccess: (Album.charcoal, .white)
        case .helper: (Album.orange, Album.onOrange)
        case .appManagement: (Album.cream, Album.orangeOnCream)
        default: (Album.cream, Album.charcoal)
        }
    }

    private func perform(_ permission: HomeModel.Permission, state: HomeModel.State) {
        switch permission {
        case .helper:
            // Registering a helper that is already registered returns an error (`SMAppService.h`), so one
            // that is registered but does not answer is repaired instead.
            if state == .pending {
                home.openLoginItemsSettings()
            } else if helper.standing == .notAnswering {
                Task { alerts.tell(HelperFailureAlert.alert(for: await helper.repair())) }
            } else {
                Task { alerts.tell(HelperFailureAlert.alert(for: await helper.install())) }
            }
        case .notifications: Task { await home.requestNotifications() }
        case .openAtLogin:
            if home.loginItem.needsApproval {
                reveal(permission)
            } else {
                home.loginItem.set(on: true)
            }
        case .fullDiskAccess, .appManagement, .finderExtension: reveal(permission)
        // Its `CopyButton` copies the command by itself, so `perform` is never called for it.
        case .commandLine: break
        }
    }
}

/// The room over a card for the strip of tape across its corner: what the tilted strip reaches above the card, and a
/// gap, so it never looks stuck to what stands above. In whole points, so what is under it stays on whole pixels.
struct RoomForATape: Layout {
    let angle: Double
    private static let gap: CGFloat = 9

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let tape = subviews.first?.sizeThatFits(.unspecified) ?? .zero
        let tilt = angle * .pi / 180
        let reach = tape.width / 2 * sin(tilt) + tape.height / 2 * cos(tilt)
        return CGSize(width: 0, height: (reach + Self.gap).rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .unspecified)
    }
}

/// The words of a row and its button: the button at the right end while both fit on one line, and otherwise at the
/// right under the words, so the words never wrap to make room for it.
struct WordsAndButton<Words: View, Action: View>: View {
    @ViewBuilder let words: Words
    @ViewBuilder let button: Action

    var body: some View {
        ActionRow(spacing: 12) {
            words.leadsActionRow()
            button
        }
    }
}

extension HomeModel {
    func status(of permission: Permission) -> LocalizedStringResource {
        guard hasChecked else { return "Checking…" }
        return switch (permission, state(of: permission)) {
        case (_, .checking): "Checking…"
        case (.helper, .missing):
            if helper.standing == .notAnswering {
                "Not answering"
            } else if helper.standing == .tooOld {
                "Needs a newer Peel"
            } else if helper.isRegisteredByAnotherCopy {
                // The helper belongs to the bundle that registered it, and that is not this one.
                "Installed by another copy of Peel"
            } else {
                "Not installed"
            }
        case (.helper, .pending): "Waiting to be allowed"
        // Each action that needs the helper asks for an administrator first (`AdministratorConsent`).
        case (.helper, .on) where !helper.isAdministrator: "On. Each use asks for an administrator."
        case (.notifications, .off) where notificationStatus == .denied: "Off in System Settings"
        case (.finderExtension, .off) where isFinderExtensionFromAnotherCopy: "On in another copy of Peel"
        // On macOS 27.3 the window the button opens lists Peel under the heading File Providers.
        case (.finderExtension, .off) where release == .macOS27Point3:
            "Turn on Peel there, even if the window says \(MacOSName.kept(MacOSName.fileProviders))."
        case (.openAtLogin, .off) where loginItem.failure != nil: "Couldn’t turn on"
        case (.openAtLogin, .off) where loginItem.needsApproval: "Off in Login Items & Extensions"
        case (_, .notThisAccount): "Needs an administrator"
        // Only a move Peel makes itself says whether App Management is on, and the helper moves the apps of an account
        // that is not an administrator, since only an administrator can change the Applications folder.
        case (.appManagement, .pending) where release != .macOS26: "Nothing to do until Homebrew needs it."
        case (.appManagement, .pending):
            helper.isAdministrator
                ? "Nothing to do now. Peel cannot see this switch until it uninstalls an app."
                : "Nothing to do. On this account the helper moves apps."
        case (.commandLine, .on): "Installed"
        case (.commandLine, .off) where commandCopiedAt != nil: "Copied. Paste it in Terminal and press Return."
        case (.commandLine, _):
            switch HomeModel.commandLineStanding {
            case .somethingElse(.file): "Another file is there"
            case .somethingElse(.link): "Another link is there"
            case .installed, .missing, .otherPeel: "Not installed"
            }
        case (_, .on): "On"
        case (_, .pending): "Could not check"
        case (_, .off), (_, .missing): "Off"
        }
    }

    /// The note behind the circled i: why Peel needs the permission, and why a row offers no button. What to do is
    /// said in sight, on the card and the row.
    func detail(of permission: Permission) -> Text {
        switch permission {
        case .helper where state(of: .helper) == .missing && helper.standing != .notAnswering
            && helper.isRegisteredByAnotherCopy:
            Text(PermissionStep.helperOfAnotherCopy.line(on: release) ?? permission.detail)
        case .openAtLogin where loginItem.failure != nil:
            Text(verbatim: loginItem.failure ?? "")
        case .appManagement where release != .macOS26 || state(of: .appManagement) == .pending:
            Text(verbatim: appManagementNote)
        case .commandLine:
            Text(verbatim: [permission.detail, Self.commandLineNextStep(
                state: state(of: permission), standing: Self.commandLineStanding, place: Self.commandLinePlace
            )].compactMap { $0.map { String(localized: $0) } }.joinedAsSentences())
        default:
            Text(permission.detail)
        }
    }

    private static let commandLinePlace = CommandLineTool.place()

    /// The note of App Management. On macOS 26 it is the one while the row is not known: `AppManagement.state` reads it
    /// only from an app another developer signed, moved by Peel itself.
    var appManagementNote: String {
        // The card says a refusal while it stands.
        let refusal = state(of: .appManagement) == .pending ? appManagementRefusal?.sentence(on: release) : nil
        guard release == .macOS26 else {
            let why = String(localized: "Homebrew needs this when Peel runs it to upgrade an app that another account installed. Peel moves apps to the Trash without it.")
            return [why, refusal].compactMap(\.self).joinedAsSentences()
        }
        return [
            String(localized: Permission.appManagement.detail),
            refusal,
            String(localized: "An app the helper moves, or one no developer signed, tells Peel nothing, so this row can stay as it is after an uninstall."),
        ].compactMap(\.self).joinedAsSentences()
    }

    func action(for permission: Permission) -> LocalizedStringResource? {
        guard hasChecked else { return nil }
        // The card's button acts for the permission it is about, but reopening Peel leads to no list.
        if let step, step.button != nil, step != .reopenForFullDiskAccess, Permission(step.subject) == permission {
            return nil
        }
        let state = state(of: permission)
        switch permission {
        case .fullDiskAccess: return state == .on ? nil : "Open System Settings"
        case .helper:
            switch state {
            case .on, .notThisAccount, .checking: return nil
            case .pending: return "Open System Settings"
            case .missing, .off:
                if helper.standing == .notAnswering { return "Repair" }
                return helper.standing?.offersInstall(registeredByAnotherCopy: helper.isRegisteredByAnotherCopy) == true
                    ? "Install" : nil
            }
        // Nothing to do until macOS refuses a move: macOS has no API for this switch.
        case .appManagement: return state == .missing ? "Open System Settings" : nil
        // A row that is off always has a button. Notifications asks first, since macOS lists Peel under
        // Notifications only after that.
        case .notifications:
            guard state != .on else { return nil }
            return notificationStatus == .notDetermined ? "Turn On" : "Open System Settings"
        case .finderExtension:
            return state == .on || state == .checking || isFinderExtensionFromAnotherCopy ? nil : "Open System Settings"
        // macOS lists Peel under Open at Login only once it has registered, so the row turns it on, as Settings does.
        case .openAtLogin:
            guard state != .on, loginItem.isKnown else { return nil }
            return loginItem.needsApproval ? "Open System Settings" : "Turn On"
        case .commandLine:
            return state == .on || state == .notThisAccount || SettingsKey.commandLineInstallCommand() == nil
                ? nil : "Copy Command"
        }
    }
}

extension HomeModel.Permission {
    /// Whether the setting lives in System Settings. The command-line tool is a symlink in `/usr/local/bin`,
    /// so its row is the one with no pane to open.
    var isInSystemSettings: Bool { self != .commandLine }

    /// What System Settings lists the setting under: macOS lists the helper as Peel itself, and Peel's login item
    /// under Open at Login.
    var nameInSystemSettings: String {
        switch self {
        case .helper: "Peel"
        case .openAtLogin: String(localized: "Open at Login")
        default: String(localized: title)
        }
    }

    var tilt: Double {
        switch self {
        case .fullDiskAccess: -6
        case .helper: 5
        case .appManagement: -3
        case .notifications: 4
        case .finderExtension: -5
        case .openAtLogin: 3
        case .commandLine: -2
        }
    }
}
