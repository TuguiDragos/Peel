import Darwin
import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct ShellFileTests {
    static let inEffect: [ShellSetting: String] = [
        .longHistory: "(( HISTSIZE == 50000 && SAVEHIST == 50000 ))",
        .sharedHistory: "[[ -o sharehistory ]]",
        .timedHistory: "[[ -o extendedhistory ]]",
        .noRepeats: "[[ -o histignorealldups ]]",
        .spaceHides: "[[ -o histignorespace ]]",
        .tidyHistory: "[[ -o histreduceblanks ]]",
        .verifyRecall: "[[ -o histverify ]]",
        .lockedHistory: "[[ -o histfcntllock ]]",
        .comments: "[[ -o interactivecomments ]]",
        .prefixSearch: """
            [[ $(bindkey '^[[A') == *' up-line-or-beginning-search' && $(bindkey '^[OA') == *' up-line-or-beginning-search' \
            && $(bindkey '^[[B') == *' down-line-or-beginning-search' && $(bindkey '^[OB') == *' down-line-or-beginning-search' ]]
            """,
        .pathWords: "[[ $WORDCHARS != */* ]]",
        .autoCD: "[[ -o autocd ]]",
        .folderStack: "[[ -o autopushd && -o pushdignoredups ]]",
        .completionMenu: "(( $+functions[compdef] )) && [[ $(zstyle -L ':completion:*' menu) == *' menu select' ]]",
        .anyCase: "(( $+functions[compdef] )) && [[ $(zstyle -L ':completion:*' matcher-list) == *\"'m:{a-zA-Z}={A-Za-z}'\" ]]",
        .colorfulLs: "[[ ${(t)CLICOLOR} == *export* && $CLICOLOR == 1 ]]",
    ]

    @Test func everySettingIsInEffectInANewShellOnceItIsOnAndNotBefore() throws {
        let shell = try ZshHome()
        #expect(Set(Self.inEffect.keys) == Set(ShellSetting.allCases))
        for setting in ShellSetting.allCases {
            let check = try #require(Self.inEffect[setting])
            #expect(ShellFile.write(.init(), to: shell.peelFile) == nil)
            #expect(try shell.answers(check) == false, "\(setting)")
            #expect(ShellFile.write(.init(settings: [setting]), to: shell.peelFile) == nil)
            #expect(try shell.answers(check) == true, "\(setting)")
        }
    }

    @Test func everySettingAtOnceIsInEffectWithoutAnError() throws {
        let shell = try ZshHome()
        #expect(ShellFile.write(.init(settings: Set(ShellSetting.allCases)), to: shell.peelFile) == nil)
        let all = ShellSetting.allCases.compactMap { Self.inEffect[$0] }.map { "{ \($0) }" }.joined(separator: " && ")
        #expect(try shell.answers(all))
    }

    @Test func upAndDownFindTheCommandsThatStartWithWhatWasTyped() throws {
        let shell = try ZshHome(thenRun: ["PS1='ready> '"])
        #expect(ShellFile.write(.init(settings: [.prefixSearch]), to: shell.peelFile) == nil)
        for up in ["\u{1B}[A", "\u{1B}OA"] {
            try "echo alpha\necho beta\n".write(to: shell.home.appending(path: ".zsh_history"), atomically: true, encoding: .utf8)
            let terminal = try PseudoTerminal()
            let process = Process()
            process.executableURL = URL(filePath: "/bin/zsh")
            process.arguments = ["-i"]
            process.environment = shell.environment
            let replica = FileHandle(fileDescriptor: terminal.replica, closeOnDealloc: false)
            process.standardInput = replica
            process.standardOutput = replica
            process.standardError = replica
            try process.run()
            terminal.read(until: "ready> ")
            terminal.type("echo al" + up + "\r")
            terminal.read(until: "\r\nalpha")
            terminal.type("exit\r")
            _ = terminal.everything()
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
            process.waitUntilExit()
            #expect(terminal.drawn.contains("\r\nalpha\r\n"), "\(up.debugDescription): \(terminal.drawn.debugDescription)")
            #expect(!terminal.drawn.contains("\r\nbeta\r\n"), "\(up.debugDescription)")
        }
    }

    @Test(.permissionsHold) func saysWhyItsFileCouldNotBeReadOrSaved() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Terminal")
        let closed = try directory.file("Terminal/zshrc", contents: Data("x".utf8))
        try directory.setPermissions(0o000, of: "Terminal/zshrc")
        defer { try? directory.setPermissions(0o644, of: "Terminal/zshrc") }

        #expect(ShellFile.read(closed) == nil)
        #expect(ShellFile.whyUnreadable(closed) == .failed(SystemError(domain: NSPOSIXErrorDomain, code: Int(EACCES))))
        #expect(ShellFile.whyUnreadable(folder.appending(path: "missing")) == nil)

        try directory.setPermissions(0o500, of: folder)
        defer { try? directory.setPermissions(0o755, of: folder) }
        let refusedWrite = SystemError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
        #expect(ShellFile.write(.init(), to: folder.appending(path: "zshrc 2")) == .failed(refusedWrite))
    }

    @Test func theFileReadsBackAsTheChoicesWrittenInIt() {
        for setting in ShellSetting.allCases {
            let choices = ShellFile.Choices(settings: [setting])
            #expect(ShellFile.choices(in: ShellFile.contents(of: choices)) == choices)
        }
        for prompt in Prompt.all {
            let choices = ShellFile.Choices(settings: Set(ShellSetting.allCases), prompt: prompt)
            #expect(ShellFile.choices(in: ShellFile.contents(of: choices)) == choices, "\(prompt)")
        }
        #expect(ShellFile.choices(in: ShellFile.contents(of: .init())) == .init())
    }

    @Test func aMissingFileHasNothingOnAndOneThatCannotBeReadIsNotKnown() throws {
        let directory = try TemporaryDirectory()
        let file = ShellFile.url(in: directory.url)
        #expect(ShellFile.read(file) == .init())
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
        #expect(ShellFile.read(file) == nil)
    }

    @Test func writesNeitherOverALinkNorWhereItLeads() throws {
        let directory = try TemporaryDirectory()
        let file = ShellFile.url(in: directory.url)
        let theirs = directory.url.appending(path: "theirs")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "theirs\n".write(to: theirs, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: theirs)
        #expect(ShellFile.write(.init(settings: [.comments]), to: file) == .aLink)
        #expect(try String(contentsOf: theirs, encoding: .utf8) == "theirs\n")
        #expect(try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true)
    }

    @Test func theLineIsFoundInTheStartupFileUnlessItIsACommentOrSpelledAnotherWay() throws {
        let shell = try ZshHome()
        let startup = shell.home.appending(path: ".zshrc")
        #expect(ShellFile.line(sourcing: shell.peelFile, home: shell.home)
            == "[[ -r \"$HOME/Library/Application Support/Peel/Terminal/zshrc\" ]] && source \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"")
        #expect(ShellFile.isSourced(shell.peelFile, from: startup, home: shell.home))
        let line = ShellFile.line(sourcing: shell.peelFile, home: shell.home)
        for (text, found) in [
            ("source ~/Library/Application\\ Support/Peel/Terminal/zshrc\n", true),
            ("export PATH=/opt/homebrew/bin:$PATH\n  . \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"\n", true),
            ("source \"${HOME}/Library/Application Support/Peel/Terminal/zshrc\"  # Peel\n", true),
            ("source '\(shell.peelFile.path(percentEncoded: false))'\n", true),
            ("# " + line + "\n", false),
            ("setopt AUTO_CD\n", false),
            ("export PATH=/opt/homebrew/bin:$PATH" + line + "\n", false),
            ("alias peelrc='open ~/Library/Application Support/Peel/Terminal/zshrc'\n", false),
            ("echo ~/Library/Application\\ Support/Peel/Terminal/zshrc\n", false),
            ("source \"~/Library/Application Support/Peel/Terminal/zshrc\"\n", false),
            ("[[ -r \"~/Library/Application Support/Peel/Terminal/zshrc\" ]] && source \"~/Library/Application Support/Peel/Terminal/zshrc\"\n", false),
            ("alias ll='ls -l' # source \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"\n", false),
            ("alias ll='ls -l#'; source \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"\n", true),
            ("true;# source \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"\n", false),
            ("true &&# source \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"\n", false),
            ("[[ -n ~/.zcompdump(#qN.mh+24) ]]; source \"$HOME/Library/Application Support/Peel/Terminal/zshrc\"\n", true),
        ] {
            try text.write(to: startup, atomically: true, encoding: .utf8)
            #expect(ShellFile.isSourced(shell.peelFile, from: startup, home: shell.home) == found, "\(text)")
        }
        try FileManager.default.removeItem(at: startup)
        #expect(!ShellFile.isSourced(shell.peelFile, from: startup, home: shell.home))
    }
}

struct ZshRequirementsTests {
    @Test func asksZshWithoutThePersonsStartupFiles() async throws {
        let directory = try TemporaryDirectory()
        try directory.file(".zshenv", contents: Data("print -r -- planted\n".utf8))
        let home = directory.url.path(percentEncoded: false)

        let known = try #require(await ZshRequirements.known(environment: ["HOME": home, "ZDOTDIR": home]))

        #expect(!known.contains("option:planted"))
    }

    @Test func theZshOnThisMacKnowsEverySettingAndEveryPrompt() async throws {
        let known = try #require(await ShellFile.knownToZsh())
        for setting in ShellSetting.allCases {
            #expect(setting.isKnown(by: known), "\(setting)")
        }
        for prompt in Prompt.all {
            #expect(prompt.isKnown(by: known), "\(prompt)")
        }
    }

    @Test func whatALineNeedsIsReadFromIt() {
        #expect(ZshRequirements.of(["setopt AUTO_PUSHD PUSHD_IGNORE_DUPS"]) == ["option:autopushd", "option:pushdignoredups"])
        #expect(ZshRequirements.of(["autoload -Uz vcs_info add-zsh-hook"]) == ["function:vcs_info", "function:add-zsh-hook"])
        #expect(ZshRequirements.of([ShellFile.completionSystem]) == ["function:compinit"])
        #expect(ZshRequirements.of(["HISTSIZE=50000", "zstyle ':completion:*' menu select"]).isEmpty)
        #expect(ShellSetting.completionMenu.requirements == ["function:compinit"])
    }

    @Test func aSettingOrPromptNeedingWhatZshDoesNotKnowIsNotOffered() async throws {
        let known = try #require(await ShellFile.knownToZsh())
        #expect(!ShellSetting.sharedHistory.isKnown(by: known.subtracting(["option:sharehistory"])))
        #expect(!ShellSetting.prefixSearch.isKnown(by: known.subtracting(["function:up-line-or-beginning-search"])))
        #expect(!Prompt(showsBranch: true).isKnown(by: known.subtracting(["function:vcs_info"])))
        #expect(Prompt(showsBranch: false).isKnown(by: []))
    }
}

struct PeelLinesCommandTests {
    private func run(_ command: String, home: URL) async throws -> Int32 {
        let answer = await Subprocess.run(
            "/bin/zsh",
            ["-f", "-c", command],
            environment: ["HOME": home.path(percentEncoded: false), "PATH": "/usr/bin:/bin"],
            timeout: 10
        )
        guard case .success(let output) = answer else { throw POSIXError(.EIO) }
        #expect(output.errorText.isEmpty, "\(output.errorText)")
        return output.status
    }

    @Test func theShellsCommandAddsTheLineAtTheEndOfZshrcAndPeelFindsIt() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url
        let file = ShellFile.url(in: home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory))
        let zshrc = home.appending(path: ".zshrc")
        let line = ShellFile.line(sourcing: file, home: home)
        let command = ShellFile.command(adding: line, to: zshrc, home: home)
        #expect(command.hasSuffix(" >> ~/.zshrc"))
        #expect(try await run(command, home: home) == 0)
        #expect(try String(contentsOf: zshrc, encoding: .utf8) == "\n" + line + "\n")
        #expect(ShellFile.isSourced(file, from: zshrc, home: home))
        try "setopt AUTO_CD\n".write(to: zshrc, atomically: true, encoding: .utf8)
        #expect(try await run(command, home: home) == 0)
        #expect(try String(contentsOf: zshrc, encoding: .utf8) == "setopt AUTO_CD\n\n" + line + "\n")
    }

    @Test func theShellsCommandKeepsTheLastLineOfAZshrcThatEndsWithoutANewline() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url
        let file = ShellFile.url(in: home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory))
        let zshrc = home.appending(path: ".zshrc")
        #expect(ShellFile.write(.init(settings: [.autoCD]), to: file) == nil)
        try Data("export PEEL_PROBE=1".utf8).write(to: zshrc)
        let line = ShellFile.line(sourcing: file, home: home)
        #expect(try await run(ShellFile.command(adding: line, to: zshrc, home: home), home: home) == 0)
        let answer = await Subprocess.run(
            "/bin/zsh",
            ["-i", "-c", "print -r -- $PEEL_PROBE; [[ -o autocd ]] && print on"],
            environment: ["HOME": home.path(percentEncoded: false), "ZDOTDIR": home.path(percentEncoded: false), "TERM": "xterm", "PATH": "/usr/bin:/bin"],
            timeout: 10
        )
        guard case .success(let output) = answer else { throw POSIXError(.EIO) }
        #expect(output.errorText.isEmpty, "\(output.errorText)")
        #expect(output.text == "1\non\n")
        #expect(ShellFile.isSourced(file, from: zshrc, home: home))
    }

    /// `compinit` asks at every new shell whether to use a folder of `fpath` others can write, as a Homebrew another
    /// administrator installed in `/usr/local` leaves; the line Peel writes leaves such a folder out without asking.
    @Test func theCompletionSystemPeelStartsAsksNothingAboutAFolderOthersCanWrite() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url
        let file = ShellFile.url(in: home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory))
        #expect(ShellFile.write(.init(settings: [.completionMenu]), to: file) == nil)
        let open = try directory.directory("site-functions")
        try directory.setPermissions(0o777, of: open)
        let source = "fpath=('\(open.path(percentEncoded: false))' $fpath); source '\(file.path(percentEncoded: false))'"

        let answer = await Subprocess.run(
            "/bin/zsh", ["-f", "-c", source + "; print $+functions[compdef]"],
            environment: ["HOME": home.path(percentEncoded: false), "PATH": "/usr/bin:/bin"], timeout: 10
        )

        guard case .success(let output) = answer else { throw POSIXError(.EIO) }
        #expect(output.errorText.isEmpty, "\(output.errorText)")
        #expect(output.text == "1\n")
    }

    @Test func theSSHCommandMakesAClosedFolderAndAddsTheLinesPeelFinds() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url
        let file = SSHFile.url(in: home.appending(path: "Library/Application Support/Peel", directoryHint: .isDirectory))
        let config = home.appending(path: ".ssh/config")
        let lines = SSHFile.lines(including: file, home: home)
        #expect(try await run(SSHFile.command(adding: lines, to: config, home: home), home: home) == 0)
        let folder = try FileManager.default.attributesOfItem(
            atPath: config.deletingLastPathComponent().path(percentEncoded: false)
        )
        #expect((folder[.posixPermissions] as? Int) == 0o700)
        #expect(try String(contentsOf: config, encoding: .utf8) == "\n" + lines.joined(separator: "\n") + "\n")
        #expect(SSHFile.isIncluded(file, from: config, home: home))
    }

    @Test func aPathOutsideTheHomeOrWithASpaceIsQuotedForTheShell() {
        let home = URL(filePath: "/Users/example", directoryHint: .isDirectory)
        #expect(home.appending(path: ".zshrc").pathForTheShell(home: home) == "~/.zshrc")
        #expect(home.appending(path: "My Files/.zshrc").pathForTheShell(home: home) == "'/Users/example/My Files/.zshrc'")
        #expect(URL(filePath: "/etc/it's").pathForTheShell(home: home) == "'/etc/it'\\''s'")
    }
}
