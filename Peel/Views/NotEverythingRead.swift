import AppKit
import PeelCore
import SwiftUI

/// A page that found nothing names these instead of saying that nothing is there.
struct UnreadPlaces: Equatable {
    var unreadable: [URL] = []
    var needsFullDiskAccess = false
    var crowded: [CrowdedFolder] = []
    var cutShort: [URL] = []

    var isEmpty: Bool { self == UnreadPlaces() }

    var title: LocalizedStringResource? { isEmpty ? nil : "Not Everything Could Be Read" }

    var passedBy: [String] {
        crowded.map { folder in
            guard let entries = folder.entries else {
                return String(localized: "Peel did not look inside \(folder.url.abbreviatedPath), which holds too many items to read.")
            }
            return String(localized: "Peel did not look inside \(folder.url.abbreviatedPath), which holds \(entries) items, too many to read.")
        } + cutShort.map {
            String(localized: "Peel looked inside only part of \($0.abbreviatedPath), which holds more folders than Peel looks through.")
        }
    }
}

struct NotEverythingRead: View {
    let places: UnreadPlaces
    var saying: Text?
    var more: [String] = []

    var body: some View {
        let passedBy = places.crowded.map(\.url) + places.cutShort
        ContentUnavailableView {
            Label("Not Everything Could Be Read", systemImage: "exclamationmark.triangle")
        } description: {
            UnreadableFoldersDetail(
                folders: places.unreadable, needsFullDiskAccess: places.needsFullDiskAccess, saying: saying,
                more: places.passedBy + more
            )
        } actions: {
            EmptyStateActions {
                UnreadableFoldersActions(
                    folders: places.unreadable.isEmpty ? [] : places.unreadable + passedBy,
                    needsFullDiskAccess: places.needsFullDiskAccess
                )
                if places.unreadable.isEmpty, !passedBy.isEmpty {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(passedBy) }
                }
            }
        }
    }
}
