import PeelCore
import SwiftUI

/// The last table of an app's page: what the app opens by default and the packages that installed it, each a row
/// that sums up what it holds and lists it under itself once opened. Both start closed, and so does every page made
/// for another app.
struct MoreAboutSection: View {
    enum Row: Hashable {
        case defaultApps
        case packages
    }

    static let filesNote: LocalizedStringResource = "These kinds of files open with this app. Once it is gone, macOS opens each with the app Peel shows, and a kind under No app has nothing else to open it. Peel never changes which app opens what; you choose that in Finder, with Get Info."
    static let linksNote: LocalizedStringResource = "These links open with this app now. Once it is gone, they open with the app Peel shows; to choose another, use System Settings or that app."
    static let receiptsNote: LocalizedStringResource = "macOS keeps a receipt of the files a package installed. The ones outside the app are listed only to show them, since other software may rely on them. Forgetting the receipt, from the More menu, moves it to the Trash and leaves the files in place."
    /// How many files are listed per package. The rest are counted, and the Package Receipts page lists them all.
    static let mostListed = 12

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let app: InstalledApp
    /// The kinds of files the app opens by default, by the app that would open them once it is gone.
    let files: [DefaultHandOver]
    let links: [DefaultHandOver]
    let receipts: [PackageReceipt]
    /// What each package put outside the app.
    let filesOutside: [PackageReceipt.ID: [PackageReceipt.Item]]
    @Binding var open: Set<Row>

    var body: some View {
        let takeOvers = files.map { TakeOver(handOver: $0, kind: .fileKind) }
            + links.map { TakeOver(handOver: $0, kind: .link) }
        let fileKinds = files.map(\.count).reduce(0, +)
        let linkKinds = links.map(\.count).reduce(0, +)
        if !takeOvers.isEmpty || !receipts.isEmpty {
            Section {
                if !takeOvers.isEmpty {
                    OpeningRow(
                        symbol: "arrow.up.forward.app",
                        title: Self.title(files: fileKinds, links: linkKinds),
                        note: Self.note(files: !files.isEmpty, links: !links.isEmpty),
                        detail: Self.summary(of: takeOvers.map(\.handOver)),
                        isFirst: true,
                        isOpen: open.contains(.defaultApps)
                    ) {
                        toggle(.defaultApps)
                    }
                    .listRowSeparator(.hidden)
                    if open.contains(.defaultApps) {
                        ForEach(takeOvers) { TakeOverRow(takeOver: $0) }
                            .listRowSeparator(.hidden)
                    }
                }
                if !receipts.isEmpty {
                    OpeningRow(
                        symbol: "shippingbox",
                        title: Self.packagesTitle(count: receipts.count),
                        note: String(localized: Self.receiptsNote),
                        detail: receipts.map(\.identifier).joined(separator: ", "),
                        isFirst: takeOvers.isEmpty,
                        isOpen: open.contains(.packages)
                    ) {
                        toggle(.packages)
                    }
                    .listRowSeparator(.hidden)
                    if open.contains(.packages) {
                        ForEach(receipts) { receipt in
                            let outside = filesOutside[receipt.id] ?? []
                            PackageRow(receipt: receipt, putNothingOutside: outside.isEmpty)
                            ForEach(outside.prefix(Self.mostListed)) { PackageFileRow(item: $0) }
                            if outside.count > Self.mostListed {
                                MoreFilesRow(count: outside.count - Self.mostListed)
                            }
                        }
                        .listRowSeparator(.hidden)
                    }
                }
            } header: {
                SectionHeaderLine {
                    Text("More About \(app.name)")
                } actions: {
                    EmptyView()
                }
            }
        }
    }

    /// How many summary rows the section has, which its skeleton keeps.
    static func rows(files: [DefaultHandOver], links: [DefaultHandOver], receipts: [PackageReceipt]) -> Int {
        (files.isEmpty && links.isEmpty ? 0 : 1) + (receipts.isEmpty ? 0 : 1)
    }

    private func toggle(_ row: Row) {
        withAnimation(reduceMotion ? nil : Motion.step.animation) {
            open.formSymmetricDifference([row])
        }
    }

    static func title(files: Int, links: Int) -> String {
        switch (files, links) {
        case (_, 0): String(inflecting: "Default App for ^[\(files) Kind](inflect: true) of ^[File](agreeWithArgument: 1)")
        case (0, _): String(inflecting: "Default App for ^[\(links) Kind](inflect: true) of ^[Link](agreeWithArgument: 1)")
        default:
            String(inflecting: "Default App for ^[\(files) Kind](inflect: true) of ^[File](agreeWithArgument: 1) and ^[\(links) Kind](inflect: true) of ^[Link](agreeWithArgument: 2)")
        }
    }

    static func note(files: Bool, links: Bool) -> String {
        [
            files ? String(localized: filesNote) : nil,
            links ? String(localized: linksNote) : nil,
        ].compactMap(\.self).joined(separator: "\n\n")
    }

    static func packagesTitle(count: Int) -> String {
        count == 1 ? String(localized: "Installed by a Package") : String(localized: "Installed by \(count) Packages")
    }

    /// Who takes over and how many kinds each takes, in the order given, with what nothing else opens last.
    static func summary(of handOvers: [DefaultHandOver]) -> String {
        var apps: [String] = []
        var counts: [String: Int] = [:]
        var opensWithNothing = 0
        for handOver in handOvers {
            guard let app = handOver.app else {
                opensWithNothing += handOver.count
                continue
            }
            if counts[app] == nil { apps.append(app) }
            counts[app, default: 0] += handOver.count
        }
        let named = apps.map { "\($0) \(counts[$0, default: 0].formatted())" }
        let nothing = opensWithNothing > 0 ? ["\(String(localized: "No app")) \(opensWithNothing.formatted())"] : []
        return (named + nothing).joined(separator: " · ")
    }

    static func handOverTitle(of handOver: DefaultHandOver, kind: DefaultRole.Kind) -> String {
        let count = handOver.count
        return switch (handOver.app, kind) {
        case (let app?, .fileKind):
            String(inflecting: "\(app) would open ^[\(count) kind](inflect: true) of ^[file](agreeWithArgument: 2)")
        case (let app?, .link):
            String(inflecting: "\(app) would open ^[\(count) kind](inflect: true) of ^[link](agreeWithArgument: 2)")
        case (nil, .fileKind):
            String(inflecting: "No app on this Mac opens ^[\(count) kind](inflect: true) of ^[file](agreeWithArgument: 1)")
        case (nil, .link):
            String(inflecting: "No app on this Mac opens ^[\(count) kind](inflect: true) of ^[link](agreeWithArgument: 1)")
        }
    }

    /// `name` with a place to break a line before each extension after the first.
    static func breakable(_ name: String) -> String {
        // Unicode allows no break before a period, even after a space; a zero width space allows one after it.
        name.replacingOccurrences(of: ", .", with: ", \u{200B}.")
    }
}

private struct TakeOver: Identifiable {
    let handOver: DefaultHandOver
    let kind: DefaultRole.Kind
    var id: String { "\(kind.rawValue):\(handOver.app ?? "")" }
}

/// A row that sums up what it holds, with its arrow at the end. What it opens are rows of the list under it, so each
/// has the room every row of a table has and sits between its lines.
private struct OpeningRow: View {
    let symbol: String
    let title: String
    let note: String
    let detail: String
    let isFirst: Bool
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .drawnInSkeleton(cornerRadius: 5)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(verbatim: title)
                        .barInSkeleton()
                        .fixedSize(horizontal: false, vertical: true)
                    InfoNote(name: title, detail: Text(verbatim: note), isInRow: true)
                }
                Text(verbatim: detail)
                    .barInSkeleton()
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 12)
            Button(action: toggle) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 90 : 0))
                    .drawnInSkeleton(cornerRadius: 3)
                    .minimumTarget()
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityLabel(Text(verbatim: title))
            .accessibilityValue(isOpen ? Text("Expanded") : Text("Collapsed"))
        }
        .contentShape(.rect)
        .onTapGesture(perform: toggle)
        .tableRow(isFirst: isFirst)
    }
}

/// The app that would open some of the kinds once this one is gone, with its icon, or No app.
private struct TakeOverRow: View {
    let takeOver: TakeOver
    private var handOver: DefaultHandOver { takeOver.handOver }

    var body: some View {
        HStack(spacing: 10) {
            icon
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: handOver.app ?? String(localized: "No app"))
                Text(verbatim: handOver.kinds.map(MoreAboutSection.breakable).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if handOver.app == nil {
                    Group {
                        if takeOver.kind == .fileKind {
                            Text("The files stay where they are. They will not open with a double-click until you install an app that reads them.")
                        } else {
                            Text("Clicking such a link opens nothing until you install an app that opens it.")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            Text(handOver.count, format: .number)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: MoreAboutSection.handOverTitle(of: handOver, kind: takeOver.kind)))
        .accessibilityValue(Text(verbatim: handOver.kinds.joined(separator: ", ")))
        .tableRow(isFirst: false)
        .padding(.leading, 30)
    }

    @ViewBuilder
    private var icon: some View {
        if let url = handOver.appURL {
            AppIcon(url: url)
                .frame(width: 18, height: 18)
        } else if handOver.app == nil {
            Image(systemName: "exclamationmark.triangle")
                .foregroundStyle(Color.accentColor)
        } else {
            Image(systemName: "app.dashed")
                .foregroundStyle(.secondary)
        }
    }
}

/// A package that installed the app.
private struct PackageRow: View {
    let receipt: PackageReceipt
    let putNothingOutside: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: receipt.identifier)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if putNothingOutside {
                    Text("Outside the app, Peel found nothing that belongs to this package alone.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
        }
        .tableRow(isFirst: false)
        .padding(.leading, 30)
    }
}

/// A file a package put outside the app.
private struct PackageFileRow: View {
    let item: PackageReceipt.Item

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.requiresPrivileges ? "lock.fill" : "doc")
                .foregroundStyle(.secondary)
                .frame(width: 20)
                // The lock is the only place that says so; the document says nothing.
                .accessibilityLabel(Text("Needs administrator access"))
                .accessibilityHidden(!item.requiresPrivileges)
            Text(item.url.abbreviatedPath)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 12)
            Text(item.size.byteCount)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .tableRow(isFirst: false)
        .padding(.leading, 60)
    }
}

/// How many more files a package put outside the app than are listed.
private struct MoreFilesRow: View {
    let count: Int

    var body: some View {
        Text("And ^[\(count) more file](inflect: true). Package Receipts lists them all.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tableRow(isFirst: false)
            .padding(.leading, 60)
    }
}

/// More About in a page's skeleton: its heading and its summary rows, closed.
struct MoreAboutSkeleton: View {
    let rows: [SkeletonRow]

    var body: some View {
        Section {
            ForEach(rows) { row in
                OpeningRow(
                    symbol: "circle", title: MoreAboutSection.title(files: 2, links: 0), note: "",
                    detail: SkeletonWords.name(row.index), isFirst: row.index == 0, isOpen: false
                ) {}
                .listRowSeparator(.hidden)
            }
        } header: {
            SectionHeaderLine {
                SkeletonText(String(localized: "More About \(SkeletonWords.name(0))"))
            } actions: {
                EmptyView()
            }
        }
    }
}
