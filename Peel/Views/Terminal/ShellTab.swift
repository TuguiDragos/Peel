import PeelCore
import SwiftUI

struct ShellTab: View {
    @Environment(ShellLibrary.self) private var shell
    @State private var isConfirmingTurnAllOff = false

    static let afterTurningAllOff: LocalizedStringResource = "New windows start with only what your own shell files and macOS set."

    static let whereTheyAreKept: LocalizedStringResource = "Peel keeps these in a file of its own, not in your shell files."

    /// What the tab says while zsh didn't answer: with `zsh -f` silent its switches are off and Peel asks again by
    /// itself, while with only the person's startup files silent they stay on and only Ask zsh asks again.
    static func didNotAnswer(
        known: Set<String>?, askedWithTheFiles: Bool
    ) -> (title: LocalizedStringResource, note: LocalizedStringResource)? {
        if known == nil { return (TerminalPage.didNotAnswer("zsh"), TerminalPage.offUntilItAnswers) }
        guard askedWithTheFiles else { return nil }
        let goesByTheFiles: LocalizedStringResource =
            "Peel goes by what your startup files say. Ask zsh again to try once more."
        return (TerminalPage.didNotAnswer("zsh"), goesByTheFiles)
    }

    var body: some View {
        Form {
            if let state = shell.state {
                Section {
                    ShellLineRow(state: state)
                } footer: {
                    if let why = shell.whyRefused {
                        StatusLabel(
                            title: Text(verbatim: why.peelsSettingsNotSaved(at: shell.file)), tint: .accentColor
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if state.isZsh, state.choices == nil {
                        StatusLabel(
                            title: Text(verbatim: state.whyUnreadable.peelsSettingsUnreadable(at: shell.file)),
                            tint: .accentColor
                        )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if state.isZsh, let silence = Self.didNotAnswer(
                        known: state.known, askedWithTheFiles: shell.zshDidNotAnswer
                    ) {
                        NotedStatus(title: Text(silence.title), note: Text(silence.note), tint: .accentColor)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if state.startupFile != nil {
                        Text("Takes effect in new windows")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                PromptSection(state: state)
                ForEach(ShellSetting.Group.allCases, id: \.self) { group in
                    Section {
                        ForEach(ShellSetting.allCases.filter { $0.group == group }, id: \.self) { setting in
                            TerminalSwitchRow(
                                title: setting.title,
                                detail: setting.detail,
                                footnote: setting.lines.joined(separator: "\n"),
                                isOn: Binding(
                                    get: { shell.state?.choices?.settings.contains(setting) == true },
                                    set: { shell.set(setting, to: $0) }
                                ),
                                isDisabled: !shell.isOffered(setting)
                            )
                        }
                    } header: {
                        Text(group.title)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .edgeBar(.bottom, holdsWords: true) {
            TurnAllOffBar(
                explanation: Self.whereTheyAreKept,
                hasSomethingOn: shell.hasSomethingOn
            ) {
                isConfirmingTurnAllOff = true
            }
        }
        .alert("Turn off all shell settings?", isPresented: $isConfirmingTurnAllOff) {
            Button("Turn All Off") { shell.turnAllOff() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.afterTurningAllOff)
        }
    }
}

extension ShellTab {
    static let mayShowAnother: LocalizedStringResource = "Your zsh may set its own prompt"
}

struct ShellLineRow: View {
    @Environment(ShellLibrary.self) private var shell
    let state: ShellLibrary.State

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let startupFile = state.startupFile {
                if state.isSourced {
                    HStack(spacing: 5) {
                        VStack(alignment: .leading, spacing: 4) {
                            settingsTitle(startupFile: startupFile)
                            Group {
                                if state.isZshsAnswer {
                                    Text("From \(startupFile.abbreviatedPath), as zsh says")
                                } else {
                                    Text("From \(startupFile.abbreviatedPath)")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        AskZshButton()
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        settingsTitle(startupFile: startupFile)
                        Spacer(minLength: 8)
                        AskZshButton()
                    }
                    CopyableLines(
                        caption: Text("Run this once in Terminal to add Peel’s line to \(startupFile.abbreviatedPath). New windows then read the settings below."),
                        lines: [ShellFile.command(adding: shell.line, to: startupFile, home: .homeDirectory)]
                    )
                }
            } else if state.zshrcNotKnown {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    TitleWithState(note: InfoNote(
                        about: Text("Peel cannot tell which .zshrc zsh reads"),
                        detail: Text("Your startup files name its folder in a way Peel can read only by running them. Ask zsh to find out."),
                        isAlbum: false
                    )) {
                        Text("Peel cannot tell which .zshrc zsh reads")
                    } state: {
                        Image(systemName: "questionmark.circle.fill")
                            .foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    Spacer(minLength: 8)
                    AskZshButton()
                }
                .font(.body.weight(.semibold))
            } else if state.shell == .bash {
                Text("Terminal opens bash, so these zsh settings don’t apply.")
                    .foregroundStyle(.secondary)
            } else {
                Text("Terminal opens a shell other than zsh, so these settings don’t apply.")
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func settingsTitle(startupFile: URL) -> some View {
        TitleWithState(note: InfoNote(
            name: String(localized: "Peel’s settings file"),
            detail: Text("zsh reads these settings from a file Peel keeps, through one line in \(startupFile.abbreviatedPath). If you load tools such as fzf-tab there, put the line above them and below the lines of zsh-completions. Turn All Off empties the file Peel keeps."),
            footnote: Text(verbatim: shell.file.abbreviatedPath)
        )) {
            if state.isSourced {
                Text("zsh reads Peel’s settings")
            } else {
                Text("zsh doesn’t read Peel’s settings yet")
            }
        } state: {
            Image(systemName: state.isSourced ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
        }
        .font(.body.weight(.semibold))
    }
}

private struct PromptSection: View {
    @Environment(ShellLibrary.self) private var shell
    @Environment(TerminalLibrary.self) private var terminal
    let state: ShellLibrary.State

    var body: some View {
        let prompt = state.choices?.prompt
        let shown = prompt ?? shell.draft
        Section {
            PromptPreview(prompt: shown, theme: terminal.themeInUse, isDimmed: prompt == nil)
                .padding(.vertical, 4)
            TerminalSwitchRow(
                title: "Use Peel’s prompt",
                detail: "The prompt is what zsh shows before each command you type. Peel writes the one you build here in its own file, in place of the one zsh shows now.",
                footnote: shown.lines.joined(separator: "\n"),
                isOn: Binding(
                    get: { shell.state?.choices?.prompt != nil },
                    set: { shell.setPrompt($0 ? shell.draft : nil) }
                ),
                isDisabled: !shell.isOffered(Prompt(showsBranch: false))
            )
            Picker(selection: part(\.start)) {
                ForEach(Prompt.Start.allCases, id: \.self) { start in
                    Text(start.title).tag(start)
                }
            } label: {
                partTitle("Before the symbol", isOn: prompt != nil)
            }
            .disabled(prompt == nil)
            TerminalSwitchRow(
                title: "Git branch",
                detail: "In a Git repository, the prompt shows the branch you’re on, as zsh’s own vcs_info reads it.",
                footnote: Prompt.branchLines.joined(separator: "\n"),
                isOn: part(\.showsBranch),
                isDisabled: prompt == nil || !shell.isOffered(Prompt(showsBranch: true))
            )
            Picker(selection: part(\.symbol)) {
                ForEach(Prompt.Symbol.allCases, id: \.self) { symbol in
                    Text(verbatim: symbol.rawValue).tag(symbol)
                }
            } label: {
                partTitle("Symbol", isOn: prompt != nil)
            }
            .pickerStyle(.segmented)
            .disabled(prompt == nil)
            TerminalSwitchRow(
                title: "Red after a failed command",
                detail: "The symbol turns red when the command before it failed, so a failure stands out.",
                footnote: nil,
                isOn: part(\.turnsRedAfterAFailure),
                isDisabled: prompt == nil
            )
            TerminalSwitchRow(
                title: "Command on its own line",
                detail: "The symbol starts a line of its own, so the command always has the whole width of the window.",
                footnote: nil,
                isOn: part(\.isOnItsOwnLine),
                isDisabled: prompt == nil
            )
        } header: {
            Text("Prompt")
        } footer: {
            if prompt != nil, let notice = Self.notice(in: state) {
                NotedStatus(title: notice.title, note: notice.note, tint: .accentColor)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("The colors are the Terminal theme’s.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Why zsh shows another prompt than Peel's, as zsh answered: Peel's line not read yet, a function that sets it
    /// before each command, or a line after Peel's; when zsh wasn't asked or didn't answer, what the startup file says.
    private static func notice(in state: ShellLibrary.State) -> (title: Text, note: Text?)? {
        guard let startupFile = state.startupFile else { return nil }
        guard state.isSourced else {
            return (Text("zsh shows this prompt once Peel’s line is in \(startupFile.abbreviatedPath)."), nil)
        }
        let afterPeels = Text("Your \(startupFile.abbreviatedPath) sets its own prompt after Peel’s line, so zsh shows that one.")
        guard let shown = state.shownPrompt, let asked = state.promptAskedAbout else {
            if state.setsItsOwnPrompt { return (afterPeels, nil) }
            return state.codeRunAfterPeels.map { line in
                (Text(ShellTab.mayShowAnother), Text("After the line for Peel, the line \(Text(verbatim: line).monospaced()) runs other code, which can set the prompt. Ask zsh to learn which prompt it shows."))
            }
        }
        guard shown.prompt != asked else { return nil }
        if let function = shown.setBeforeEachCommandBy.last {
            return (
                Text("Your zsh sets its own prompt"),
                Text("A function it runs before each command, \(function), sets the prompt, so zsh shows that one.")
            )
        }
        return state.setsItsOwnPrompt
            ? (afterPeels, nil)
            : (Text("Your zsh sets its own prompt after Peel’s file is read, so zsh shows that one."), nil)
    }

    private func partTitle(_ title: LocalizedStringResource, isOn: Bool) -> some View {
        Text(title)
            .font(.body.weight(.semibold))
            .foregroundStyle(isOn ? .primary : .tertiary)
    }

    private func part<Value>(_ keyPath: WritableKeyPath<Prompt, Value>) -> Binding<Value> {
        Binding(
            get: { (shell.state?.choices?.prompt ?? shell.draft)[keyPath: keyPath] },
            set: { value in
                var prompt = shell.state?.choices?.prompt ?? shell.draft
                prompt[keyPath: keyPath] = value
                shell.setPrompt(prompt)
            }
        )
    }
}

private struct AskZshButton: View {
    @Environment(ShellLibrary.self) private var shell

    var body: some View {
        BusyShown(isBusy: shell.isAskingZsh) { isShown in
            HStack(spacing: 6) {
                if isShown {
                    ProgressView()
                        .controlSize(.small)
                }
                Button("Ask zsh") {
                    Task { await shell.askZsh() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(isShown)
                .help("Starts zsh as Terminal does, running your startup files, to learn which .zshrc it reads and which prompt it shows. Until then Peel reads those files only as text.")
            }
            .font(.body)
        }
    }
}
