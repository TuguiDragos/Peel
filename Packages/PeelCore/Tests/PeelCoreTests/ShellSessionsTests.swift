import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct ShellSessionsTests {
    @Test func aZDOTDIRSetWhereALoginShellReadsItMovesTheZshrc() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file(
            "home/.zprofile", contents: Data("export ZDOTDIR=\"$HOME/.config/zsh\"\nprint \"said at login\"\n".utf8)
        )
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        let zshrc = await zsh.zshrc(home: home, zdotdir: nil)

        #expect(zshrc?.path(percentEncoded: false).hasSuffix("home/.config/zsh/.zshrc") == true)
    }

    /// The startup files are the account's own, so the shell that runs them must not reach what was given to Peel.
    @Test(arguments: [false, true])
    func theShellThatRunsTheStartupFilesAnswersForItself(isInteractive: Bool) async throws {
        let system = try #require(Subprocess.Responsibility.system)
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let started = directory.url.appending(path: "started")
        let goOn = directory.url.appending(path: "go-on")
        try directory.file("home/.zshenv", contents: Data("""
            print -r -- $$ > \(started.path(percentEncoded: false).quotedForTheShell).new
            /bin/mv \(started.path(percentEncoded: false).quotedForTheShell).new \(started.path(percentEncoded: false).quotedForTheShell)
            while [[ ! -e \(goOn.path(percentEncoded: false).quotedForTheShell) ]] && kill -0 $PPID; do /bin/sleep 0.05; done

            """.utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))
        let start = try ProgramStart(in: directory.url, started: started, goOn: goOn, system: system)
        async let answered: Void = {
            if isInteractive {
                _ = await zsh.newWindow(askedAbout: started, andItsPrompt: true, home: home, zdotdir: nil)
            } else {
                _ = await zsh.zshrc(home: home, zdotdir: nil)
            }
            start.runEnded()
        }()

        let answer = await start.answer
        await answered

        #expect(answer != nil, "zsh ended before it named itself")
        #expect(answer.map { $0.responsible == $0.pid } == true)
    }

    @Test func whenZshCannotBeStartedOnItsOwnTheStartupFilesTextNamesTheFolderAndNothingRuns() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let ran = directory.url.appending(path: "ran")
        try directory.file("home/.zshenv", contents: Data("""
            export ZDOTDIR="$HOME/.config/zsh"
            /usr/bin/touch \(ran.path(percentEncoded: false).quotedForTheShell)

            """.utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        let zshrc = await zsh.zshrc(home: home, zdotdir: nil, asking: nil)
        let window = await zsh.newWindow(askedAbout: ran, andItsPrompt: true, home: home, zdotdir: nil, asking: nil)

        #expect(zshrc == nil)
        #expect(window == ShellSessions.NewWindow())
        #expect(zsh.zshrcByTheText(home: home, zdotdir: nil)?.path(percentEncoded: false)
            .hasSuffix("home/.config/zsh/.zshrc") == true)
        #expect(ran.isMissing)
    }

    @Test func theStartupFilesTextNamesTheZshrcAndRunsNothing() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let ran = directory.url.appending(path: "ran")
        try directory.file("home/.zshenv", contents: Data("""
            /usr/bin/touch \(ran.path(percentEncoded: false).quotedForTheShell)
            export ZDOTDIR="$HOME/.config/zsh"

            """.utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        #expect(zsh.zshrcByTheText(home: home, zdotdir: nil)?.path(percentEncoded: false)
            .hasSuffix("home/.config/zsh/.zshrc") == true)
        #expect(ShellSessions.bash.zshrcByTheText(home: home, zdotdir: nil) == nil)
        #expect(ran.isMissing)
    }

    @Test func askingZshAQuestionRunsNoLogoutFile() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let loggedOut = directory.url.appending(path: "logged-out")
        let line = "print >> \(loggedOut.path(percentEncoded: false).quotedForTheShell)\n"
        try directory.file("home/.zlogout", contents: Data(line.utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        let window = await zsh.newWindow(askedAbout: loggedOut, andItsPrompt: true, home: home, zdotdir: nil)
        let zshrc = await zsh.zshrc(home: home, zdotdir: nil)

        #expect(window.prompt != nil)
        #expect(zshrc != nil)
        #expect(!FileManager.default.fileExists(atPath: loggedOut.path(percentEncoded: false)))
    }

    /// zsh reads a line of a startup file only where the file gets to it, which its text alone does not say.
    @Test func zshSaysWhetherItReadTheFileOfPeel() async throws {
        let peels = { (home: URL) in ShellFile.url(in: home.appending(path: "Library/Application Support/Peel")) }
        for (zshrc, more, reads) in [
            ({ "\($0)\n" }, nil, true),
            ({ "PS4='> '\n\($0)\n" }, nil, nil),
            ({ "peels() {\n\($0)\n}\n" }, nil, false),
            ({ "return\n\($0)\n" }, nil, false),
            ({ "if false; then\n\($0)\nfi\n" }, nil, false),
            ({ _ in "source $HOME/more.zsh\n" }, { "\($0)\n" }, true),
            ({ "\($0)\nexit 0\n" }, nil, true),
            ({ "exit 0\n\($0)\n" }, nil, nil),
            ({ _ in "source /dev/null\nexit 0\n" }, nil, nil),
        ] as [((String) -> String, ((String) -> String)?, Bool?)] {
            let directory = try TemporaryDirectory()
            let home = try directory.directory("home")
            let file = peels(home)
            #expect(ShellFile.write(.init(), to: file) == nil)
            let line = ShellFile.line(sourcing: file, home: home)
            try directory.file("home/.zshrc", contents: Data(zshrc(line).utf8))
            if let more { try directory.file("home/more.zsh", contents: Data(more(line).utf8)) }
            let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

            let window = await zsh.newWindow(askedAbout: file, andItsPrompt: false, home: home, zdotdir: nil)

            #expect(window.readsTheFile == reads, "\(zshrc(line))")
            #expect(window.prompt == nil)
            #expect(window.startupFile?.path(percentEncoded: false).hasSuffix("home/.zshrc") == true)
        }
    }

    /// `.zlogin` runs after `.zshrc`, so the folder it names holds no `.zshrc` a window reads.
    @Test func aFolderNamedAtTheEndOfTheLoginMovesNoZshrc() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/.zshrc", contents: Data())
        try directory.file("home/.zlogin", contents: Data("export ZDOTDIR=\"$HOME/late\"\n".utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        let window = await zsh.newWindow(askedAbout: home, andItsPrompt: false, home: home, zdotdir: nil)

        #expect(window.startupFile?.path(percentEncoded: false).hasSuffix("home/.zshrc") == true)
    }

    @Test func onlyAPeelLaunchdStartedSharesTheSessionsZDOTDIR() {
        let environment = ["ZDOTDIR": "/org.example/zsh"]

        #expect(ShellSessions.sessionZDOTDIR(parent: 1, environment: environment) == "/org.example/zsh")
        #expect(ShellSessions.sessionZDOTDIR(parent: 4_242, environment: environment) == nil)
        #expect(ShellSessions.sessionZDOTDIR(parent: 1, environment: [:]) == nil)
    }

    private let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)

    private func sessions(setting: String?, login: String?, zdotdir: String? = nil) -> ShellSessions? {
        ShellSessions.of(
            terminalSetting: setting, loginShell: login, zdotdir: zdotdir, home: home,
            system: URL(filePath: "/org.example.none", directoryHint: .isDirectory)
        )
    }

    @Test func terminalOpensTheShellItsSettingNamesOrElseTheAccountsLoginShell() {
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv", directoryHint: .notDirectory))
        #expect(sessions(setting: nil, login: "/bin/zsh") == zsh)
        #expect(sessions(setting: "", login: "/bin/zsh") == zsh)
        #expect(sessions(setting: "/bin/bash", login: "/bin/zsh") == .bash)
        #expect(sessions(setting: "", login: "/bin/bash") == .bash)
        #expect(sessions(setting: "/opt/homebrew/bin/zsh -l", login: "/bin/bash") == zsh)
        #expect(sessions(setting: "/opt/homebrew/bin/fish", login: "/bin/zsh") == nil)
        #expect(sessions(setting: nil, login: "/bin/tcsh") == nil)
        #expect(sessions(setting: nil, login: nil) == nil)
    }

    @Test func zshReadsItsStartupFileFromZdotdirWhenThatIsSet() {
        #expect(sessions(setting: nil, login: "/bin/zsh", zdotdir: "/Users/someone/.config/zsh")
            == .zsh(startupFile: URL(filePath: "/Users/someone/.config/zsh/.zshenv", directoryHint: .notDirectory)))
        #expect(sessions(setting: nil, login: "/bin/zsh", zdotdir: "")
            == .zsh(startupFile: home.appending(path: ".zshenv", directoryHint: .notDirectory)))
    }

    @Test func zshReadsItsZshrcFromTheFolderItsZshenvNames() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv", directoryHint: .notDirectory))
        #expect(await zsh.zshrc(home: home, zdotdir: nil)?.path(percentEncoded: false)
            == home.appending(path: ".zshrc").path(percentEncoded: false))

        try directory.file(".zshenv", contents: Data("export ZDOTDIR=\"$HOME/.config/zsh\"\n".utf8))
        #expect(await zsh.zshrc(home: home, zdotdir: nil)?.path(percentEncoded: false)
            == home.appending(path: ".config/zsh/.zshrc").path(percentEncoded: false))
        #expect(await ShellSessions.bash.zshrc(home: home, zdotdir: nil) == nil)
    }

    @Test func readsTheFolderAStartupFileGivesZdotdirOnlyWhenItIsWrittenPlainly() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let folders = { (text: String, variables: [String: String]) in
            named(by: text, home: home, variables: variables).folders.map { $0.path(percentEncoded: false) }
        }
        #expect(folders("ZDOTDIR=~/.zsh\n", [:]) == ["/Users/someone/.zsh/"])
        #expect(folders("export ZDOTDIR=\"$HOME/.config/zsh\"  # where zsh looks\n", [:]) == ["/Users/someone/.config/zsh/"])
        #expect(folders("  typeset -x ZDOTDIR='/Users/Shared/z sh'\n", [:]) == ["/Users/Shared/z sh/"])
        #expect(folders("export ZDOTDIR=${XDG_CONFIG_HOME:-${HOME}/.config}/zsh\n", [:]) == ["/Users/someone/.config/zsh/"])
        #expect(folders("export ZDOTDIR=${XDG_CONFIG_HOME:-$HOME/.config}/zsh\n", ["XDG_CONFIG_HOME": "/Users/someone/xdg"])
            == ["/Users/someone/xdg/zsh/"])
        #expect(folders("ZDOTDIR=/a\nZDOTDIR=/b;\n", [:]) == ["/a/", "/b/"])
        let unreadable = [
            "# ZDOTDIR=/commented", "ZDOTDIR=$(cat ~/.zdotdir)", "ZDOTDIR=`pwd`", "ZDOTDIR=$OTHER/zsh", "ZDOTDIR=relative/zsh",
            "ZDOTDIR='$HOME/literal'", "ZDOTDIR=\"/unclosed", "MY_ZDOTDIR=/x", "ZDOTDIR=", ": ${ZDOTDIR::=/x}",
        ]
        for line in unreadable {
            #expect(folders(line, [:]).isEmpty, "\(line)")
            let settled = named(by: line, home: home).isSettled
            #expect(settled == (line.hasPrefix("#") || line.hasPrefix("MY_")), "\(line)")
        }
    }

    private func named(
        by text: String, home: URL, variables: [String: String] = [:]
    ) -> ShellSessions.NamedFolders {
        var named = ShellSessions.NamedFolders(folders: [], variables: variables)
        named.read(text, home: home)
        return named
    }

    @Test func aValueThatReadsThousandsOfVariablesIsReadInTimeThatGrowsWithItsLength() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let value = { (count: Int) in "A=/x\nZDOTDIR=" + String(repeating: "$A", count: count) + "\n" }
        let (short, long) = (value(1_000), value(8_000))

        let shorter = processorTime { _ = named(by: short, home: home) }
        let longer = processorTime { _ = named(by: long, home: home) }

        #expect(longer < shorter * 24, "\(shorter), then \(longer)")
    }

    @Test func defaultsInsideDefaultsAreFollowedOnlySoDeep() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let nested = { (count: Int) in
            "ZDOTDIR=" + String(repeating: "${A:-", count: count) + "/x" + String(repeating: "}", count: count)
        }

        #expect(named(by: nested(3), home: home).folders.map(\.path) == ["/x"])
        #expect(!named(by: nested(100_000), home: home).isSettled)
    }

    @Test func aValueLongerThanAnyPathNamesNoFolder() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let doubled = (1..<60).map { "V\($0)=$V\($0 - 1)$V\($0 - 1)" }.joined(separator: "\n")

        let named = named(by: "V0=/x\n\(doubled)\nZDOTDIR=$V59\n", home: home)

        #expect(named.folders.isEmpty)
        #expect(!named.isSettled)
        #expect(named.variables["V3"] == "/x/x/x/x/x/x/x/x/")
    }

    @Test(arguments: [
        "export ZDOTDIR=\"$HOME\"/.config/zsh", "export XDG_CONFIG_HOME=\"$HOME/.config\"\nexport ZDOTDIR=\"$XDG_CONFIG_HOME/zsh\"",
        "[[ -d \"$HOME/.config/zsh\" ]] && export ZDOTDIR=\"$HOME/.config/zsh\"", ": ${ZDOTDIR:=$HOME/.config/zsh}",
        "export XDG=1 ZDOTDIR=\"$HOME/.config/zsh\"", "if [[ -d /org.example.none ]]; then\n  export ZDOTDIR=\"$HOME/.config/zsh\"\nfi",
        "export ZDOTDIR=\"$HOME/.config/zsh\"", "export ZDOTDIR=${XDG_CONFIG_HOME:-$HOME/.config}/zsh",
        "export ZDOTDIR=~/.config/zsh", "",
        "if [[ -d \"$HOME\" ]]; then\n  export XDG_CONFIG_HOME=\"$HOME/xdg\"\nfi\nexport ZDOTDIR=\"${XDG_CONFIG_HOME:-$HOME/.config}/zsh\"",
        ": ${XDG_CONFIG_HOME:=$HOME/xdg}\nexport ZDOTDIR=\"${XDG_CONFIG_HOME:-$HOME/.config}/zsh\"",
        "export ZDOTDIR=\"$HOME/.config/zsh\"&&true", "export ZDOTDIR=$HOME/.config/zsh>/dev/null",
    ])
    func theTextNamesTheZshrcZshReadsOrSaysItCantTell(zshenv: String) async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.directory("home/.config/zsh")
        try directory.file("home/.zshenv", contents: Data((zshenv + "\n").utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        let byTheText = zsh.zshrcByTheText(home: home, zdotdir: nil)
        let byZsh = await zsh.zshrc(home: home, zdotdir: nil)

        #expect(byZsh != nil)
        if let byTheText {
            #expect(byTheText.path(percentEncoded: false) == byZsh?.path(percentEncoded: false))
        }
        let unsettled = ["&&", ":=", "XDG=1", "if ", ">"]
        #expect((byTheText == nil) == unsettled.contains { zshenv.contains($0) })
    }

    struct Loading: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let files: [String: String]
        var isSettled = true
    }

    @Test(arguments: [
        Loading(testDescription: "home-manager's", files: [
            ".zshenv": "source '{home}/.config/zsh/.zshenv'",
            ".config/zsh/.zshenv": "export ZDOTDIR=\"{home}/.config/zsh\"",
        ]),
        Loading(testDescription: "one whose errors go nowhere", files: [
            ".zshenv": ". \"$HOME/.config/env.sh\" 2>/dev/null || :", ".config/env.sh": "ZDOTDIR=~/.config/zsh",
        ]),
        Loading(testDescription: "one that sets the variable the folder is named with", files: [
            ".zshenv": "source ~/.config/env.sh\nexport ZDOTDIR=\"$XDG_CONFIG_HOME/zsh\"",
            ".config/env.sh": "export XDG_CONFIG_HOME=\"$HOME/xdg\"",
        ]),
        Loading(testDescription: "one found through ZDOTDIR", files: [
            ".zshenv": "export ZDOTDIR=\"$HOME/z\"\nsource \"$ZDOTDIR/more.zsh\"", "z/more.zsh": "ZDOTDIR=$HOME/zz",
        ]),
        Loading(testDescription: "one that loads another", files: [
            ".zshenv": "source ~/a.zsh", "a.zsh": "source ~/b.zsh", "b.zsh": "ZDOTDIR=$HOME/zz",
        ]),
        Loading(testDescription: "one loaded by the .zprofile ZDOTDIR leads to", files: [
            ".zshenv": "ZDOTDIR=$HOME/z", "z/.zprofile": "source ~/more.zsh", "more.zsh": "ZDOTDIR=$HOME/zz",
            ".zprofile": "ZDOTDIR=$HOME/old",
        ]),
        Loading(testDescription: "rustup's, which names no folder", files: [
            ".zshenv": ". \"$HOME/.cargo/env\"",
            ".cargo/env": "case \":${PATH}:\" in\n  *) export PATH=\"$HOME/.cargo/bin:$PATH\" ;;\nesac",
        ]),
        Loading(testDescription: "one that isn't there", files: [".zshenv": "source ~/none.zsh"]),
        Loading(testDescription: "one loaded only if it is there", files: [
            ".zshenv": "[[ -f ~/more.zsh ]] && source ~/more.zsh", "more.zsh": "ZDOTDIR=$HOME/zz",
        ], isSettled: false),
        Loading(testDescription: "one in Documents, where macOS would ask first", files: [
            ".zshenv": "source ~/Documents/more.zsh", "Documents/more.zsh": "ZDOTDIR=$HOME/zz",
        ], isSettled: false),
        Loading(testDescription: "one in Documents, with a Trash only Full Disk Access opens", files: [
            ".zshenv": "source ~/Documents/more.zsh", "Documents/more.zsh": "ZDOTDIR=$HOME/zz", ".Trash/a": "",
        ]),
    ])
    func theTextFollowsTheFilesTheStartupFilesLoad(loading: Loading) async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        for (file, text) in loading.files {
            let text = text.replacing("{home}", with: home.pathAsHOME) + "\n"
            try directory.file("home/\(file)", contents: Data(text.utf8))
        }
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        let byTheText = zsh.zshrcByTheText(home: home, zdotdir: nil)?.path(percentEncoded: false)
        let byZsh = await zsh.zshrc(home: home, zdotdir: nil)?.path(percentEncoded: false)

        #expect(byZsh != nil)
        #expect(byTheText == (loading.isSettled ? byZsh : nil))
    }

    @Test(arguments: [
        ("export ZDOTDIR=\"$HOME/.config/zsh\"", "", ".config/zsh", ".config/zsh"),
        ("export ZDOTDIR=${ZDOTDIR:-$HOME/z}", "export ZDOTDIR=\"$HOME/later\"", "z", "later"),
        ("[[ -d ~/z ]] && export ZDOTDIR=~/z", "", nil, nil),
        ("export LANG=C.UTF-8", "", "", ""),
    ] as [(String, String, String?, String?)])
    func theStartupFilesOfTheMacAreReadBeforeThePersons(
        zshenv: String, zprofile: String, zshenvIsIn: String?, zshrcIsIn: String?
    ) throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        let system = try directory.directory("etc")
        try directory.file("etc/zshenv", contents: Data((zshenv + "\n").utf8))
        try directory.file("etc/zprofile", contents: Data((zprofile + "\n").utf8))
        let place = { (folder: String?, name: String) in
            folder.map { home.appending(path: $0).appending(path: name).path(percentEncoded: false) }
        }

        let zsh = ShellSessions.zshInTerminal(zdotdir: nil, home: home, system: system)
        let zshrc = zsh.zshrcByTheText(home: home, zdotdir: nil, system: system)

        #expect(place(zshenvIsIn ?? "", ".zshenv").map { .zsh(startupFile: URL(filePath: $0)) } == zsh)
        #expect(zshrc?.path(percentEncoded: false) == place(zshrcIsIn, ".zshrc"))
    }

    @Test func aStartupFileThatLoadsItselfIsReadToAnEnd() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/.zshenv", contents: Data("source ~/.zshenv\nZDOTDIR=~/z\n".utf8))

        let named = ShellSessions.foldersNamedByStartupFiles(
            from: home.appending(path: ".zshenv"), home: home, zdotdir: nil
        )

        #expect(named.loaded.count == 16)
        #expect(!named.isSettled)
    }

    @Test func aVariableAnEarlierFileCantSettleLeavesALaterValueUnsettled() async throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home")
        try directory.file("home/.zshenv", contents: Data("""
            if [[ -d "$HOME" ]]; then
              export XDG_CONFIG_HOME="$HOME/xdg"
            fi

            """.utf8))
        try directory.file("home/.zprofile", contents: Data("""
            export ZDOTDIR="${XDG_CONFIG_HOME:-$HOME/.config}/zsh"

            """.utf8))
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv"))

        #expect(await zsh.zshrc(home: home, zdotdir: nil)?.path(percentEncoded: false)
            == home.appending(path: "xdg/zsh/.zshrc").path(percentEncoded: false))
        #expect(zsh.zshrcByTheText(home: home, zdotdir: nil) == nil)
    }

    @Test func aValueTheSessionGivesZdotdirIsNotExpandedAgain() {
        let home = URL(filePath: "/Users/someone", directoryHint: .isDirectory)
        let folders = { (variables: [String: String]) in
            named(by: "export ZDOTDIR=${ZDOTDIR:-$HOME/.config/zsh}\n", home: home, variables: variables)
                .folders.map { $0.path(percentEncoded: false) }
        }
        #expect(folders(["ZDOTDIR": "${ZDOTDIR:-/tmp}"]).isEmpty)
        #expect(folders(["ZDOTDIR": "/Users/someone/zsh"]) == ["/Users/someone/zsh/"])
    }

    @Test func zshStartsWithZdotdirOnlyWhenTheSessionSetsIt() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url
        let zsh = ShellSessions.zsh(startupFile: home.appending(path: ".zshenv", directoryHint: .notDirectory))
        try directory.file(".zshenv", contents: Data("export ZDOTDIR=${ZDOTDIR:-$HOME/.config/zsh}\n".utf8))

        #expect(await zsh.zshrc(home: home, zdotdir: nil)?.path(percentEncoded: false)
            == home.appending(path: ".config/zsh/.zshrc").path(percentEncoded: false))
        #expect(await zsh.zshrc(home: home, zdotdir: home.path(percentEncoded: false))?.path(percentEncoded: false)
            == home.appending(path: ".zshrc").path(percentEncoded: false))
    }

    @Test func turnsSessionsOffTheWayTheScriptsOfThisMacRead() throws {
        let zshrc = try String(contentsOfFile: "/etc/zshrc", encoding: .utf8)
        #expect(zshrc.contains(#". "/etc/zshrc_$TERM_PROGRAM""#))
        let zsh = ShellSessions.zsh(startupFile: home)
        let zshScript = try String(contentsOfFile: zsh.script, encoding: .utf8)
        #expect(zshScript.contains("[ ${SHELL_SESSIONS_DISABLE:-0} -eq 0 ]"))
        #expect(zsh.turnOff == "SHELL_SESSIONS_DISABLE=1")

        let bashrc = try String(contentsOfFile: "/etc/bashrc", encoding: .utf8)
        #expect(bashrc.contains(#". "/etc/bashrc_$TERM_PROGRAM""#))
        let bashScript = try String(contentsOfFile: ShellSessions.bash.script, encoding: .utf8)
        #expect(bashScript.contains(#"[ ! -e "$HOME/.bash_sessions_disable" ]"#))
        #expect(ShellSessions.bash.turnOff == "touch ~/.bash_sessions_disable")
    }

    @Test func readsTheLoginShellTheAccountRecordHolds() async throws {
        guard case .success(let output) = await Subprocess.run("/usr/bin/dscl", [".", "-read", "/Users/\(NSUserName())", "UserShell"], timeout: 10) else {
            Issue.record("dscl did not answer")
            return
        }
        let recorded = output.text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "UserShell: ", with: "")
        #expect(ShellSessions.loginShell() == recorded)
    }

    @Test func readsTerminalsShellSettingAsDefaultsDoes() async {
        let setting = TerminalSettings().shell()
        guard
            case .success(let output) = await Subprocess.run(
                "/usr/bin/defaults",
                ["read", TerminalSettings.identifier, "Shell"],
                timeout: 10
            ), output.status == 0
        else {
            #expect(setting == nil)
            return
        }
        #expect(setting == String(output.text.dropLast()))
    }
}
