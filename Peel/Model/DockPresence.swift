import AppKit

/// Keeps Peel out of the Dock while it shows in the menu bar with no window open, when the person chose so in
/// Settings, and brings it back as soon as one of its windows opens.
final class DockPresence {
    static let shared = DockPresence()

    private var observers: [any NSObjectProtocol] = []

    private init() {}

    /// Whether Peel belongs in the Dock. Hidden, it stays there, since the Dock is where a person brings a hidden app
    /// back: out of the Dock, hidden, Peel would have no way back.
    static func belongsInTheDock(
        hidesFromDock: Bool, showsInMenuBar: Bool, hasAWindowOpen: Bool, isHidden: Bool
    ) -> Bool {
        isHidden || !hidesFromDock || !showsInMenuBar || hasAWindowOpen
    }

    /// Whether Peel keeps running with no window open: while it shows in the menu bar, or while it watches the Trash,
    /// which it then does from the Dock, so it never runs unseen.
    static func keepsRunningWithoutAWindow(showsInMenuBar: Bool, watchesTrash: Bool) -> Bool {
        showsInMenuBar || watchesTrash
    }

    static var keepsRunningWithoutAWindow: Bool {
        let defaults = UserDefaults.standard
        return keepsRunningWithoutAWindow(
            showsInMenuBar: defaults.bool(forKey: SettingsKey.showsInMenuBar),
            watchesTrash: defaults.bool(forKey: SettingsKey.watchesTrash)
        )
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, window.countsAsOpen else { return }
                DockPresence.shared.update(closing: window)
            }
        })
        for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated { DockPresence.shared.update() }
            })
        }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { note in
                let window = note.object as? NSWindow
                MainActor.assumeIsolated {
                    guard let window else { return }
                    DockPresence.shared.comeBack(for: window)
                }
            })
        }
        update()
    }

    /// Puts Peel in the Dock or takes it out, as the rule says for the windows open now but `closing`.
    func update(closing: NSWindow? = nil) {
        guard !observers.isEmpty else { return }
        let defaults = UserDefaults.standard
        let inTheDock = Self.belongsInTheDock(
            hidesFromDock: defaults.bool(forKey: SettingsKey.hidesFromDock),
            showsInMenuBar: defaults.bool(forKey: SettingsKey.showsInMenuBar),
            hasAWindowOpen: NSApp.windows.containsAnOpenWindow(besides: closing),
            isHidden: NSApp.isHidden
        )
        let policy: NSApplication.ActivationPolicy = inTheDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
    }

    private func comeBack(for window: NSWindow) {
        guard window.canBecomeMain, window.isVisible, NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }
}

extension NSWindow {
    /// Whether the window is open for the person: minimized, or on screen and able to be main. AppKit answers that a
    /// minimized window can't be main, and the menu bar panel and the menu bar item's own window never can.
    var countsAsOpen: Bool { isMiniaturized || canBecomeMain && isVisible }
}

extension [NSWindow] {
    func containsAnOpenWindow(besides closing: NSWindow? = nil) -> Bool {
        contains { $0 !== closing && $0.countsAsOpen }
    }
}
