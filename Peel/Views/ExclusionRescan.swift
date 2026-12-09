import SwiftUI

extension View {
    /// Scans again when the exclusions change, for a tool's page, whose findings its library keeps.
    ///
    /// A scan is filtered by the exclusions as they stand when it runs, so after a change an item just excluded
    /// is still listed, and one taken off the list is still missing. The store remembers which revision each
    /// tool's page last scanned under, because Settings takes the whole pane, and while it is open no tool's page
    /// is on screen to notice. Duplicates and File Search don't use this, since they scan only when the user asks.
    func rescanOnExclusionChange(_ page: String, _ rescan: @escaping () async -> Void) -> some View {
        modifier(ExclusionRescan(page: page, rescan: rescan))
    }

    /// Scans again when the exclusions change, for a page whose findings are made with it and go with it, such as
    /// an app's page: `scannedUnder` is the revision its last scan read, nil before its first, so a page made after a
    /// change scans once, under the exclusions as they are.
    func rescanOnExclusionChange(scannedUnder revision: Int?, _ rescan: @escaping () async -> Void) -> some View {
        modifier(PageExclusionRescan(scannedUnder: revision, rescan: rescan))
    }

    /// Takes off a page what has left the disk, moved by another page or in Finder: when the page appears, when History
    /// changes, and when Peel comes forward.
    func leavesOutWhatLeft(_ leaveOut: @escaping () async -> Void) -> some View {
        modifier(WhatLeft(leaveOut: leaveOut))
    }

    /// Scans again once a Put Back, from History or Undo, brought back what `tool` moved, so it is listed again.
    func rescanAfterPutBack(_ tool: Tool, _ rescan: @escaping () async -> Void) -> some View {
        modifier(PutBackRescan(tool: tool, rescan: rescan))
    }
}

private struct PutBackRescan: ViewModifier {
    @Environment(RemovalHistoryStore.self) private var history
    let tool: Tool
    let rescan: () async -> Void

    func body(content: Content) -> some View {
        content.task(id: history.putBacks) {
            let count = history.putBacks
            guard history.needsRescanAfterPutBack(tool) else { return }
            await rescan()
            // A page that went away dropped its scan, so it still owes one when it comes back.
            if !Task.isCancelled { history.rescannedAfterPutBack(tool, at: count) }
        }
    }
}

private struct WhatLeft: ViewModifier {
    @Environment(RemovalHistoryStore.self) private var history
    let leaveOut: () async -> Void

    func body(content: Content) -> some View {
        content
            .task(id: history.revision) { await leaveOut() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await leaveOut() }
            }
    }
}

private struct PageExclusionRescan: ViewModifier {
    @Environment(ExclusionsStore.self) private var exclusions
    let scannedUnder: Int?
    let rescan: () async -> Void

    func body(content: Content) -> some View {
        content.task(id: exclusions.revision) {
            guard let scannedUnder, scannedUnder != exclusions.revision else { return }
            await rescan()
        }
    }
}

private struct ExclusionRescan: ViewModifier {
    @Environment(ExclusionsStore.self) private var exclusions
    let page: String
    let rescan: () async -> Void

    func body(content: Content) -> some View {
        content.task(id: exclusions.revision) {
            let revision = exclusions.revision
            guard exclusions.needsRescan(page) else { return }
            await rescan()
            if !Task.isCancelled { exclusions.rescanned(page, at: revision) }
        }
    }
}
