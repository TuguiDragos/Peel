import Foundation
@testable import Peel
import SwiftUI
import Testing

@MainActor
struct OrphanGroupActionsTests {
    private static let actions = OrphanGroupActions(
        documents: [URL(filePath: "/Users/me/Library/Containers/org.example.tide/Data/Documents")]
    ) {}

    @Test func showInFinderAndThisBelongsToShareALine() {
        let runs = Ink.runs(of: Self.actions, width: 480)

        #expect(runs.count == 2, "\(runs)")
        #expect(abs((runs.first?.minY ?? 0) - (runs.last?.minY ?? 0)) < 0.5, "\(runs)")
    }

    @Test func thisBelongsToGoesUnderShowInFinderOnlyWhereTheLineHasNoRoom() {
        let wide = Ink.runs(of: Self.actions, width: 480)
        let narrow = Ink.runs(of: Self.actions, width: 150)

        #expect(narrow.count == 1, "\(narrow)")
        #expect((narrow.first?.height ?? 0) > 1.5 * (wide.first?.height ?? .infinity), "\(narrow) \(wide)")
    }
}
