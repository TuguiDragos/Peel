import AppKit
import SwiftUI

/// A page's title with the count of what the page lists beside it, or under it when the title leaves no room there.
struct TitleWithCount<Title: View>: View {
    /// Nil while the page has no count to give, and then no badge shows.
    let count: Int?
    let systemImage: String
    @ViewBuilder let title: Title

    var body: some View {
        let lowercaseMiddle = Self.titleFont.xHeight / 2
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                title
                // On the middle of the title's lowercase letters, where the eye puts the middle of a word: the middle
                // of its capitals reads high beside a title of mostly lowercase letters.
                badge.alignmentGuide(.firstTextBaseline) { badge in
                    badge[VerticalAlignment.center] + lowercaseMiddle
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                title
                badge
            }
        }
    }

    @ViewBuilder
    private var badge: some View {
        if let count {
            Badge(title: Text("^[\(count) item](inflect: true)"), systemImage: systemImage)
        }
    }

    /// The font `pageTitle()` and `pageHeading()` draw a title in.
    static var titleFont: NSFont {
        NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .title1).pointSize, weight: .bold)
    }
}
