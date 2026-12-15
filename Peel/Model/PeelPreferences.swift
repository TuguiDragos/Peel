import Foundation

/// The preferences Peel keeps for itself. The host the tests run in carries Peel's identifier, so its standard domain
/// is the one of the Peel on the Mac: it keeps them in a store made for the run instead.
enum PeelPreferences {
    static let store: UserDefaults = {
        #if DEBUG
        if PeelApp.isHostingTests { return TestHost.preferences }
        #endif
        return .standard
    }()

    /// Keeps Enter Full Screen out of the View menu. AppKit reads this from the standard domain alone, and only before
    /// launch ends.
    static func keepFullScreenOutOfTheViewMenu() {
        UserDefaults.standard.register(defaults: ["NSFullScreenMenuItemEverywhere": false])
    }
}
