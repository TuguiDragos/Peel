public import Foundation
import PeelPrivileged

public enum ShellSessions: Sendable, Equatable {
    case zsh(startupFile: URL)
    case bash

    public static func inTerminal(
        _ terminal: some TerminalSettingsStoring, home: URL = .homeDirectory
    ) -> ShellSessions? {
        of(terminalSetting: terminal.shell(), loginShell: loginShell(), zdotdir: sessionZDOTDIR, home: home)
    }

    /// The ZDOTDIR of the session Peel runs in, which Terminal's zsh starts with too, since launchd starts both. A Peel
    /// started from a shell has that shell's instead.
    static var sessionZDOTDIR: String? {
        sessionZDOTDIR(parent: getppid(), environment: ProcessInfo.processInfo.environment)
    }

    static func sessionZDOTDIR(parent: pid_t, environment: [String: String]) -> String? {
        parent == 1 ? environment["ZDOTDIR"] : nil
    }

    static func of(
        terminalSetting: String?, loginShell: String?, zdotdir: String?, home: URL, system: URL = system
    ) -> ShellSessions? {
        switch shell(terminalSetting: terminalSetting, loginShell: loginShell).map(name) {
        case "zsh"?: zshInTerminal(zdotdir: zdotdir, home: home, system: system)
        case "bash"?: .bash
        default: nil
        }
    }

    static func zshInTerminal(
        zdotdir: String? = sessionZDOTDIR, home: URL, system: URL = system
    ) -> ShellSessions {
        let folder = zdotdir.flatMap { $0.isEmpty ? nil : URL(filePath: $0, directoryHint: .isDirectory) } ?? home
        var named = NamedFolders(folders: [folder], zdotdir: zdotdir)
        named.read(system.appending(path: "zshenv", directoryHint: .notDirectory), home: home)
        return .zsh(startupFile: named.folder.appending(path: ".zshenv", directoryHint: .notDirectory))
    }

    /// The shell a new window of Terminal opens: the one its settings name, or else the login shell of the account.
    static func shellInTerminal() -> String? {
        shell(terminalSetting: TerminalSettings().shell(), loginShell: loginShell())
    }

    private static func shell(terminalSetting: String?, loginShell: String?) -> String? {
        terminalSetting.flatMap { $0.isEmpty ? nil : $0 } ?? loginShell
    }

    static func name(of shell: String) -> String {
        String(URL(filePath: shell).lastPathComponent.prefix { $0 != " " })
    }

    /// Where the startup files of the Mac itself are, `zshenv` and `zprofile`, which zsh reads before the person's.
    static let system = URL(filePath: "/etc", directoryHint: .isDirectory)

    /// The `.zshrc` zsh reads, where the line that sources Peel's file goes: in the folder `ZDOTDIR` names before zsh
    /// reads it, since `.zshenv` or `.zprofile` may set it (`man zsh`, STARTUP/SHUTDOWN FILES). zsh is asked as
    /// Terminal starts it, a login shell, on its own since it runs the account's files; nil when it doesn't answer.
    public func zshrc(home: URL = .homeDirectory) async -> URL? {
        await zshrc(home: home, zdotdir: Self.sessionZDOTDIR)
    }

    @concurrent public func zshrcByTheText(home: URL = .homeDirectory) async -> URL? {
        zshrcByTheText(home: home, zdotdir: Self.sessionZDOTDIR)
    }

    /// The `.zshrc` the startup files' text names, or nil when their text gives ZDOTDIR a value it can't settle.
    func zshrcByTheText(home: URL, zdotdir: String?, system: URL = system) -> URL? {
        guard case .zsh(let zshenv) = self else { return nil }
        let named = Self.foldersNamedByStartupFiles(from: zshenv, home: home, zdotdir: zdotdir, system: system)
        guard named.isSettled else { return nil }
        return named.folder.appending(path: ".zshrc", directoryHint: .notDirectory)
    }

    /// `zdotdir` is set for zsh only when the session sets it, since `.zshenv` may keep a ZDOTDIR it finds
    /// (`${ZDOTDIR:-$HOME/.config/zsh}`).
    func zshrc(home: URL, zdotdir: String?, asking responsibility: Subprocess.Responsibility? = .system) async -> URL? {
        guard case .zsh = self else { return nil }
        var environment = [
            "HOME": home.pathAsHOME,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        if let zdotdir, !zdotdir.isEmpty {
            environment["ZDOTDIR"] = (zdotdir as NSString).standardizingPath
        }
        let answer = await Subprocess.runOnItsOwn(
            "/bin/zsh", ["-l", "-c", #"print -r -- "peel-zdotdir:${ZDOTDIR:-$HOME}""#],
            environment: environment, timeout: 10, asking: responsibility
        )
        // The startup files may print too.
        let marker = "peel-zdotdir:/"
        guard case .success(let output) = answer, output.status == 0,
              let line = output.text.split(separator: "\n").last(where: { $0.hasPrefix(marker) })
        else { return nil }
        return URL(filePath: String(line.dropFirst(marker.count - 1)), directoryHint: .isDirectory)
            .appending(path: ".zshrc", directoryHint: .notDirectory)
    }

    /// What zsh's startup files say of ZDOTDIR, read from their text and never by running them.
    struct NamedFolders: Equatable {
        /// The folder `.zshenv` is in, then each folder a startup file plainly gives ZDOTDIR.
        var folders: [URL]
        /// False when a startup file also gives ZDOTDIR a value its text can't settle: one a shell would have to work
        /// out, or one given under a condition.
        var isSettled = true
        /// The folders such a value may name: given under a condition, or with a variable the text doesn't set or can't
        /// settle, taken from the environment or, for XDG's, its default.
        var candidates: [URL] = []
        /// The variables the session sets and the folders the text plainly gives others, which a later value may name.
        var variables: [String: String] = [:]
        /// The variables the text gives a value it can't settle, so a value that reads one can't be settled either.
        var unsettledVariables: Set<String> = []
        /// The files the startup files load, whose lines count where they are loaded.
        var loaded: [URL] = []

        /// Where zsh looks for the next startup file.
        var folder: URL { folders.last ?? .homeDirectory }
    }

    /// The folders zsh may read its startup files from, going by their text alone: the one `zshenv` is in, then each
    /// folder it, the `.zprofile` where ZDOTDIR leads by then, or a startup file of the Mac plainly gives ZDOTDIR.
    static func foldersNamedByStartupFiles(
        from zshenv: URL, home: URL, zdotdir: String?, system: URL = system
    ) -> NamedFolders {
        var named = NamedFolders(folders: [zshenv.deletingLastPathComponent()], zdotdir: zdotdir)
        for name in ["zshenv", "zprofile"] {
            named.read(system.appending(path: name, directoryHint: .notDirectory), home: home)
            named.read(named.folder.appending(path: "." + name, directoryHint: .notDirectory), home: home)
        }
        return named
    }

    /// The prompt a new zsh shows, as zsh itself answers.
    public struct ShownPrompt: Equatable, Sendable {
        /// What `PROMPT` holds once every startup file has run and the hooks zsh runs before a prompt have run.
        public let prompt: String
        /// The functions zsh runs before each prompt that changed it, in the order they ran: a prompt they set wins
        /// over any `PROMPT=` line, wherever it stands.
        public let setBeforeEachCommandBy: [String]
    }

    public func promptShown(home: URL = .homeDirectory) async -> ShownPrompt? {
        await promptShown(home: home, zdotdir: Self.sessionZDOTDIR)
    }

    /// Asks the login shell, as Terminal starts it, for its prompt once every startup file and `precmd` hook has
    /// run, read between marks so the files' output is skipped. Nil when it isn't zsh or doesn't answer in time.
    func promptShown(
        home: URL, zdotdir: String?, asking responsibility: Subprocess.Responsibility? = .system
    ) async -> ShownPrompt? {
        guard case .zsh = self else { return nil }
        var environment = [
            "HOME": home.pathAsHOME,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TERM": "xterm-256color",
        ]
        if let zdotdir, !zdotdir.isEmpty {
            environment["ZDOTDIR"] = (zdotdir as NSString).standardizingPath
        }
        // An interactive login shell reads `.zlogout` as it exits, and nobody is logging out (`man zshoptions`, RCS).
        let script = """
            setopt no_rcs
            typeset -g peel_was="$PROMPT"; typeset -ga peel_by=()
            for peel_f in $precmd_functions; do
                "$peel_f" 2>/dev/null
                if [[ "$PROMPT" != "$peel_was" ]]; then peel_by+=("$peel_f"); peel_was="$PROMPT"; fi
            done
            if (( $+functions[precmd] )); then
                precmd 2>/dev/null
                if [[ "$PROMPT" != "$peel_was" ]]; then peel_by+=(precmd); fi
            fi
            print -rn -- $'\\0Peel\\0'"$PROMPT"; for peel_f in $peel_by; do print -rn -- $'\\0'"$peel_f"; done
            print -rn -- $'\\0End\\0'
            """
        let answer = await Subprocess.runOnItsOwn(
            "/bin/zsh", ["-l", "-i", "-c", script], environment: environment, timeout: 10, asking: responsibility
        )
        guard case .success(let output) = answer, output.status == 0 else { return nil }
        let fields = output.standardOutput.split(separator: 0, omittingEmptySubsequences: false)
        guard let end = fields.lastIndex(of: Data("End".utf8)), let start = fields[..<end].lastIndex(of: Data("Peel".utf8)),
              start + 1 < end
        else { return nil }
        let texts = fields[(start + 1)..<end].map { String(decoding: $0, as: UTF8.self) }
        return ShownPrompt(prompt: texts[0], setBeforeEachCommandBy: Array(texts.dropFirst()))
    }

    public var name: String {
        switch self {
        case .zsh: "zsh"
        case .bash: "bash"
        }
    }

    public var turnOff: String {
        switch self {
        case .zsh: "SHELL_SESSIONS_DISABLE=1"
        case .bash: "touch ~/.bash_sessions_disable"
        }
    }

    public var script: String {
        "/etc/\(name)rc_Apple_Terminal"
    }

    public static func loginShell(of user: uid_t = getuid()) -> String? {
        AccountRecord.field(of: user) { $0.pw_shell }
    }
}

extension ShellSessions.NamedFolders {
    /// Before zsh reads any startup file, in a session that sets `zdotdir`.
    init(folders: [URL], zdotdir: String?) {
        self.init(folders: folders, variables: zdotdir.map { ["ZDOTDIR": $0] } ?? [:])
    }

    /// Takes in what the startup file at `url` says, when there is one.
    mutating func read(_ url: URL, home: URL) {
        guard let data = BoundedRead.data(at: url, maximum: ShellReferences.maximumBytes) else { return }
        read(String(decoding: data, as: UTF8.self), home: home)
    }

    /// Takes in what a zsh startup file says, read from its text and never by running it. Only an assignment on a line
    /// of its own, outside any block the text opens, with a value written plainly, names a folder: a path, with `~`,
    /// `$HOME`, or `${NAME:-default}`, its parts quoted or not. Any other assignment leaves ZDOTDIR unsettled, and so
    /// does a value that reads a variable given a value any other way. A file it loads is read where it loads it.
    mutating func read(_ text: String, home homeFolder: URL, underACondition: Bool = false) {
        let home = homeFolder.pathAsHOME
        let outside = underACondition ? 1 : 0
        var depth = outside
        for line in text.split(whereSeparator: \.isNewline) {
            let code = ShellFile.LineReading.withoutComment(line.drop(while: \.isWhitespace))
            var words = code
            for prefix in ["export ", "typeset -x ", "typeset -gx "] where words.hasPrefix(prefix) {
                words = words.dropFirst(prefix.count).drop(while: \.isWhitespace)
            }
            let given = Self.variablesGivenAValue(by: code)
            var settled: String?
            if given.contains("ZDOTDIR") {
                let value = words.hasPrefix("ZDOTDIR=") ? words.dropFirst("ZDOTDIR=".count) : nil
                if depth == 0, let value, let folder = folder(namedBy: value, home: home) {
                    folders.append(folder)
                    variables["ZDOTDIR"] = folder.path(percentEncoded: false)
                    settled = "ZDOTDIR"
                } else {
                    isSettled = false
                    // Given after a condition on the same line, as `[[ -d … ]] && export ZDOTDIR=…`, it may hold too.
                    let assigned = value
                        ?? code.firstMatch(of: /(?:^|[\s;&|])ZDOTDIR=/).map { code[$0.range.upperBound...] }
                    if let assigned, let folder = folder(namedBy: assigned, home: home, isAGuess: true) {
                        candidates.append(folder)
                    }
                }
            } else if depth == 0, let equals = words.firstIndex(of: "="), Self.isAName(words[..<equals]),
                      let folder = folder(namedBy: words[words.index(after: equals)...], home: home) {
                let name = String(words[..<equals])
                variables[name] = folder.path(percentEncoded: false)
                settled = name
            }
            unsettledVariables.formUnion(given)
            if let settled { unsettledVariables.remove(settled) }
            for command in ["source", "."] {
                for (start, file) in Self.runs(of: command, in: code) {
                    follow(file, home: homeFolder, underACondition: depth > 0 || start != code.startIndex)
                }
            }
            depth = max(outside, depth + Self.blocksOpened(by: code))
        }
    }

    /// Reads a file the text loads, with what is known up to there. One that stays closed may give ZDOTDIR any folder.
    private mutating func follow(_ written: Substring, home: URL, underACondition: Bool) {
        let always = underACondition ? nil : path(startingWith: written, home: home.pathAsHOME, isAGuess: false)
        guard let path = (always ?? path(startingWith: written, home: home.pathAsHOME, isAGuess: true))?.path
        else { return }
        let file = URL(filePath: path, directoryHint: .notDirectory)
        let reach = Self.reach(of: file, home: home)
        guard reach != .notThere else { return }
        guard reach == .canBeRead, loaded.count < Self.mostLoaded,
              let data = BoundedRead.data(at: file, maximum: Self.mostBytesLoaded)
        else {
            isSettled = false
            return
        }
        loaded.append(file)
        read(String(decoding: data, as: UTF8.self), home: home, underACondition: always == nil)
    }

    private static let mostLoaded = 16
    private static let mostBytesLoaded = 256 * 1_024

    private enum Reach { case notThere, staysClosed, canBeRead }

    /// Whether Peel opens a file the text loads. One stays closed where another disk or a cloud would have to send it,
    /// or where macOS would ask the person first.
    private static func reach(of file: URL, home: URL) -> Reach {
        let isOnAnotherDisk = { (file: URL) in file.path(percentEncoded: false).hasPrefix("/Volumes/") }
        guard !isOnAnotherDisk(file) else { return .staysClosed }
        let real = PathPattern.canonicalWithoutOpening(file)
        guard !isOnAnotherDisk(real) else { return .staysClosed }
        var info = stat()
        guard lstat(real.path(percentEncoded: false), &info) == 0, info.st_mode & S_IFMT == S_IFREG
        else { return .notThere }
        guard info.st_flags & UInt32(SF_DATALESS) == 0 else { return .staysClosed }
        let isGuarded = GuardedPlace.named(by: real, home: home) != nil
            || ProtectedData.refuses(real.path(percentEncoded: false), home: home.pathAsHOME)
        return isGuarded && FullDiskAccess.currentState(home: home) != .granted ? .staysClosed : .canBeRead
    }

    /// The variables a line gives a value: `NAME=`, `NAME+=`, `${NAME=…}`, `${NAME:=…}`, `${NAME::=…}`, or an
    /// `unset`. Read byte by byte, since a pattern tried at every letter makes a long startup file take seconds.
    private static func variablesGivenAValue(by code: Substring) -> Set<String> {
        var names: Set<String> = []
        for equals in code.utf8.indices where code.utf8[equals] == UInt8(ascii: "=") {
            var before = code[..<equals]
            let isDefault = before.utf8.last == UInt8(ascii: ":")
            if isDefault {
                before = before.dropLast(before.hasSuffix("::") ? 2 : 1)
            } else if before.utf8.last == UInt8(ascii: "+") {
                before = before.dropLast()
            }
            let start = before.utf8.lastIndex { !isInAName($0) }.map(before.utf8.index(after:)) ?? before.startIndex
            guard isAName(before[start...]), !isDefault || before[..<start].hasSuffix("${") else { continue }
            names.insert(String(before[start...]))
        }
        for (_, unset) in runs(of: "unset", in: code) {
            names.formUnion(unset.split { !$0.utf8.allSatisfy(isInAName) }.filter(isAName).map(String.init))
        }
        return names
    }

    /// Where the line runs `command`, and what follows it there.
    private static func runs(of command: String, in code: Substring) -> [(start: Substring.Index, rest: Substring)] {
        guard let first = command.utf8.first else { return [] }
        var found: [(Substring.Index, Substring)] = []
        var rest = code.utf8[...]
        while let start = rest.firstIndex(of: first) {
            rest = rest[rest.index(after: start)...]
            guard code.utf8[start...].starts(with: command.utf8),
                  code.utf8[..<start].last.map(isInAName) != true
            else { continue }
            let after = code[code.utf8.index(start, offsetBy: command.utf8.count)...]
            guard after.first?.isWhitespace == true else { continue }
            found.append((start, after.drop(while: \.isWhitespace)))
        }
        return found
    }

    private static func isInAName(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "_"): true
        default: false
        }
    }

    private static func isAName(_ text: Substring) -> Bool {
        guard let first = text.utf8.first, !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(first) else { return false }
        return text.utf8.allSatisfy(isInAName)
    }

    private static let opensABlock: Set<Substring> = ["if", "case", "for", "while", "until", "select", "repeat", "{"]
    private static let closesABlock: Set<Substring> = ["fi", "esac", "done", "}"]

    /// How many blocks a line opens, less those it closes, counted by the words that open and close them in zsh.
    private static func blocksOpened(by code: Substring) -> Int {
        code.split { $0.isWhitespace || $0 == ";" }.reduce(0) { count, word in
            if opensABlock.contains(word) || word.hasSuffix("{") && !word.hasPrefix("$") { return count + 1 }
            if closesABlock.contains(word) { return count - 1 }
            return count
        }
    }

    /// The folder a value names. Nil when it isn't a plain path, or when anything but a `;` follows the word, such as
    /// `&&` or a redirection.
    private func folder(namedBy value: Substring, home: String, isAGuess: Bool = false) -> URL? {
        guard let (path, rest) = path(startingWith: value, home: home, isAGuess: isAGuess),
              rest.allSatisfy({ $0 == ";" || $0.isWhitespace })
        else { return nil }
        return URL(filePath: (path as NSString).standardizingPath, directoryHint: .isDirectory)
    }

    /// The absolute path the first word of `written` names, read as zsh reads one word: parts in double quotes, in
    /// single quotes, and bare, written one after the other. Nil when any part holds what a plain path can't.
    private func path(
        startingWith written: Substring, home: String, isAGuess: Bool
    ) -> (path: String, rest: Substring)? {
        var path = ""
        var rest = written
        var isFirstPart = true
        while let first = rest.first, !first.isWhitespace, !Self.wordEnds.contains(first) {
            var part: Substring
            if first == "\"" || first == "'" {
                let inside = rest.dropFirst()
                guard let end = inside.firstIndex(of: first) else { return nil }
                part = inside[..<end]
                rest = inside[inside.index(after: end)...]
            } else {
                part = rest.prefix { !$0.isWhitespace && !Self.wordEnds.contains($0) && $0 != "\"" && $0 != "'" }
                rest = rest[part.endIndex...]
                if isFirstPart, part == "~" || part.hasPrefix("~/") {
                    path = home
                    part = part.dropFirst()
                }
            }
            // Nothing inside single quotes stands for anything else.
            guard let expanded = first == "'" ? String(part) : expanding(part, home: home, isAGuess: isAGuess),
                  path.utf8.count + expanded.utf8.count <= Int(PATH_MAX)
            else { return nil }
            path += expanded
            isFirstPart = false
        }
        guard path.hasPrefix("/"), !path.contains(where: Self.notPlain.contains) else { return nil }
        return (path, rest)
    }

    /// `part` with `$NAME`, `${NAME}`, and `${NAME:-default}` worked out, or nil when what it names isn't plain, isn't
    /// settled, unless `isAGuess`, or is longer than any path. zsh doesn't expand the value of a variable again.
    private func expanding(_ part: Substring, home: String, isAGuess: Bool, nesting: Int = 0) -> String? {
        var expanded = ""
        var rest = part
        while let dollar = rest.firstIndex(of: "$") {
            expanded += rest[..<dollar]
            rest = rest[rest.index(after: dollar)...]
            let isBraced = rest.first == "{"
            if isBraced { rest = rest.dropFirst() }
            let end = rest.utf8.firstIndex { !Self.isInAName($0) } ?? rest.endIndex
            let name = String(rest[..<end])
            guard Self.isAName(rest[..<end]), isAGuess || !unsettledVariables.contains(name) else { return nil }
            rest = rest[end...]
            var fallback: Substring?
            if isBraced {
                guard let brace = Self.closingBrace(in: rest) else { return nil }
                let operation = rest[..<brace]
                rest = rest[rest.index(after: brace)...]
                if operation.hasPrefix(":-") || operation.hasPrefix(":=") {
                    fallback = operation.dropFirst(2)
                } else if !operation.isEmpty {
                    return nil
                }
            }
            var value = name == "HOME" ? home : variables[name] ?? ""
            if value.isEmpty, isAGuess, let xdg = Self.xdgDefaults[name] { value = home + xdg }
            if value.isEmpty, let fallback, nesting < Self.deepestNesting {
                value = expanding(fallback, home: home, isAGuess: isAGuess, nesting: nesting + 1) ?? ""
            }
            guard !value.isEmpty, !value.contains(where: Self.notPlain.contains) else { return nil }
            expanded += value
            guard expanded.utf8.count <= Int(PATH_MAX) else { return nil }
        }
        return expanded + rest
    }

    private static func closingBrace(in text: Substring) -> Substring.Index? {
        var open = 0
        for index in text.utf8.indices {
            switch text.utf8[index] {
            case UInt8(ascii: "{"): open += 1
            case UInt8(ascii: "}") where open == 0: return index
            case UInt8(ascii: "}"): open -= 1
            default: break
            }
        }
        return nil
    }

    private static let deepestNesting = 8

    /// Where the XDG Base Directory Specification puts, in the home folder, each folder its variable doesn't name.
    private static let xdgDefaults = [
        "XDG_CONFIG_HOME": "/.config", "XDG_DATA_HOME": "/.local/share", "XDG_STATE_HOME": "/.local/state",
        "XDG_CACHE_HOME": "/.cache",
    ]

    private static let notPlain: Set<Character> = ["$", "`", "\\", "(", ")", "{", "}", "*", "?", "["]

    /// What ends an unquoted word in zsh besides a space, beginning another command, a pipe, or a redirection.
    private static let wordEnds: Set<Character> = [";", "&", "|", "<", ">"]
}
