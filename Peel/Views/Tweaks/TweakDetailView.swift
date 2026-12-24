import Accessibility
import PeelCore
import SwiftUI

struct TweakDetailContent: View {
    @Environment(TweakLibrary.self) private var tweaks
    let group: Tweak.Group

    var body: some View {
        let sections = TweakSections.of(tweaks.tweaks(in: group))
        Form {
            ForEach(sections.indices, id: \.self) { index in
                if index == sections.count - 1 {
                    Section {
                        rows(sections[index])
                    } footer: {
                        loggingOutFooter
                    }
                } else {
                    Section {
                        rows(sections[index])
                    }
                }
            }
            if #available(macOS 27, *), group == .privacy {
                AppleIntelligenceSection()
            }
        }
        .groupedForm()
    }

    private func rows(_ section: [Tweak]) -> some View {
        ForEach(section) { tweak in
            TweakRow(tweak: tweak)
        }
    }

    @ViewBuilder
    private var loggingOutFooter: some View {
        if tweaks.isWaitingForLogOut(group) {
            StatusLabel(
                title: Text("One of these takes effect the next time you log out and back in."),
                systemImage: "info.circle",
                tint: .accentColor
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .padding(.top, 6)
        }
    }
}

struct TweakRow: View {
    @Environment(TweakLibrary.self) private var tweaks
    @Environment(\.displayScale) private var displayScale
    let tweak: Tweak
    @State private var nameProblem: ScreenshotName.Problem?

    var body: some View {
        let state = tweaks.state(of: tweak)
        let parent = tweak.onlyWhile.flatMap { id in TweakCatalog.all.first { $0.id == id } }
        let works = parent.map { tweaks.isOn($0, state: tweaks.state(of: $0)) } ?? true
        HStack(alignment: .middleOnPixels, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(tweak.words.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(works ? .primary : .tertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    InfoNote(
                        name: String(localized: tweak.words.title),
                        detail: Text(verbatim: note(for: state, in: tweaks)),
                        footnote: Text(verbatim: "\(tweak.domain) \(state.movedKey ?? tweak.key)"),
                        caution: tweak.words.caution.map { Text($0) }
                    )
                }
                // A folder tweak holds a path rather than on or off, so the path is the row's second line, unless
                // screenshots go somewhere else and no folder is used.
                if tweak.kind == .folder, let destination = state.savedElsewhere {
                    Text(destination.instead)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if tweak.kind == .folder, let path = state.text {
                    Text(verbatim: path)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } else if tweaks.foldersLeftToMacOS.contains(tweak.id) {
                    StatusLabel(title: Text(Self.leftToMacOS), tint: .accentColor)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                } else if !works, let whileOff = parent?.words.whileOff {
                    Text(whileOff)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let nameProblem {
                    StatusLabel(title: Text(nameProblem.message), tint: .accentColor)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if let restart = tweak.restart.note {
                    // Shown on the row, not only in the note: some switches restart Finder or the Dock at once,
                    // and the user should know that before using one.
                    Text(restart)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .linesMiddleOnPixels(displayScale)
            Spacer(minLength: 8)
            standing(state)
                .markMiddleOnPixels(displayScale)
            control(state, works: works)
                .markMiddleOnPixels(displayScale)
        }
        .padding(.vertical, 4)
    }

    /// The note the circled i opens: what the tweak does, why Peel can't change a value held elsewhere, a tip, how the
    /// change takes effect, and whether macOS has its own control for the setting. Each sentence gets its own
    /// paragraph instead of being joined with a space, since Japanese and Chinese put no space between sentences.
    func note(for state: TweakState, in tweaks: TweakLibrary) -> String {
        var paragraphs = [String(localized: tweak.words.detail)]
        if tweaks.foldersLeftToMacOS.contains(tweak.id) {
            paragraphs.append(String(localized: Self.leftToMacOSNote))
        }
        if !state.isManaged, let elsewhere = state.heldElsewhere {
            paragraphs.append(String(localized: elsewhere.why))
        }
        if let aside = tweak.words.aside, tweaks.givesBackWhatItEmpties(tweak, state: state) {
            paragraphs.append(String(localized: aside))
        }
        if let restart = tweak.restart.sentence {
            paragraphs.append(String(localized: restart))
        }
        if tweak.hasASystemControl {
            paragraphs.append(String(localized: Self.followsMacOSsControl))
        }
        return paragraphs.joined(separator: "\n\n")
    }

    static let followsMacOSsControl: LocalizedStringResource = "Changes made to it in macOS show here too."
    static let leftToMacOS: LocalizedStringResource = "Screenshots now go to the Desktop"
    static let leftToMacOSNote: LocalizedStringResource =
        "The folder you chose before can no longer take them, so macOS saves them on the Desktop."

    /// A label for a setting Peel can't change: one locked by a configuration profile, one held in a layer of
    /// the preferences Peel doesn't write, or one whose last write macOS refused.
    @ViewBuilder
    private func standing(_ state: TweakState) -> some View {
        if state.isManaged {
            StatusLabel(title: Text("Locked by a profile"), systemImage: "lock", tint: .accentColor)
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if let elsewhere = state.heldElsewhere {
            StatusLabel(title: Text(elsewhere.words), systemImage: "lock", tint: .accentColor)
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if tweaks.refused.contains(tweak.id) {
            // Explains why the switch went back after macOS refused the write.
            StatusLabel(title: Text("macOS refused the change"), tint: .accentColor)
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if tweaks.foldersNotTaken.contains(tweak.id) {
            StatusLabel(title: Text("Screenshots cannot be saved in the folder you chose"), tint: .accentColor)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func control(_ state: TweakState, works: Bool) -> some View {
        // Nothing here changes a value a profile locks or another layer of the preferences holds.
        let isHeld = state.isManaged || state.heldElsewhere != nil
        switch tweak.kind {
        case .aSwitch, .aSwitchForThisAppAlone:
            let isOn = Binding(
                get: { tweaks.isOn(tweak, state: state) },
                set: { tweaks.set(tweak, on: $0) }
            )
            RowSwitch(title: Text(tweak.words.title), isOn: isOn)
                .disabled(isHeld || !works)
        case .folder:
            // The folder row has no switch to turn off, so Put Back is how the user undoes Peel's change.
            // It fades in and out, since it takes room in the row as it comes and goes.
            Group {
                if tweaks.isChangedByPeel(tweak) {
                    Button("Put Back") {
                        Task { await tweaks.reset(tweak) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(isHeld)
                    .accessibilityLabel(Text("Put back the screenshot folder"))
                    .transition(.opacity)
                }
                Button("Choose…") {
                    Task { await tweaks.chooseScreenshotFolder(for: tweak) }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isHeld)
                .accessibilityLabel(Text("Choose the folder for screenshots"))
            }
            .motion(.step, .movement, value: tweaks.isChangedByPeel(tweak))
        case .name:
            TweakNameField(tweak: tweak, state: state, problem: $nameProblem)
                .disabled(isHeld)
        }
    }
}

private struct TweakNameField: View {
    @Environment(TweakLibrary.self) private var tweaks
    let tweak: Tweak
    let state: TweakState
    @Binding var problem: ScreenshotName.Problem?
    @State private var draft: String?
    @State private var isSaving = false
    @State private var saves = 0
    @State private var saysSaved = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TrailingRoomField(
            text: text,
            prompt: ScreenshotName.macOSDefault,
            label: String(localized: tweak.words.title),
            room: 18,
            onSubmit: commit,
            onEndEditing: commit,
            onCancel: revert
        )
        .frame(width: 160)
        .overlay(alignment: .trailing) {
            ZStack {
                Button(action: commit) {
                    Image(systemName: "checkmark.circle")
                        .foregroundStyle(.secondary)
                        .padding(4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(-4)
                .opacity(isEdited ? 1 : 0)
                .disabled(!isEdited)
                .help(Text("Save"))
                .accessibilityLabel(Text("Save the screenshot name"))
                .accessibilityHidden(!isEdited)
                if saysSaved {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .transition(savedMark)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .padding(.trailing, 5)
        }
        .motion(value: isEdited)
        .motion(value: saysSaved)
        .task(id: saves) {
            guard saves > 0 else { return }
            try? await Task.sleep(for: CopyButton.answerLasts)
            guard !Task.isCancelled else { return }
            saysSaved = false
        }
    }

    private var savedMark: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return AnyTransition(AsymmetricTransition(insertion: .symbolEffect(.drawOn), removal: .opacity))
    }

    private var isEdited: Bool {
        ScreenshotName.isEdited(draft: draft, saved: state.text)
    }

    private var text: Binding<String> {
        Binding(
            get: { draft ?? state.text ?? "" },
            set: { typed in
                guard typed != draft ?? state.text ?? "" else { return }
                draft = typed
                problem = nil
                saysSaved = false
            }
        )
    }

    private func commit() {
        guard let draft, !isSaving else { return }
        let name = draft.trimmingCharacters(in: .whitespaces)
        guard name != state.text ?? "" else {
            self.draft = nil
            return
        }
        if let found = ScreenshotName.problem(with: name) {
            problem = found
            return
        }
        isSaving = true
        Task.immediate {
            await tweaks.rename(tweak, to: name)
            isSaving = false
            switch ScreenshotName.afterSaving(draft, draftNow: self.draft, refused: tweaks.refused.contains(tweak.id)) {
            case .saved:
                self.draft = nil
                saysSaved = true
                saves += 1
                AccessibilityNotification.Announcement(AttributedString(localized: "Saved")).post()
            case .refused:
                self.draft = nil
            case .typedOn:
                break
            }
        }
    }

    private func revert() -> String {
        draft = nil
        problem = nil
        return state.text ?? ""
    }
}

extension ScreenshotName.Problem {
    var message: LocalizedStringResource {
        switch self {
        case .separator: "A name can’t have a slash or a colon in it."
        case .hidden: "A name can’t start with a period, or the screenshots would be hidden."
        case .tooLong: "That name is too long for a file name."
        case .controlCharacter: "A name cannot hold a line break, a tab, or another control character."
        }
    }
}
