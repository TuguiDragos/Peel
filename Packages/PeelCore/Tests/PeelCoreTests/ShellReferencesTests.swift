import Foundation
@testable import PeelCore
import Testing

struct ShellReferencesTests {
    @Test func namesTheLinesThatStillPointToWhatMoved() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/.zshrc", contents: Data("""
            # export PATH="/Applications/Note Pad.app/Contents/MacOS:$PATH"
            export PATH="/Applications/Note Pad.app/Contents/MacOS:$PATH"
            alias notes="$HOME/Library/Application Support/Note Pad/notes"
            source ~/Library/Application\\ Support/Note\\ Pad/env.sh
            export EDITOR=vim
            export VISUAL=vim # was "/Applications/Note Pad.app/Contents/MacOS/pad"
            export PAD="/Applications/Note Pad.app/Contents/MacOS/pad" # Note Pad
            """.utf8))
        try directory.file("home/.config/fish/config.fish", contents: Data("set -gx NOTES ~/Library/Application Support/Note Pad\n".utf8))
        try directory.file("home/.bashrc", contents: Data("export PATH=/opt/other/bin:$PATH\n".utf8))
        let moved = [
            URL(filePath: "/Applications/Note Pad.app", directoryHint: .isDirectory),
            home.appending(path: "Library/Application Support/Note Pad", directoryHint: .isDirectory),
        ]

        let found = await ShellReferences.find(naming: moved, home: home)

        #expect(found.map { ($0.file.lastPathComponent, $0.line) }.map { "\($0.0):\($0.1)" } == [
            ".zshrc:2", ".zshrc:3", ".zshrc:4", ".zshrc:7", "config.fish:1",
        ])
        #expect(await ShellReferences.find(naming: [], home: home).isEmpty)
    }

    @Test func findsALineWhateverFormItsAccentsAreTypedIn() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/.zshrc", contents: Data("export PATH=\"/Applications/Caf\u{E9} Tide.app/Contents/MacOS:$PATH\"\n".utf8))

        let found = await ShellReferences.find(
            naming: [URL(filePath: "/Applications/Cafe\u{301} Tide.app", directoryHint: .isDirectory)], home: home
        )

        #expect(found.map(\.line) == [1])
    }

    @Test func namesALineOnlyWhereThePathStandsWhole() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/.zshrc", contents: Data("""
            export PATH="$HOME/Library/Application Support/CodeWhisperer/bin:$PATH"
            source ~/Applications/Foo.app/Contents/env.sh
            PATH=/Applications/Foo.appendix/bin:$PATH
            cp -R /Applications/Foo.app.bak /tmp
            alias foo=/applications/FOO.app/Contents/MacOS/foo
            export PATH="$PATH:$HOME/Library/Application Support/Code/bin"
            [ -d "/Applications/Foo.app" ] && echo yes
            fpath=(~/Library/Application\\ Support/Code $fpath)
            """.utf8))
        let moved = [
            URL(filePath: "/Applications/Foo.app", directoryHint: .isDirectory),
            home.appending(path: "Library/Application Support/Code", directoryHint: .isDirectory),
        ]

        let found = await ShellReferences.find(naming: moved, home: home)

        #expect(found.map(\.line) == [5, 6, 7, 8])
    }

    @Test func findsTheFolderZshenvNamesWithoutRunningAnyStartupFile() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        for name in [".zshenv", ".zprofile", ".zlogin"] {
            let ran = home.appending(path: "ran\(name)").path(percentEncoded: false)
            let sets = name == ".zshenv" ? "export ZDOTDIR=\"$HOME/.config/zsh\"\n" : ""
            try directory.file("home/\(name)", contents: Data("\(sets): > '\(ran)'\n".utf8))
        }
        try directory.file("home/.config/zsh/.zshrc", contents: Data("source /Applications/Pad.app/Contents/env.sh\n".utf8))
        let moved = [URL(filePath: "/Applications/Pad.app", directoryHint: .isDirectory)]

        let found = await ShellReferences.find(naming: moved, home: home)

        #expect(found.map { "\($0.file.lastPathComponent):\($0.line)" } == [".zshrc:1"])
        #expect(found.first?.file.deletingLastPathComponent().lastPathComponent == "zsh")
        let left = try FileManager.default.contentsOfDirectory(atPath: home.path(percentEncoded: false))
        #expect(left.filter { $0.hasPrefix("ran") }.isEmpty)
    }

    @Test(arguments: [
        "export XDG_CONFIG_HOME=\"$HOME/.config\"\nexport ZDOTDIR=\"$XDG_CONFIG_HOME/zsh\"\n",
        "export ZDOTDIR=\"$XDG_CONFIG_HOME/zsh\"\n",
        "if [ -d \"$HOME/.config/zsh\" ]; then\n  export ZDOTDIR=\"$HOME/.config/zsh\"\nfi\n",
        "[[ -d \"$HOME/.config/zsh\" ]] && export ZDOTDIR=\"$HOME/.config/zsh\"\n",
    ])
    func findsTheZshrcAFolderTheTextCantSettleMayHold(zshenv: String) async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/.zshenv", contents: Data(zshenv.utf8))

        let files = ShellReferences.startupFiles(home: home, environment: [:]).map { $0.path(percentEncoded: false) }

        #expect(files.contains(home.appending(path: ".config/zsh/.zshrc").path(percentEncoded: false)))
    }

    @Test func searchesTheFilesTheStartupFilesLoadAndTheZshrcTheyLeadTo() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/.zshenv", contents: Data("source \"$HOME/.config/zsh/.zshenv\"\n".utf8))
        try directory.file("home/.config/zsh/.zshenv", contents: Data("""
            export ZDOTDIR="$HOME/.config/zsh"
            export PATH="/Applications/Pad.app/Contents/MacOS:$PATH"

            """.utf8))
        try directory.file("home/.config/zsh/.zshrc", contents: Data("source /Applications/Pad.app/env.sh\n".utf8))

        let found = await ShellReferences.find(
            naming: [URL(filePath: "/Applications/Pad.app", directoryHint: .isDirectory)], home: home
        )

        #expect(found.map { "\($0.file.path(below: home) ?? ""):\($0.line)" } == [
            ".config/zsh/.zshenv:2", ".config/zsh/.zshrc:1",
        ])
    }

    @Test func readsTheZDOTDIRPeelWasStartedWith() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.directory("home")
        let zsh = try directory.directory("elsewhere/zsh").path(percentEncoded: false)

        let files = ShellReferences.startupFiles(home: home, environment: ["ZDOTDIR": zsh]).map {
            $0.path(percentEncoded: false)
        }

        #expect(files.contains(zsh + ".zshrc") || files.contains(zsh + "/.zshrc"))
    }

    @Test func readsTheStartupFilesOfEachShellOnce() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.directory("home")

        let files = ShellReferences.startupFiles(home: home).map(\.lastPathComponent)

        #expect(files == [
            ".zshenv", ".zprofile", ".zshrc", ".zlogin", ".bash_profile", ".bash_login", ".bashrc", ".profile",
            ".tcshrc", ".cshrc", ".login", "config.fish",
        ])
        #expect(Set(files).count == files.count)
    }

    @Test func namesTheLinesBashLoginAndTcshReadToo() async throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.appending(path: "home", directoryHint: .isDirectory)
        try directory.file("home/.bash_login", contents: Data("export PATH=\"$HOME/.notepad/bin:$PATH\"\n".utf8))
        try directory.file("home/.tcshrc", contents: Data("setenv PATH \"$HOME/.notepad/bin\":\"$PATH\"\n".utf8))
        try directory.file("home/.cshrc", contents: Data("setenv PATH \"$HOME/.notepad/bin\":\"$PATH\"\n".utf8))
        try directory.file("home/.login", contents: Data("source ~/.notepad/env.csh\n".utf8))
        let moved = [home.appending(path: ".notepad", directoryHint: .isDirectory)]

        let found = await ShellReferences.find(naming: moved, home: home)

        #expect(found.map(\.file.lastPathComponent) == [".bash_login", ".tcshrc", ".cshrc", ".login"])
    }

    @Test func spellsAPathAsAShellLineWould() {
        let home = URL(filePath: "/Users/me", directoryHint: .isDirectory)
        #expect(ShellReferences.spellings(of: URL(filePath: "/Applications/Pad.app/"), home: home) == ["/Applications/Pad.app"])
        #expect(ShellReferences.spellings(of: URL(filePath: "/Users/me/Library/Pad Data"), home: home) == [
            "/Users/me/Library/Pad Data", "~/Library/Pad Data", "$HOME/Library/Pad Data", "${HOME}/Library/Pad Data",
            "/Users/me/Library/Pad\\ Data", "~/Library/Pad\\ Data", "$HOME/Library/Pad\\ Data", "${HOME}/Library/Pad\\ Data",
        ])
    }
}
