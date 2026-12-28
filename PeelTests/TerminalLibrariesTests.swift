import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

private final class FakeTerminalSettings: TerminalSettingsStoring {
    var isTerminalOpen = false
    var isManaged = false
    var storedProfiles: [String: [String: Any]]? = [:]
    var names: [TerminalProfileRole: String] = [:]
    var shellSetting: String?
    var hasSetItselfUp = true
    var initialProfileName: String? = "Clear Dark"

    func profiles() -> [String: [String: Any]]? { storedProfiles }

    func setProfiles(_ profiles: [String: [String: Any]]) -> Bool {
        storedProfiles = profiles
        return true
    }

    func profileName(for role: TerminalProfileRole) -> String? { names[role] }

    func setProfileName(_ name: String?, for role: TerminalProfileRole) -> Bool {
        names[role] = name
        return true
    }

    func shell() -> String? { shellSetting }
}

struct TerminalLibrariesTests {
    private func madeUpHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appending(
            path: "TerminalLibrariesTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func unreadableFile(at url: URL) throws -> Int {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let bytes = Data(repeating: UInt8(ascii: "#"), count: 65 * 1_024)
        try bytes.write(to: url)
        return bytes.count
    }

    private func size(of url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.size] as? Int)
    }

    @Test func turnAllOffOnTheShellTabLeavesAFileItCouldNotRead() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let library = ShellLibrary(folder: folder, home: home)
        let bytes = try unreadableFile(at: library.file)

        await library.refresh()
        #expect(library.state?.choices == nil)
        library.turnAllOff()

        #expect(try size(of: library.file) == bytes)
    }

    @Test func turnAllOffOnTheSSHTabLeavesAFileItCouldNotRead() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let library = SSHLibrary(folder: folder, home: home)
        let bytes = try unreadableFile(at: library.file)

        await library.refresh()
        #expect(library.state?.settings == nil)
        library.turnAllOff()

        #expect(try size(of: library.file) == bytes)
    }

    @Test func theShellTabAsksZshWhichPromptItShowsOnlyWhilePeelsPromptIsOn() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try ("precmd() { PROMPT='mine> ' }\n" + library.line + "\n")
            .write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        try "export ZDOTDIR=\"$HOME\"\n".write(to: home.appending(path: ".zshenv"), atomically: true, encoding: .utf8)

        await library.refresh()
        await library.askZsh()
        #expect(library.state?.line == .read)
        #expect(library.state?.shownPrompt == nil)

        library.setPrompt(Prompt())
        await library.refresh()
        #expect(library.state?.shownPrompt == nil)
        await library.askZsh()
        #expect(library.state?.shownPrompt?.setBeforeEachCommandBy == ["precmd"])
        #expect(library.state?.shownPrompt?.prompt == "mine> ")
    }

    @Test func theShellTabReadsTheStartupFilesAwayFromTheMainThread() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try String(repeating: "alias tide='echo \"$HOME\"' # words\n", count: 5_000)
            .write(to: home.appending(path: "long.sh"), atomically: true, encoding: .utf8)
        try "source \"$HOME/long.sh\"\n".write(to: home.appending(path: ".zshenv"), atomically: true, encoding: .utf8)
        await library.refresh()
        let setting = try #require(ShellSetting.allCases.first)

        var isRead = false
        let reading = Task {
            await library.refresh()
            isRead = true
        }
        await Task.yield()
        #expect(!isRead, "the main thread waited for the startup files")
        library.set(setting, to: true)
        await reading.value

        #expect(library.state?.choices?.settings == [setting], "a switch clicked meanwhile went back")
    }

    @Test func onlyZshSaysThatItReadsPeelsSettings() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        let zshrc = home.appending(path: ".zshrc")
        func write(_ text: String) throws { try text.write(to: zshrc, atomically: true, encoding: .utf8) }

        try write(library.line + "\n")
        await library.refresh()
        #expect(library.state?.line == .written)
        await library.askZsh()
        #expect(library.state?.line == .read)
        library.forgetZshAnswer()
        await library.refresh()
        #expect(library.state?.line == .written)

        try write("return\n" + library.line + "\n")
        await library.askZsh()
        #expect(library.state?.line == .passedBy)
        // The answer was about the text zsh read.
        try write(library.line + "\n")
        await library.refresh()
        #expect(library.state?.line == .written)

        try write("source \"$HOME/more.zsh\"\n")
        try (library.line + "\n").write(to: home.appending(path: "more.zsh"), atomically: true, encoding: .utf8)
        await library.refresh()
        #expect(library.state?.line == .missing)
        await library.askZsh()
        #expect(library.state?.line == .read)
    }

    @Test func aLineWhoseFilePeelCannotMakeOrReadIsNotSaidToBePassedBy() async throws {
        let home = try madeUpHome()
        let support = home.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        func allow(_ permissions: Int, on url: URL) throws {
            let path = url.path(percentEncoded: false)
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
        }
        defer {
            try? allow(0o755, on: support)
            try? FileManager.default.removeItem(at: home)
        }
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: support.appending(path: "Peel"), home: home, terminal: terminal)
        try (library.line + "\n").write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

        try allow(0o555, on: support)
        await library.askZsh()
        #expect(library.state?.line == .written)
        #expect(library.whyRefused != nil && library.unsaid == nil)

        try allow(0o755, on: support)
        await library.askZsh()
        #expect(library.state?.line == .read)
        #expect(library.whyRefused == nil)

        try allow(0, on: library.file)
        await library.askZsh()
        #expect(library.state?.line == .written)
        #expect(library.state?.whyUnreadable != nil && library.unsaid == nil)
    }

    @Test func theShellTabAsksForAnAskZshOnlyWhileOneCanTell() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try (library.line + "\n").write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        func asksForIt(whileZshIsSilent: Bool = false) throws -> Bool {
            var state = try #require(library.state)
            if whileZshIsSilent { state.known = nil }
            let row = ShellLineRow(state: state).environment(library)
            let heard = VoiceOverHears(in: row, size: CGSize(width: 700, height: 200))
            #expect(state.line == .written && heard.buttons.contains("Ask zsh"))
            #expect(!heard.values.contains { $0.hasPrefix("Run this once in Terminal") }, "the line is there already")
            return heard.values.contains(String(localized: "Ask zsh to make sure that it reads the line."))
        }

        await library.refresh()
        #expect(try asksForIt())
        #expect(try !asksForIt(whileZshIsSilent: true), "Peel asks a zsh that does not start by itself")

        let leaves = home.appending(path: ".zprofile")
        try "exit 3\n".write(to: leaves, atomically: true, encoding: .utf8)
        await library.askZsh()
        #expect(try !asksForIt(), "it was just asked, and the page says that it did not answer")

        try FileManager.default.removeItem(at: leaves)
        library.forgetZshAnswer()
        library.set(.autoCD, to: true)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0], ofItemAtPath: library.file.path(percentEncoded: false)
        )
        await library.refresh()
        #expect(try !asksForIt(), "zsh cannot read the file either")
    }

    /// A startup file that goes on to tmux leaves zsh with no one to answer which prompt it shows.
    @Test func anAskZshThatLearnsNoPromptSaysSo() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try (library.line + "\nif [[ -o interactive ]]; then exec /usr/bin/false; fi\n")
            .write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        await library.refresh()
        library.setPrompt(Prompt(showsBranch: false))

        await library.askZsh()

        #expect(library.state?.line == .read)
        #expect(library.state?.shownPrompt == nil)
        #expect(library.unsaid == .whichPromptItShows)
    }

    @Test func theShellTabNamesALineAfterPeelsThatMaySetThePrompt() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        let starship = "eval \"$(starship init zsh)\""
        try (library.line + "\n" + starship + "\n")
            .write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)

        await library.refresh()

        #expect(library.state?.codeRunAfterPeels == starship)
        #expect(library.state?.setsItsOwnPrompt == false)
        #expect(ShellTab.mayShowAnother.key == "Your zsh may set its own prompt")
    }

    @Test func theShellTabRunsNoStartupFileUntilZshIsAsked() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        let ran = home.appending(path: "ran")
        try "/usr/bin/touch '\(ran.path(percentEncoded: false))'\nexport ZDOTDIR=\"$(print -r -- $HOME)/zsh\"\n"
            .write(to: home.appending(path: ".zshenv"), atomically: true, encoding: .utf8)
        let byZsh = home.appending(path: "zsh/.zshrc").path(percentEncoded: false)

        await library.refresh()
        #expect(!FileManager.default.fileExists(atPath: ran.path(percentEncoded: false)))
        #expect(library.state?.startupFile == nil)
        #expect(library.state?.zshrcNotKnown == true)

        await library.askZsh()
        #expect(FileManager.default.fileExists(atPath: ran.path(percentEncoded: false)))
        #expect(library.state?.startupFile?.path(percentEncoded: false) == byZsh)

        await library.refresh()
        #expect(library.state?.startupFile?.path(percentEncoded: false) == byZsh)
        #expect(library.state?.zshrcNotKnown == false)
        library.forgetZshAnswer()
        await library.refresh()
        #expect(library.state?.startupFile == nil)
        #expect(library.state?.zshrcNotKnown == true)
    }

    @Test func anAnswerZshGivesAfterThePageWentAwayIsNotKept() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try "sleep 2\nexport ZDOTDIR=\"$(print -r -- $HOME)/zsh\"\n"
            .write(to: home.appending(path: ".zshenv"), atomically: true, encoding: .utf8)
        await library.refresh()

        let asking = Task { await library.askZsh() }
        await Task.yield()
        #expect(library.isAskingZsh)
        library.forgetZshAnswer()
        await asking.value
        await library.refresh()

        #expect(library.state?.startupFile == nil)
        #expect(library.state?.zshrcNotKnown == true)
    }

    @Test func zshShowingPeelsPromptStillShowsItOnceItsPartsChange() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try (library.line + "\n").write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        try "export ZDOTDIR=\"$HOME\"\n".write(to: home.appending(path: ".zshenv"), atomically: true, encoding: .utf8)
        await library.refresh()
        library.setPrompt(Prompt())
        await library.askZsh()
        #expect(library.state?.shownPrompt?.prompt == Prompt().value)
        #expect(library.state?.promptAskedAbout == Prompt().value)

        var changed = Prompt()
        changed.isOnItsOwnLine.toggle()
        library.setPrompt(changed)
        await library.refresh()

        #expect(library.state?.promptAskedAbout == Prompt().value)
        #expect(library.state?.shownPrompt?.prompt == library.state?.promptAskedAbout)
    }

    @Test func aSwitchTurnedOnWhileZshAnswersStaysOn() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try ("sleep 3\n" + library.line + "\n")
            .write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)
        try "export ZDOTDIR=\"$HOME\"\n".write(to: home.appending(path: ".zshenv"), atomically: true, encoding: .utf8)
        await library.refresh()
        library.setPrompt(Prompt())

        let reading = Task { await library.askZsh() }
        try await Task.sleep(for: .seconds(1))
        library.set(.autoCD, to: true)
        await reading.value

        #expect(library.state?.choices?.settings.contains(.autoCD) == true)
        library.set(.comments, to: true)
        #expect(ShellFile.read(library.file)?.settings == [.autoCD, .comments])
    }

    @Test func aReadingCutShortIsNoAnswerFromZshOrSSH() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        let shell = ShellLibrary(folder: folder, home: home, terminal: terminal)
        let ssh = SSHLibrary(folder: folder, home: home)

        let reading = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await shell.refresh()
            await ssh.refresh()
        }
        await reading.value

        #expect(shell.state == nil)
        #expect(ssh.state == nil)
    }

    @Test func afterAnAskZshWithNoAnswerTheSwitchesStayOnAndOnlyAskZshAsksAgain() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/zsh"
        try "exit 3\n".write(to: home.appending(path: ".zprofile"), atomically: true, encoding: .utf8)
        let shell = ShellLibrary(folder: folder, home: home, terminal: terminal)

        await shell.refresh()
        await shell.askZsh()
        #expect(shell.unsaid == .whetherItReadsPeelsFile)
        #expect(shell.isOffered(.longHistory))
        await shell.refresh()
        #expect(shell.unsaid == .whetherItReadsPeelsFile)
        let note = ShellTab.didNotAnswer(known: shell.state?.known, unsaid: shell.unsaid)
        #expect(note?.note.key.contains("off until") == false)
        #expect(note?.note.key.contains("your startup files") == true)
        let silent = ShellTab.didNotAnswer(known: nil, unsaid: .whetherItReadsPeelsFile)
        #expect(silent?.title.key == TerminalPage.didNotAnswer("zsh").key)
        #expect(silent?.note.key == TerminalPage.offUntilItAnswers.key)
    }

    @Test func theToolsForTheShellSayTheirZshLinesDontApplyWhenTerminalOpensBash() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/bash"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)

        await library.refresh()

        #expect(ToolsTab.shellNote(library.state, zshrc: "~/.zshrc").text.key.contains("do not apply"))
        #expect(ToolsTab.shellNote(nil, zshrc: "~/.zshrc").text.key == ToolsTab.linesGoIn("~/.zshrc").key)
        #expect(ToolsTab.shellNote(nil, zshrc: "~/.zshrc").note == nil)
    }

    @Test func theShellTabLooksForNoZshrcWhenTerminalOpensBash() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let folder = home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory)
        let terminal = FakeTerminalSettings()
        terminal.shellSetting = "/bin/bash"
        let library = ShellLibrary(folder: folder, home: home, terminal: terminal)
        try (library.line + "\n").write(to: home.appending(path: ".zshrc"), atomically: true, encoding: .utf8)

        await library.refresh()
        #expect(library.state?.shell == .bash)
        #expect(library.state?.startupFile == nil)
        #expect(library.state?.line == .missing)
    }

    @Test func theTerminalTabKnowsFromTheStartWhenTerminalsProfilesCannotBeRead() throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let defaults = made.defaults
        let terminal = FakeTerminalSettings()
        let theme = TerminalThemeCatalog.all[0]
        terminal.names = [.newWindows: theme.profileName, .startup: theme.profileName]
        terminal.storedProfiles = nil

        let library = TerminalLibrary(settings: terminal, defaults: defaults, home: home)

        #expect(library.areProfilesUnreadable)
        #expect(library.themeInUse == theme)
        #expect(library.options == nil)
        #expect(!library.wasRefused)

        terminal.storedProfiles = [theme.profileName: ["name": theme.profileName]]
        library.refresh()
        #expect(!library.areProfilesUnreadable)
        #expect(library.options == [])
    }

    @Test func saysWhenTerminalOpensWithAProfileOtherThanNewWindows() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let theme = try #require(TerminalThemeCatalog.all.first)
        let terminal = FakeTerminalSettings()
        terminal.names = [.newWindows: theme.profileName, .startup: "Basic"]

        let library = TerminalLibrary(settings: terminal, defaults: made.defaults)
        #expect(library.themeInUse == theme)
        #expect(library.opensWith == "Basic")

        terminal.names[.startup] = theme.profileName
        library.refresh()
        #expect(library.opensWith == nil)

        terminal.names[.startup] = nil
        library.refresh()
        #expect(library.opensWith == nil)
    }

    @Test func putBackStandsOnEveryCardOnceNoThemeIsInUse() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let themes = TerminalThemeCatalog.all
        let terminal = FakeTerminalSettings()
        terminal.names = [.newWindows: "Pro", .startup: "Pro"]
        terminal.storedProfiles = ["Basic": ["name": "Basic"], "Pro": ["name": "Pro"]]
        let library = TerminalLibrary(settings: terminal, defaults: made.defaults)
        let says = { ThemeBookActions.state(of: themes[1], in: library).map { String(localized: $0) } }
        #expect(!library.offersPutBack(on: themes[0]))

        library.perform(.use(themes[0]))
        #expect(library.offersPutBack(on: themes[0]) && !library.offersPutBack(on: themes[1]))

        terminal.names[.newWindows] = "Basic"
        library.refresh()
        #expect(library.offersPutBack(on: themes[0]) && library.offersPutBack(on: themes[1]))
        #expect(library.puttingBack == .givesBackAProfile)
        #expect(says() == "New Terminal windows use Basic, while Terminal opens with \(themes[0].name).")

        library.perform(.putBack)
        #expect(terminal.names == [.newWindows: "Basic", .startup: "Pro"])
        #expect(!library.offersPutBack(on: themes[0]))
        #expect(says() == "New Terminal windows use Basic.")
    }

    @Test func aRefusalIsForgottenWhenThePageGoes() throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let defaults = made.defaults
        let terminal = FakeTerminalSettings()
        let library = TerminalLibrary(settings: terminal, defaults: defaults, home: home)
        terminal.storedProfiles = nil

        library.perform(.use(TerminalThemeCatalog.all[0]))
        #expect(library.areProfilesUnreadable)
        library.forgetRefusal()
        #expect(!library.wasRefused)
    }

    @Test func aToolIsInstalledThoughPeelWontRunTheBrewThatInstalledIt() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let prefix = home.appending(path: "homebrew", directoryHint: .isDirectory)
        let tool = try #require(TerminalTool.allCases.first)
        let formula = try #require(tool.formulae.first)
        try FileManager.default.createDirectory(
            at: prefix.appending(path: "opt/\(formula)", directoryHint: .isDirectory), withIntermediateDirectories: true
        )
        let refused = HomebrewChoice.Unrunnable(
            brew: prefix.appending(path: "bin/brew"), refusal: .ownedByAnotherAccount(owner: nil)
        )

        #expect(await TerminalToolLibrary.installed(for: .init(refused: refused)).contains(tool))
        #expect(await TerminalToolLibrary.installed(for: .init(unrunnable: refused)).contains(tool))
        #expect(await TerminalToolLibrary.installed(for: .init(prefix: prefix)).contains(tool))
        #expect(await TerminalToolLibrary.installed(for: .init()).isEmpty)
    }

    @Test func aToolsLinesNameTheFolderOfTheBrewPeelWontRun() {
        let refused = HomebrewChoice.Unrunnable(
            brew: URL(filePath: "/org.example/brew/bin/brew"), refusal: .ownedByAnotherAccount(owner: nil)
        )
        let running = URL(filePath: "/org.example/other/", directoryHint: .isDirectory)
        typealias Brew = HomebrewChoice.Unrunnable
        func folder(_ prefix: URL?, _ refused: Brew?, _ unrunnable: Brew?) -> String? {
            TerminalToolLibrary.State(prefix: prefix, unrunnable: unrunnable, refused: refused)
                .folder?.path(percentEncoded: false)
        }

        #expect(folder(nil, refused, nil) == "/org.example/brew/")
        #expect(folder(nil, nil, refused) == "/org.example/brew/")
        #expect(folder(running, refused, nil) == "/org.example/other/")
        #expect(folder(nil, nil, nil) == nil)
    }

    @Test func aToolsAvailabilityIsNotKnownWhileHomebrewIsAsked() {
        let fzf = HomebrewPackage(name: "fzf", kind: .formula)
        let catalog = TerminalToolLibrary.Catalog(known: ["fzf"], packages: [fzf])
        #expect(TerminalToolLibrary.availability(of: .fzf, in: .asking) == nil)
        #expect(TerminalToolLibrary.availability(of: .fzf, in: .notAsked) == .available)
        #expect(TerminalToolLibrary.availability(of: .fzf, in: .answered(catalog)) == .available)
        #expect(TerminalToolLibrary.availability(of: .fzfTab, in: .answered(catalog)) == .unknownToHomebrew)
        #expect(TerminalToolLibrary.availability(of: .fzfTab, in: .notAsked) == .available)
    }

    @Test func aGitThatWentAwayIsLookedForAgain() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let git = home.appending(path: "git")
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: git)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path(percentEncoded: false))
        let found = GitConfig(executable: git, home: home)
        let library = GitLibrary(home: home, defaults: made.defaults, finding: {
            FileManager.default.isExecutableFile(atPath: git.path(percentEncoded: false)) ? found : nil
        })
        await library.refresh()
        #expect(library.state?.isInstalled == true)

        try FileManager.default.removeItem(at: git)
        await library.refresh()

        #expect(library.state?.isInstalled == false)
    }

    @Test func aGitRefusalIsForgottenWhenThePageGoes() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let git = home.appending(path: "git")
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: git)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path(percentEncoded: false))
        let library = GitLibrary(home: home, defaults: made.defaults) { GitConfig(executable: git, home: home) }
        await library.refresh()

        library.set(.rebaseOnPull, to: true)
        await library.refresh()
        #expect(library.wasRefused)

        library.forgetRefusal()
        #expect(!library.wasRefused)
    }

    @Test func aSettingTheOtherGlobalFileSetsShowsAsGitAppliesIt() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        try Data().write(to: home.appending(path: ".gitconfig"))
        let other = home.appending(path: ".config/git/config")
        try FileManager.default.createDirectory(
            at: other.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data("[pull]\n\trebase = true\n".utf8).write(to: other)
        let library = GitLibrary(home: home, defaults: made.defaults)

        await library.refresh()

        #expect(library.setElsewhere(.rebaseOnPull) == .otherGlobalFile)
        #expect(library.showsOn(.rebaseOnPull))
    }

    @Test func aGitChangeSavesTheLedgerInTheStoreItWasGiven() async throws {
        let home = try madeUpHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let defaults = made.defaults
        let library = GitLibrary(home: home, defaults: defaults)
        await library.refresh()
        let state = try #require(library.state)
        #expect(state.isInstalled)
        let standardBefore = UserDefaults.standard.dictionary(forKey: GitLibrary.ledgerKey)

        library.set(.rebaseOnPull, to: true)
        #expect(library.isOn(.rebaseOnPull))
        await library.refresh()

        #expect(library.isOn(.rebaseOnPull))
        let written = try #require(defaults.dictionary(forKey: GitLibrary.ledgerKey)?["written"] as? [String: String])
        #expect(written["pull.rebase"] == "true")
        #expect(UserDefaults.standard.dictionary(forKey: GitLibrary.ledgerKey) == nil || standardBefore != nil)

        library.set(.rebaseOnPull, to: false)
        await library.refresh()
        #expect(!library.isOn(.rebaseOnPull))
        #expect((defaults.dictionary(forKey: GitLibrary.ledgerKey)?["written"] as? [String: String])?.isEmpty == true)
    }
}
