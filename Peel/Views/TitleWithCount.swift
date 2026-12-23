import SwiftUI

/// A page's title with the count of what the page lists beside it, or under it when the title leaves no room there.
struct TitleWithCount<Title: View>: View {
    /// Nil while the page has no count to give, and then no badge shows.
    let count: Int?
    let systemImage: String
    /// True while the page works its count out: the badge then only keeps its room, for the count it last had.
    var awaitsCount = false
    @ViewBuilder let title: Title

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                title
                badge.besideWords(in: Self.titleFont)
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
                .opacity(awaitsCount ? 0 : 1)
                .accessibilityHidden(awaitsCount)
        }
    }

    /// The font `pageTitle()` and `pageHeading()` draw a title in.
    static var titleFont: Font {
        .title.bold()
    }
}
