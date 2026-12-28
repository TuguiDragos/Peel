import PeelCore
import SwiftUI

/// What Peel was asked to move in one removal and did not, with the reason for each item.
struct RefusalDetailView: View {
    @Environment(ExclusionsStore.self) private var exclusions
    let batch: RefusalBatch
    /// The records whose item is still where it was, looked at once the page opens.
    @State private var stillThere: Set<RefusalRecord.ID> = []

    /// The tools the items were asked to move from, in their order, where a new scan judges them again.
    private var tools: [Tool] {
        var seen: Set<Tool> = []
        return batch.records.compactMap { Tool(rawValue: $0.tool) }.filter { seen.insert($0).inserted }
    }

    var body: some View {
        // Read here rather than in the rows: a value only the list's rows read is read when the list builds them, so
        // the page doesn't follow it, and a look that answers after they were built never reaches them.
        let there = stillThere
        let excluded = exclusions.exclusions
        List {
            PageHeader(systemImage: "nosign") {
                Text(verbatim: batch.title)
                    .pageTitle()
                    .textSelection(.enabled)
                    .helpWhereCut(Text(verbatim: batch.title))
            } details: {
                TimelineView(.everyMinute) { context in
                    if SinceNow.isLater(batch.date, than: context.date) {
                        Text("You asked to move these on \(batch.date, format: .dateTime.day().month(.wide).year().hour().minute()).")
                    } else {
                        Text("You asked to move these \(batch.date, format: .sinceNow), on \(batch.date, format: .dateTime.day().month(.wide).year().hour().minute()).")
                    }
                }
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .listRowSeparator(.hidden)

            Section {
                ForEach(Array(batch.records.enumerated()), id: \.element.id) { index, record in
                    RefusalRecordRow(
                        record: record,
                        isExcluded: excluded.excludesByName(record.url),
                        isStillThere: there.contains(record.id),
                        isFirst: index == 0
                    )
                }
                .listRowSeparator(.hidden)
            } header: {
                Text("Items")
            }

            if !tools.isEmpty {
                PageActions {
                    ForEach(tools, id: \.self) { tool in
                        Button { Navigator.shared.requestedTool = tool } label: { Text("Open \(Text(tool.title))") }
                    }
                }
            }
        }
        .accessibilityLabel(Text(verbatim: batch.title))
        .scrollBarBelowSectionHeaders()
        .task(id: batch.id) {
            let present = await URL.present(among: batch.records.map(\.url)) ?? []
            stillThere = Set(batch.records.filter { present.contains($0.url) }.map(\.id))
        }
        .toolbar(removing: .title)
    }
}

struct RefusalRecordRow: View {
    let record: RefusalRecord
    let isExcluded: Bool
    /// Whether the item is still where it was, so Finder can show it.
    let isStillThere: Bool
    var isFirst = false

    var body: some View {
        MarksAfterLines(spacing: 10) {
            HStack(spacing: 10) {
                MarkBeforeLines {
                    Image(systemName: "nosign")
                        .foregroundStyle(.secondary)
                        .frame(width: 20)
                        .accessibilityHidden(true)
                } lines: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.url.abbreviatedPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(explanation)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
        } marks: {
            if isStillThere {
                ShowInFinderButton(url: record.url)
            }
        }
        .tableRow(isFirst: isFirst)
        .contextMenu {
            ItemMenu(url: record.url, isExcluded: isExcluded)
        }
    }

    /// Why the item stayed, in the words Peel shows when it refuses. A reason this version doesn't know is shown
    /// as it was stored.
    private var explanation: String {
        record.failureReason?.explanation ?? record.detail ?? record.reason
    }
}
