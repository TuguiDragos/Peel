import AppKit
import SwiftUI

/// How tall a window's title bar is, its toolbar included, followed as AppKit lays the window out.
@Observable
final class TitleBar {
    /// Nil until a window is followed.
    private(set) var height: CGFloat?
    @ObservationIgnored private var observation: NSKeyValueObservation?

    func follow(_ window: NSWindow) {
        // `contentLayoutRect` is KVO compliant (`NSWindow.h`), and AppKit changes it on the main thread.
        observation = window.observe(\.contentLayoutRect, options: [.initial, .new]) { [weak self, weak window] _, _ in
            MainActor.assumeIsolated {
                guard let self, let window else { return }
                let height = window.frame.height - window.contentLayoutRect.height
                if self.height != height { self.height = height }
            }
        }
    }
}

extension EnvironmentValues {
    /// The title bar above the page: nil while its window is not known yet, 0 for a page drawn outside a window.
    @Entry var titleBarHeight: CGFloat? = 0
}
