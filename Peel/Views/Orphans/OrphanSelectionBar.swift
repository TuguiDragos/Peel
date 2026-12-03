import PeelCore
import SwiftUI

/// What the list's checkboxes selected, on a page of Orphaned Files without a bar of its own.
struct OrphanSelectionBar: View {
    @Environment(OrphanLibrary.self) private var orphans
    @Environment(SelectionCarrier.self) private var carrier

    var body: some View {
        if let page = Self.page(of: orphans.carriedParts, seen: carrier.hasSeen) {
            RemovalBar(page: page, isScanning: orphans.isScanning, scan: orphans.scanRun)
        }
    }

    /// The first page holding a selection that counts: a bar on screen counts its page as seen, so it never stands
    /// for a page the person has not chosen on.
    static func page(
        of parts: [CarriedSelection.Part], seen: (CarriedSelection.Page) -> Bool
    ) -> CarriedSelection.Page? {
        parts.lazy.map(\.page).first(where: seen)
    }
}
