import AppKit
import PeelCore
import SwiftUI

/// The places a scan did not read, or read only in part, which a page that found nothing names instead of saying that
/// nothing is there.
struct UnreadPlaces: Equatable {
    var unreadable: [URL] = []
    var needsFullDiskAccess = false
    var crowded: [CrowdedFolder] = []
    /// The folders whose folders the scan did not all reach.
    var cutShort: [URL] = []

    var isEmpty: Bool { self == UnreadPlaces() }

    /// The heading of that page, and what VoiceOver hears of it; nil when everything was read.
    var title: LocalizedStringResource? { isEmpty ? nil : "Not Everything Could Be Read" }

    /// A sentence for each folder the scan passed by, whole or in part.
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

/// The message of a page that found nothing and left `places` unread, with what `UnreadableFoldersDetail` takes.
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
