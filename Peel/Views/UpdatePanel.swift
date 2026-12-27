import PeelCore
import SwiftUI

/// The update an app waits for, in a panel of its own under the app: the version it brings, with its notes and where
/// the app tells of it on the same line, and how to get it.
struct UpdatePanel<Detail: View, Action: View>: View {
    let version: String
    let notes: ReleaseNotesMemory.Standing
    let link: ReleaseNotesLink?
    @ViewBuilder let detail: Detail
    @ViewBuilder let action: Action

    var body: some View {
        HStack(alignment: .words, spacing: 12) {
            mark
            NoticeLayout(actionsGap: 12, actionsTop: 10, wrapping: .besideTheButtons) {
                words
                ActionRow { action }
                    .noticePart(.actions)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary, in: .rect(cornerRadius: 8))
    }

    private var mark: some View {
        Image(systemName: "arrow.down.circle.fill")
            .font(.title)
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 3) {
            FlowLayout(alignment: .firstTextBaseline, spacing: 10, lineSpacing: 2) {
                Text("Update to \(version)")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                aboutTheNotes
            }
            detail
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .alignmentGuide(.words) { $0[VerticalAlignment.center] }
    }

    @ViewBuilder
    private var aboutTheNotes: some View {
        let line = notes.line(beside: link)
        if line.mention != nil || line.link != nil {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                switch line.mention {
                case .notes(let notes):
                    ReleaseNotesButton(notes: notes, version: version)
                case .onPage(let page):
                    ReleaseNotesLink(url: page, title: "Release Notes", leadsToTheNotes: true)
                case .noneCame:
                    Text("No release notes")
                        .foregroundStyle(.secondary)
                case .unanswered:
                    Text("Release notes unavailable")
                        .foregroundStyle(.secondary)
                        .help(Text("Peel could not get the notes for this update. It asks again later."))
                case nil:
                    EmptyView()
                }
                if line.mention != nil, line.link != nil {
                    Text(verbatim: "·")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                line.link
            }
            .font(.callout)
        }
    }
}

/// What the line of a waiting update says of its notes, before its link.
enum NotesMention: Equatable {
    case notes(ReleaseNotes)
    case onPage(URL)
    case noneCame
    /// No server answered when Peel asked for them.
    case unanswered
}

extension ReleaseNotesMemory.Standing {
    /// What the line of a waiting update says of its notes, and the link it keeps. A link to the notes stands for them
    /// while Peel has none to show, and gives way to Release Notes once it has, their page staying in the More menu.
    func line(beside link: ReleaseNotesLink?) -> (mention: NotesMention?, link: ReleaseNotesLink?) {
        let toTheNotes = link?.leadsToTheNotes == true
        return switch self {
        case .found(let notes): (.notes(notes), toTheNotes ? nil : link)
        case .onPage(let page): (toTheNotes ? nil : .onPage(page), link)
        case .notGiven: (toTheNotes ? nil : .noneCame, link)
        case .unanswered: (toTheNotes ? nil : .unanswered, link)
        case .notAskedYet: (nil, link)
        }
    }
}

extension VerticalAlignment {
    /// The middle of an update panel's title and the line under it, which its mark lines up with.
    private enum Words: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat {
            context[VerticalAlignment.center]
        }
    }

    fileprivate static let words = VerticalAlignment(Words.self)
}
