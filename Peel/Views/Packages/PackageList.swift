import PeelCore
import SwiftUI

struct PackageList: View {
    @Environment(PackageLibrary.self) private var packages
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(HelperModel.self) private var helper
    @Environment(HomeModel.self) private var home
    @State private var searchText = ""
    @State private var receiptsToForget: ForgetAll?

    static let noAnswer: LocalizedStringResource = "Peel asked macOS which packages are installed and got no answer, so it cannot list them. Rescan to try again."
    static let receiptOnlyNote: LocalizedStringResource = "macOS still counts these packages as installed, though nothing on their receipts is left. Forgetting moves the receipts to the Trash, and History can put them back."

    var body: some View {
        @Bindable var packages = packages
        let filtered = filteredReceipts
        let receiptsOnly = filtered.filter(\.nothingLeftOnDisk)
        let forgettable = PackageActions.forgettableNow(receiptsOnly, canUseHelper: helper.canAct)
        let forAllUsers = PackageReceipt.sayingForAllUsers(packages.receipts ?? [])
        let forgetAll = receiptsOnly.isEmpty ? nil : MenuCommand(
            title: "Forget All Receipts with Nothing Left…",
            isEnabled: !packages.isWorking && !forgettable.isEmpty && history.mayMove
        ) {
            receiptsToForget = ForgetAll(
                receipts: forgettable, waitingForTheHelper: receiptsOnly.count - forgettable.count
            )
        }

        List(selection: $packages.selection) {
            if !receiptsOnly.isEmpty {
                Section {
                    SectionRows(data: receiptsOnly, opensTheList: true) {
                        row(for: $0, sayingForAllUsers: forAllUsers.contains($0.id))
                    }
                } header: {
                    SectionHeaderLine {
                        heading("Receipt Only", Self.receiptOnlyNote)
                    } count: {
                        Text("^[\(receiptsOnly.count) package](inflect: true)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } actions: {
                        Button {
                            forgetAll?.perform()
                        } label: {
                            Text("Forget All")
                                .minimumTarget()
                        }
                        .buttonStyle(.borderless)
                        .disabled(forgetAll?.isEnabled != true)
                        .help(forgetAllHelp(forgettable.isEmpty))
                    }
                }
            }
            Section {
                ForEach(filtered.filter { !$0.nothingLeftOnDisk }) {
                    row(for: $0, sayingForAllUsers: forAllUsers.contains($0.id))
                }
                .listRows()
            } header: {
                if !receiptsOnly.isEmpty {
                    Text("Installed Packages")
                }
            }
        }
        .accessibilityLabel(Text(Tool.packages.title))
        .forgetReceiptsDialog(for: $receiptsToForget)
        .focusedSceneValue(\.forgetAllReceipts, forgetAll)
        .scanState(
            phase(filtered), scan: packages.scanRun,
            rows: packages.receipts?.map { AnyHashable($0.id) }
        ) {
            if packages.couldNotAsk {
                ContentUnavailableView(
                    "macOS Didn’t Answer",
                    systemImage: "exclamationmark.triangle",
                    description: Text(Self.noAnswer)
                )
            } else if packages.receipts?.isEmpty == true {
                ContentUnavailableView(
                    "No Package Receipts",
                    systemImage: "shippingbox",
                    description: Text("Software installed with an installer package not made by Apple, for every account or for you alone, will appear here.")
                )
            } else if filtered.isEmpty, !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        } skeleton: {
            PackageSkeleton()
        }
        .rowsAtLeast(34)
        .remembersSkeletonShape(of: .packages) {
            packages.receipts.map { PackageSkeleton.shape(of: $0, canUseHelper: helper.canAct) }
        }
        .columnSearch(
            text: $searchText, prompt: "Search Package Receipts", when: packages.receipts?.isEmpty == false
                || isFirstScan && SkeletonShapes.listed(0..<2, of: .packages)
        )
        .navigationTitle(Text(Tool.packages.title))
        .announcesScan(
            packages.isScanning,
            found: packages.summary,
            couldNotLook: packages.couldNotAsk ? "macOS Didn’t Answer" : nil,
            wasStopped: packages.scanRun.wasStopped
        )
        .toolbar {
            ToolbarItem {
                RescanButton(isDisabled: packages.isWorking, scan: packages.scanRun) {
                    await packages.refresh()
                }
            }
        }
        .task {
            guard packages.receipts == nil else {
                await packages.refreshIfReceiptsChanged()
                return
            }
            guard !packages.scanRun.isWaitedFor, !packages.scanRun.wasStopped else { return }
            await packages.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await packages.refreshIfReceiptsChanged() }
        }
        .onChange(of: history.revision) {
            Task { await packages.refreshIfReceiptsChanged() }
        }
        .rescanOnExclusionChange("PackageList") { await packages.refresh() }
        .rescanAfterPutBack(.packages) { await packages.refresh() }
    }

    /// While the page's first scan runs and hasn't been stopped.
    private var isFirstScan: Bool {
        packages.receipts == nil && !packages.scanRun.wasStopped
    }

    private func phase(_ filtered: [PackageReceipt]) -> ScanPhase {
        if packages.receipts == nil { return packages.scanRun.wasStopped ? .stopped : .scanning(.walk) }
        if packages.couldNotAsk { return .message }
        if packages.receipts?.isEmpty == true { return .message }
        if filtered.isEmpty, !searchText.isEmpty { return .message }
        return .content
    }

    /// Why Forget All is off: the step the helper asks for, when nothing can be forgotten without it.
    private func forgetAllHelp(_ waitsForTheHelper: Bool) -> Text {
        guard waitsForTheHelper else { return Text(verbatim: history.holdingReason?.explanation ?? "") }
        return home.helperStep.map { Text($0.title) } ?? Text(verbatim: "")
    }

    private func row(for receipt: PackageReceipt, sayingForAllUsers: Bool) -> some View {
        PackageRowLayout {
            Text(receipt.identifier)
        } details: {
            if let name = receipt.name {
                Text(verbatim: name)
            }
            if receipt.nothingLeftOnDisk {
                Text("Receipt only")
            } else if !receipt.installedApps.isEmpty {
                Text("Still installed")
            } else if receipt.holdsNothingToRemove {
                Text("Nothing Peel moves")
            }
            if let version = receipt.shownVersion {
                Text("Version \(version)")
            }
            if sayingForAllUsers {
                Text("All users")
            }
        } figure: {
            if let figure = PackageSkeleton.figure(of: receipt, canUseHelper: helper.canAct) {
                Text(figure.text)
                    .rowFigure()
            }
        }
        .tag(receipt.id)
    }

    private var filteredReceipts: [PackageReceipt] {
        let receipts = packages.receipts ?? []
        guard !searchText.isEmpty else { return receipts }
        return receipts.filter { $0.matches(searchText) }
    }
}

/// How a receipt's row is laid out, for a receipt and for its skeleton alike.
private struct PackageRowLayout<Identifier: View, Details: View, Figure: View>: View {
    @ViewBuilder let identifier: Identifier
    @ViewBuilder let details: Details
    @ViewBuilder let figure: Figure

    var body: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                identifier
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 6) {
                    details
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            figure
        }
        .padding(.vertical, 2)
    }
}

/// Package Receipts while its first scan runs: the receipts that are all that is left, then the packages installed,
/// as many as last time, each with its figure where it had one.
private struct PackageSkeleton: View {
    var body: some View {
        let receiptsOnly = SkeletonShapes.part(0, of: .packages, fresh: Array(repeating: 0, count: 6))
        let installed = SkeletonShapes.part(1, of: .packages, fresh: Array(repeating: 1, count: 8))
        SkeletonList {
            if !receiptsOnly.isEmpty {
                Section {
                    SectionRows(data: receiptsOnly, opensTheList: true, row: row)
                } header: {
                    SectionHeaderLine {
                        heading("Receipt Only", PackageList.receiptOnlyNote)
                    } count: {
                        SkeletonText(String(inflecting: "^[\(receiptsOnly.count) package](inflect: true)"))
                            .font(.caption)
                    } actions: {
                        Button {} label: {
                            SkeletonText(String(localized: "Forget All"))
                                .minimumTarget()
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            Section {
                ForEach(installed, content: row)
                    .listRows()
            } header: {
                if !receiptsOnly.isEmpty {
                    SkeletonText(String(localized: "Installed Packages"))
                }
            }
        }
    }

    private func row(_ row: SkeletonRow) -> some View {
        PackageRowLayout {
            SkeletonText(SkeletonWords.identifier(row.index))
        } details: {
            if row.kind != 2 {
                SkeletonText(SkeletonWords.caption(row.index))
            }
        } figure: {
            if row.kind != 0 {
                SkeletonText(SkeletonWords.size(row.index))
                    .rowFigure()
            }
        }
    }

    /// What a receipt's row shows at its end: what forgetting or removing it would free, when that is anything.
    static func figure(of receipt: PackageReceipt, canUseHelper: Bool) -> SizeTotal? {
        guard !receipt.nothingLeftOnDisk, !receipt.holdsNothingToRemove else { return nil }
        return receipt.figure(canUseHelper: canUseHelper)
    }

    /// The page's shape: the receipts that are all that is left, then the packages installed, each whether its row
    /// has a figure: 0 for none, 1 for one, 2 for one with nothing under the identifier.
    static func shape(of receipts: [PackageReceipt], canUseHelper: Bool) -> [[Int]] {
        [
            receipts.filter(\.nothingLeftOnDisk).map { _ in 0 },
            receipts.filter { !$0.nothingLeftOnDisk }.map { receipt in
                guard figure(of: receipt, canUseHelper: canUseHelper) != nil else { return 0 }
                return receipt.name == nil && receipt.shownVersion == nil && receipt.installedApps.isEmpty ? 2 : 1
            },
        ]
    }
}
