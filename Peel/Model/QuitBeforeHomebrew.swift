import AppKit
import PeelCore

/// What a Homebrew command on some casks quits first: Homebrew replaces or deletes a cask's app from under it, and
/// quits it only when the cask asks, through Apple events Peel is not allowed to send.
struct QuitBeforeHomebrew {
    let processes: [NSRunningApplication]
    let reopening: [URL]
    private var open: (URL) -> Void = { url in
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: nil)
    }

    init(reopening: [URL], opening open: @escaping (URL) -> Void) {
        (processes, self.reopening, self.open) = ([], reopening, open)
    }

    @MainActor
    init(_ packages: [HomebrewPackage], library: AppLibrary) {
        let running = RunningCopies.current
        var seen: Set<pid_t> = []
        var processes: [RunningCopies.Process] = []
        for cask in packages where cask.kind == .cask {
            processes += RunningCopies.belonging(
                toCask: cask, apps: library.apps(of: cask), among: running, installedApps: library.apps
            ).filter { seen.insert($0.identifier).inserted }
        }
        self.processes = processes.compactMap { NSRunningApplication(processIdentifier: $0.identifier) }
        reopening = RunningCopies.toReopen(afterQuitting: processes, apps: library.apps)
    }

    func reopen() async {
        let present = await URL.present(among: reopening) ?? []
        reopening.filter(present.contains).forEach(open)
    }
}
