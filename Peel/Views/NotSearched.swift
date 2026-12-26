import PeelCore
import SwiftUI

/// What a list says of a place it leaves out because Peel reaches it through a link, which Peel does not look through,
/// or because the disk mounted there does not answer: a row for each place under the heading Not Searched, at the end
/// of the list, with where its link leads.
enum NotSearched {
    static let heading: LocalizedStringResource = "Not Searched"

    static func reason(isOnASilentDisk: Bool = false) -> LocalizedStringResource {
        isOnASilentDisk ? "The disk there did not answer." : "Peel does not look through links."
    }

    static func symbol(for place: LinkedPlace) -> String {
        place.isOnASilentDisk ? "externaldrive.badge.xmark" : "link"
    }

    /// Where the link of `place` leads, with `path` written for the place it leads to.
    static func leadsTo(_ place: LinkedPlace, writing path: String) -> LocalizedStringResource {
        guard !place.isTheLink else { return "A link to \(path)" }
        return "In \(place.link.abbreviatedPath), a link to \(path)"
    }

    /// What the row's symbol says in place of a checkbox: the place, and its words in full, which its row may cut.
    static func whyNot(_ place: LinkedPlace) -> ExplainingCheckbox.WhyNot {
        let whereItLeads = place.target.map { NotSearched.leadsTo(place, writing: $0.abbreviatedPath) }
        let words = [whereItLeads, reason(isOnASilentDisk: place.isOnASilentDisk)].compactMap(\.self)
            .map { String(localized: $0) }
        return ExplainingCheckbox.WhyNot(
            heading: place.spelled.abbreviatedPath, detail: words.joined(separator: "\n"), symbol: symbol(for: place)
        )
    }

    /// The words under the place: where its link leads, on one line, its path shortened in the middle until the line
    /// fits, so the words before it stay whole; then why.
    struct Details: View {
        let place: LinkedPlace

        var body: some View {
            if let target = place.target?.abbreviatedPath {
                ViewThatFits(in: .horizontal) {
                    ForEach(ShortenedPath.forms(of: target), id: \.self) { path in
                        Text(NotSearched.leadsTo(place, writing: path))
                    }
                }
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(NotSearched.leadsTo(place, writing: target)))
            }
            Text(NotSearched.reason(isOnASilentDisk: place.isOnASilentDisk))
        }
    }
}

/// A place left out, as a row of a list whose rows carry a symbol: the link's or the disk's symbol, the place, its
/// details, and the link itself in Finder.
struct NotSearchedRow: View {
    let place: LinkedPlace

    var body: some View {
        ToolRow(systemImage: NotSearched.symbol(for: place)) {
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

/// The places left out, in the skeleton of a list, each as `row` lays it out.
struct NotSearchedSkeleton<Row: View>: View {
    let places: [SkeletonRow]
    @ViewBuilder let row: Row

    var body: some View {
        if !places.isEmpty {
            Section {
                ForEach(places) { _ in row }
                    .listRows()
            } header: {
                SkeletonText(String(localized: NotSearched.heading))
            }
        }
    }
}

extension NotSearched {
    struct SkeletonName: View {
        var body: some View {
            SkeletonText(SkeletonWords.folder.abbreviatedPath)
                .lineLimit(1)
        }
    }

    struct SkeletonDetails: View {
        var body: some View {
            SkeletonText(String(localized: "A link to \(SkeletonWords.folder.abbreviatedPath)"))
                .lineLimit(1)
            SkeletonText(String(localized: NotSearched.reason()))
        }
    }
}
