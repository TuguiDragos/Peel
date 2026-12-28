import Foundation

/// A `brew` that answers for a made-up Homebrew and notes what it was asked.
struct StandInBrew {
    let folder = FileManager.default.temporaryDirectory.appending(
        path: "PeelTests-brew-\(UUID().uuidString)", directoryHint: .isDirectory
    )

    var url: URL { folder.appending(path: "bin/brew") }

    private var log: URL { folder.appending(path: "asked") }

    /// Each is what the `brew` command of that name runs, in shell.
    init(
        hasDefinitions: Bool = true,
        info: String = #"echo '{"formulae":[],"casks":[]}'"#,
        cleanup: String = ":",
        update: String = ":",
        config: String = ":",
        upgrade: String = ":",
        uninstall: String = ":",
        tapInfo: String = ":"
    ) throws {
        let manager = FileManager.default
        let path = folder.path(percentEncoded: false)
        let script = """
        #!/bin/sh
        echo "$1" >> '\(log.path(percentEncoded: false))'
        case "$1" in
          --version) echo 'Homebrew 7.0.0' ;;
          --prefix|--repository) echo '\(path)' ;;
          --cellar) echo '\(path)Cellar' ;;
          --caskroom) echo '\(path)Caskroom' ;;
          --cache) echo '\(path)cache' ;;
          info) \(info) ;;
          cleanup) \(cleanup) ;;
          update) \(update) ;;
          config) \(config) ;;
          upgrade) \(upgrade) ;;
          uninstall) \(uninstall) ;;
          tap-info) \(tapInfo) ;;
        esac

        """
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(script.utf8).write(to: url)
        try manager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path(percentEncoded: false))
        if hasDefinitions { try bringDefinitions() }
    }

    private var definitions: URL { folder.appending(path: "cache/api/internal/packages.made_up.jws.json") }

    func bringDefinitions() throws {
        try FileManager.default.createDirectory(
            at: definitions.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data().write(to: definitions)
    }

    func loseDefinitions() throws {
        try FileManager.default.removeItem(at: definitions)
    }

    func asked() throws -> [String] {
        try String(contentsOf: log, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    func goAway() {
        try? FileManager.default.removeItem(at: folder)
    }
}
