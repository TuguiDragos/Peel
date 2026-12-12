import PeelCore
import SwiftUI

/// What a list says of a place it leaves out because Peel reaches it through a link, which Peel does not look through:
/// a row for each place under the heading Not Searched, at the end of the list, with where its link leads.
enum NotSearched {
    static let heading: LocalizedStringResource = "Not Searched"
    static let reason: LocalizedStringResource = "Peel does not look through links."

    /// Where the link of `place` leads, or nil when the link could not be read.
    static func leadsTo(_ place: LinkedPlace) -> LocalizedStringResource? {
        guard let target = place.target?.abbreviatedPath else { return nil }
        guard !place.isTheLink else { return "A link to \(target)" }
        return "In \(place.link.abbreviatedPath), a link to \(target)"
    }

    /// What the link's symbol says in place of a checkbox: the place, and its words in full, which its row may cut.
    static func whyNot(_ place: LinkedPlace) -> ExplainingCheckbox.WhyNot {
        let words = [leadsTo(place), reason].compactMap(\.self).map { String(localized: $0) }
        return ExplainingCheckbox.WhyNot(
            heading: place.spelled.abbreviatedPath, detail: words.joined(separator: "\n"), symbol: "link"
        )
    }

    /// The words under the place: where its link leads, on one line so a path is never broken, then why.
    struct Details: View {
        let place: LinkedPlace

        var body: some View {
            if let leadsTo = NotSearched.leadsTo(place) {
                Text(leadsTo)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(NotSearched.reason)
        }
    }
}

/// A place left out, as a row of a list whose rows carry a symbol: the link's symbol, the place, its details, and the
/// link itself in Finder.
struct NotSearchedRow: View {
    let place: LinkedPlace

    var body: some View {
        ToolRow(systemImage: "link") {
            Text(verbatim: place.spelled.abbreviatedPath)
                .lineLimit(1)
                .truncationMode(.middle)
        } details: {
            NotSearched.Details(place: place)
        } trailing: {
            ShowInFinderButton(url: place.link)
        }
        .help(Text(verbatim: NotSearched.whyNot(place).detail))
    }
}
