import AppKit
import os
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing
import UserNotifications

@MainActor
struct FileSearchAccessTests {
    @Test func thePageSearchesAgainOnceFullDiskAccessComes() async throws {
        let made = try await MadeUpPages(), madeUp = try MadeUpDefaults()
        defer {
            made.forget()
            madeUp.forget()
        }
        let access = OSAllocatedUnfairLock(initialState: AccessState.missing)
        let home = HomeModel(
            helper: .notAsking(), defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { access.withLock { $0 } }, readsModelName: { nil },
            readsNotifications: { .notDetermined }
        )
        await home.refresh()
        let library = FileSearchLibrary(run: { _, _, _ in
            var results = FileSearchResults()
            results.needsFullDiskAccess = access.withLock { $0 } != .granted
            return results
        }, exclusionsNow: { .none })
        library.criteria.name = "report"
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 365, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true
        )
        window.contentView = NSHostingView(
            rootView: made.inPeel(FileSearchList().environment(library).environment(home))
        )
        window.layoutIfNeeded()
        try await until("the page searches without it") { library.results?.needsFullDiskAccess == true }

        access.withLock { $0 = .granted }
        await home.refresh()

        try await until("the page searches again") { library.results?.needsFullDiskAccess == false }
    }
}
