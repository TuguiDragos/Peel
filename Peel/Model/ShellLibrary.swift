import Foundation
import Observation
import PeelCore

@Observable
final class ShellLibrary {
    /// The line that has zsh read Peel's file. The text of the startup file says whether it is written, and only zsh
    /// whether it gets to it, so `read` and `passedBy` are answers of zsh.
    enum PeelsLine {
        case missing, written, read, passedBy
    }

    struct State: Equatable {
        var shell: ShellSessions?
        /// The `.zshrc` zsh reads, once known: zsh answered, or its startup files' text says it plainly.
        var startupFile: URL?
        /// True while zsh's startup files give ZDOTDIR a value their text can't settle and zsh hasn't been asked.
        var zshrcNotKnown = false
        var choices: ShellFile.Choices?
        /// Why Peel's file can't be read, while `choices` is nil, when Peel knows.
        var whyUnreadable: FileProblem?
        var line = PeelsLine.missing
        var setsItsOwnPrompt: Bool
        /// A line after Peel's that runs other code, which may set the prompt while zsh hasn't been asked.
        var codeRunAfterPeels: String?
        /// What zsh answered when asked which prompt it shows, asked only while Peel's prompt is on.
        var shownPrompt: ShellSessions.ShownPrompt?
        /// Peel's prompt when zsh was asked, which its answer is about.
        var promptAskedAbout: String?
        var known: Set<String>?

        var isZsh: Bool {
            if case .zsh = shell { true } else { false }
        }
    }

    enum Unsaid { case whetherItReadsPeelsFile, whichPromptItShows }

    private struct ZshAnswer {
        let shell: ShellSessions
        let startupFile: URL
        /// What the startup file held as zsh was asked. `readsPeelsFile` is about that text alone.
        let text: String?
        let readsPeelsFile: Bool?
        let shownPrompt: ShellSessions.ShownPrompt?
        let promptAskedAbout: String?
    }

    let file: URL
    private let home: URL
    private let terminal: any TerminalSettingsStoring
    private(set) var state: State?
    /// Why Peel's file couldn't be saved, until the page forgets it.
    private(set) var whyRefused: FileProblem?
    private(set) var draft = Prompt()
    private(set) var isAskingZsh = false
    private(set) var unsaid: Unsaid?
    private var zshAnswer: ZshAnswer?
    private var answersForgotten = 0
    private var readings = 0

    init(
        folder: URL = PeelFolder.url,
        home: URL = .homeDirectory,
        terminal: any TerminalSettingsStoring = TerminalSettings()
    ) {
        file = ShellFile.url(in: folder)
        self.home = home
        self.terminal = terminal
    }

    var line: String {
        ShellFile.line(sourcing: file, home: home)
    }

    var hasSomethingOn: Bool {
        state?.choices.map { !$0.settings.isEmpty || $0.prompt != nil } ?? false
    }

    /// Runs none of the startup files: only `askZsh()` starts zsh with them.
    func refresh() async {
        var known = state?.known
        if known == nil {
            known = await ShellFile.knownToZsh()
        }
        readings += 1
        let reading = readings
        let shell = ShellSessions.inTerminal(terminal, home: home)
        let byTheText = await shell?.zshrcByTheText(home: home)
        // A reading stopped because the page went away isn't zsh not answering, and a later one may have overtaken it.
        guard !Task.isCancelled, reading == readings else { return }
        let answer = zshAnswer.flatMap { $0.shell == shell ? $0 : nil }
        show(shell, startupFile: answer?.startupFile ?? byTheText, answer: answer, known: known)
    }

    func askZsh() async {
        guard !isAskingZsh, let shell = ShellSessions.inTerminal(terminal, home: home) else { return }
        isAskingZsh = true
        defer { isAskingZsh = false }
        let forgotten = answersForgotten
        let known = if let known = state?.known { known } else { await ShellFile.knownToZsh() }
        let named = await shell.zshrc(home: home)
        let text = named.flatMap(ShellFile.text(of:))
        let peels = ShellFile.read(file)?.prompt?.value
        // Peel's line reads only a file zsh can read, so without one zsh could not say whether it gets to the line.
        if file.isMissing { whyRefused = ShellFile.write(ShellFile.Choices(), to: file) }
        let zshCanReadPeelsFile = FileManager.default.isReadableFile(atPath: file.path(percentEncoded: false))
        let window: ShellSessions.NewWindow? = if named != nil {
            await shell.newWindow(askedAbout: file, andItsPrompt: peels != nil, home: home)
        } else {
            nil
        }
        let startupFile = window?.startupFile ?? named
        let byTheText = startupFile == nil ? await shell.zshrcByTheText(home: home) : nil
        guard !Task.isCancelled, forgotten == answersForgotten else { return }
        zshAnswer = startupFile.map {
            ZshAnswer(
                shell: shell, startupFile: $0, text: $0 == named ? text : ShellFile.text(of: $0),
                readsPeelsFile: zshCanReadPeelsFile ? window?.readsTheFile : nil,
                shownPrompt: window?.prompt, promptAskedAbout: window?.prompt == nil ? nil : peels
            )
        }
        unsaid = if !zshCanReadPeelsFile {
            nil
        } else if window?.readsTheFile == nil {
            .whetherItReadsPeelsFile
        } else {
            peels != nil && window?.prompt == nil ? .whichPromptItShows : nil
        }
        show(shell, startupFile: startupFile ?? byTheText, answer: zshAnswer, known: known)
    }

    func forgetZshAnswer() {
        zshAnswer = nil
        unsaid = nil
        answersForgotten += 1
    }

    private func show(_ shell: ShellSessions?, startupFile: URL?, answer: ZshAnswer?, known: Set<String>?) {
        let isWritten = startupFile.map { ShellFile.isSourced(file, from: $0, home: home) } ?? false
        let isStillAsAsked = startupFile.map { ShellFile.text(of: $0) == answer?.text } ?? false
        let line: PeelsLine = switch isStillAsAsked ? answer?.readsPeelsFile : nil {
        case true?: .read
        case false?: isWritten ? .passedBy : .missing
        case nil: isWritten ? .written : .missing
        }
        // Read after zsh answered, which takes as long as the person's startup files: a switch can change it meanwhile.
        let choices = ShellFile.read(file)
        var isZsh = false
        if case .zsh = shell { isZsh = true }
        state = State(
            shell: shell,
            startupFile: startupFile,
            zshrcNotKnown: isZsh && startupFile == nil,
            choices: choices,
            whyUnreadable: choices == nil ? ShellFile.whyUnreadable(file) : nil,
            line: line,
            setsItsOwnPrompt: startupFile.map { ShellFile.setsItsOwnPrompt(after: file, in: $0, home: home) } ?? false,
            codeRunAfterPeels: startupFile.flatMap { ShellFile.codeRunAfter(file, in: $0, home: home) },
            shownPrompt: answer?.shownPrompt,
            promptAskedAbout: answer?.promptAskedAbout,
            known: known
        )
        if let prompt = choices?.prompt {
            draft = prompt
        }
    }

    func isOffered(_ setting: ShellSetting) -> Bool {
        guard let state, state.isZsh, state.choices != nil else { return false }
        return state.known.map(setting.isKnown(by:)) == true
    }

    func isOffered(_ prompt: Prompt) -> Bool {
        guard let state, state.isZsh, state.choices != nil else { return false }
        return state.known.map(prompt.isKnown(by:)) == true
    }

    func set(_ setting: ShellSetting, to isOn: Bool) {
        guard var choices = state?.choices else { return }
        if isOn {
            choices.settings.insert(setting)
        } else {
            choices.settings.remove(setting)
        }
        write(choices)
    }

    func setPrompt(_ prompt: Prompt?) {
        guard var choices = state?.choices else { return }
        if let prompt {
            draft = prompt
        }
        choices.prompt = prompt
        write(choices)
    }

    /// Empties Peel's file, never one it could not read: what is in that one is not known.
    func turnAllOff() {
        guard state?.choices != nil else { return }
        write(ShellFile.Choices())
    }

    func forgetRefusal() {
        whyRefused = nil
    }

    private func write(_ choices: ShellFile.Choices) {
        whyRefused = ShellFile.write(choices, to: file)
        let written = ShellFile.read(file)
        state?.choices = written
        state?.whyUnreadable = written == nil ? ShellFile.whyUnreadable(file) : nil
    }
}
