import PeelCore
import SwiftUI

/// The dialog that asks before forgetting a package receipt, used on the package's page and on the page of
/// the app it installed. The receipt goes to the Trash and is recorded in History, like any other removal.
struct ForgetReceiptDialog: ViewModifier {
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(RemovalOutcome.self) private var outcome
    @Binding var receipt: PackageReceipt?
    /// Forgets the receipt, records it with the closure it is given, then scans the receipts again, keeping its page
    /// busy until all three are done. History is written first, because a scan can take a while and History is how
    /// the user puts the receipt back.
    let forget: (PackageReceipt, _ record: (TrashResult) async -> Void) async -> TrashResult

    func body(content: Content) -> some View {
        content
            .confirmationDialog(Text("Forget the receipt of \(receipt?.identifier ?? "")?"), isPresented: isAsking, presenting: receipt) { receipt in
                Button("Forget Receipt") {
                    Task {
                        let result = await history.moving(tool: .packages, source: receipt.identifier) {
                            await forget(receipt) { result in
                                var sizes: [URL: Int64] = [:]
                                for item in result.trashed {
                                    sizes[item.originalURL] = await FileSize.reclaimableSize(of: item.trashedURL)
                                }
                                await history.record(result, tool: .packages, source: receipt.identifier, sizes: sizes)
                            }
                        }
                        outcome.report(result)
                    }
                }
                if Self.returnKeepsTheReceipt(receipt) {
                    Button("Cancel", role: .cancel) {}
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button("Cancel", role: .cancel) {}
                }
            } message: { receipt in
                let cask = homebrew.packages?.first { $0.installs(package: receipt.identifier) }
                Text(verbatim: Self.message(for: receipt, installedBy: cask?.name))
            }
    }

    /// While anything the receipt lists may still be here, Return keeps the receipt: it is the only list of that.
    static func returnKeepsTheReceipt(_ receipt: PackageReceipt) -> Bool {
        !receipt.nothingLeftOnDisk
    }

    /// The message, and while anything of a package a cask installed may be left, that Homebrew needs the receipt.
    static func message(for receipt: PackageReceipt, installedBy cask: String?) -> String {
        let said = String(localized: message(for: receipt))
        guard let cask, !receipt.nothingLeftOnDisk else { return said }
        let needsIt = String(localized: "Homebrew installed it with the cask \(cask), and without the receipt, Homebrew can no longer uninstall what the package installed.")
        return [said, needsIt].joinedAsSentences()
    }

    static func message(for receipt: PackageReceipt) -> LocalizedStringResource {
        receipt.nothingLeftOnDisk
            ? nothingLeft
            : "The receipt goes to the Trash. What the package installed stays and keeps working, but macOS and Peel no longer know it came from this package, so Package Receipts cannot list it anymore."
    }

    static let nothingLeft: LocalizedStringResource = "The receipt goes to the Trash, so macOS no longer counts the package as installed. Nothing on it is left on this Mac, and History can put the receipt back."

    private var isAsking: Binding<Bool> {
        Binding(
            get: { receipt != nil },
            set: { if !$0 { receipt = nil } }
        )
    }
}

extension View {
    func forgetReceiptDialog(
        for receipt: Binding<PackageReceipt?>,
        forget: @escaping (PackageReceipt, _ record: (TrashResult) async -> Void) async -> TrashResult
    ) -> some View {
        modifier(ForgetReceiptDialog(receipt: receipt, forget: forget))
    }
}

/// What Forget All asks about: the receipts it forgets now, and how many wait for the helper.
struct ForgetAll {
    let receipts: [PackageReceipt]
    let waitingForTheHelper: Int
}

/// The question before forgetting every receipt of the Receipt Only section at once, recorded as one removal.
struct ForgetReceiptsDialog: ViewModifier {
    @Environment(PackageLibrary.self) private var packages
    @Environment(RemovalHistoryStore.self) private var history
    @Environment(RemovalOutcome.self) private var outcome
    @Binding var request: ForgetAll?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(title, isPresented: isAsking, presenting: request) { request in
                Button("Forget All") { forget(request.receipts) }
                Button("Cancel", role: .cancel) {}
            } message: { request in
                Text(verbatim: Self.message(for: request))
            }
    }

    static func message(for request: ForgetAll) -> String {
        let names = RemovalFailureAlert.firstItems(PackageReceipt.names(of: request.receipts)).joined(separator: "\n")
        let message = request.receipts.count == 1
            ? String(localized: ForgetReceiptDialog.nothingLeft) + "\n\n" + names
            : String(localized: "Their receipts go to the Trash, so macOS no longer counts these packages as installed. Nothing on these receipts is left on this Mac, and History can put them back.\n\n\(names)")
        return switch request.waitingForTheHelper {
        case 0: message
        case 1:
            message + "\n\n"
                + String(localized: "The receipt of a package installed for every account stays until the Peel helper can move it.")
        default:
            message + "\n\n"
                + String(localized: "The receipts of packages installed for every account stay until the Peel helper can move them.")
        }
    }

    private var title: Text {
        Text(verbatim: String(inflecting: "Forget ^[\(request?.receipts.count ?? 0) receipt](inflect: true)?"))
    }

    private var isAsking: Binding<Bool> {
        Binding(get: { request != nil }, set: { if !$0 { request = nil } })
    }

    private func forget(_ receipts: [PackageReceipt]) {
        Task {
            let named = PackageLibrary.source(of: receipts)
            let result = await history.moving(tool: .packages, source: named.source, sourceKey: named.key) {
                await packages.forget(receipts) { result in
                    var sizes: [URL: Int64] = [:]
                    for item in result.trashed {
                        sizes[item.originalURL] = await FileSize.reclaimableSize(of: item.trashedURL)
                    }
                    await history.record(
                        result, tool: .packages, source: named.source, sourceKey: named.key, sizes: sizes
                    )
                }
            }
            outcome.report(result)
        }
    }
}

extension View {
    func forgetReceiptsDialog(for request: Binding<ForgetAll?>) -> some View {
        modifier(ForgetReceiptsDialog(request: request))
    }
}
