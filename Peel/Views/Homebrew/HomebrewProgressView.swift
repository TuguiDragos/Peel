import SwiftUI

/// What Homebrew writes while it upgrades, shown as it comes, with a way to stop it. An upgrade has no time limit,
/// since Homebrew builds some packages on this Mac, so the person decides when it has run long enough.
struct HomebrewProgressView: View {
    @Environment(HomebrewLibrary.self) private var homebrew
    @Environment(\.titleBarHeight) private var barHeight
    @State private var isConfirmingStop = false

    static let stopNote: LocalizedStringResource = "A package being installed may be left half installed and need installing again. An app may stay in a Homebrew folder until you reinstall its cask."

    var body: some View {
        Group {
            if #available(macOS 27, *) {
                output
                    // The words stand in a bar of the page as tall as the title bar: macOS 27 blurs what passes under
                    // a bar of the page, and nothing under words in the title bar itself.
                    .edgeBar(.top, spacing: 0) {
                        whatRuns
                            .frame(maxWidth: .infinity)
                            .frame(height: barHeight)
                    }
                    .ignoresSafeArea(.container, edges: .top)
                    .toolbar {
                        ToolbarSpacer(.flexible, placement: .primaryAction)
                        ToolbarItem(placement: .primaryAction) { stop }
                    }
            } else {
                output
                    // What runs and its Stop sit in this column's section of the title bar. With the output reaching
                    // up to the title bar, macOS draws no line under it, as on every other page.
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) { whatRuns }
                            .sharedBackgroundVisibility(.hidden)
                        ToolbarSpacer(.flexible, placement: .primaryAction)
                        ToolbarItem(placement: .primaryAction) { stop }
                    }
            }
        }
        .confirmationDialog("Stop Homebrew?", isPresented: $isConfirmingStop) {
            Button("Stop", role: .destructive) { homebrew.stopUpgrade() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.stopNote)
        }
    }

    private var output: some View {
        GeometryReader { page in
            ScrollView {
                Text(verbatim: homebrew.progress ?? "")
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(20)
                    // At least as tall as the page, so short output starts at its top, as in Terminal. A scroll anchor
                    // for that would keep macOS 27 from following the end of output that comes in a burst.
                    .frame(maxWidth: .infinity, minHeight: page.size.height, alignment: .topLeading)
            }
            .defaultScrollAnchor(.bottom)
        }
    }

    private var whatRuns: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
            Text("Running Homebrew…")
                .font(.headline)
        }
    }

    private var stop: some View {
        Button("Stop", systemImage: "stop.fill") { isConfirmingStop = true }
            .disabled(homebrew.isStopping)
    }
}
