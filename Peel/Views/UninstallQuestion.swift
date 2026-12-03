import PeelCore
import SwiftUI

/// The question before an uninstall: macOS's alert as a sheet of the page's window, with the options that act with
/// the move.
enum UninstallQuestion {
    struct Words: Equatable {
        let title: String
        let message: String
    }

    /// What the alert holds. An option is nil when it has nothing to act on.
    struct Content {
        let words: Words
        var icon: NSImage?
        var privacy: Binding<Bool>?
        var dock: Binding<Bool>?
        var notes: [Text] = []
    }

    /// The alert's own width, less its margins of 16 points.
    static let narrowest: CGFloat = 228
    static let widest: CGFloat = 600

    /// One app goes: its name and size, then how many of its files go with it.
    static func words(app: String, files: Int, total: SizeTotal) -> Words {
        Words(
            title: String.movingToTrash(app, total),
            message: files > 0 ? String(localized: "Its \(files) files go with it.") : ""
        )
    }

    /// No app goes, only files: counted as every other page counts them.
    static func words(items: Int, total: SizeTotal) -> Words {
        Words(title: String.movingToTrash(items, total), message: "")
    }

    /// Several apps go: how many and the size, then their names and files.
    static func words(apps: [String], files: Int, total: SizeTotal) -> Words {
        let names = RemovalFailureAlert.listed(apps)
        return Words(
            title: String.movingToTrash(apps: apps.count, total),
            message: files > 0 ? String(localized: "\(names) go with their \(files) files.") : names
        )
    }

    /// So wide that the title, laid out 8 points narrower than this view, and each option stay on one line.
    static func accessoryWidth(title: String, options: [String]) -> CGFloat {
        let bold = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let regular = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        // The title field's padding.
        let titleWidth = (title as NSString).size(withAttributes: [.font: bold]).width + 8 + 6
        // The checkbox and its gap.
        let optionWidth = options.map { ($0 as NSString).size(withAttributes: [.font: regular]).width + 24 }.max() ?? 0
        return min(max(narrowest, titleWidth.rounded(.up), optionWidth.rounded(.up)), widest)
    }
}

extension View {
    /// Asks before an uninstall while `question` asks, and closes when the question closes under it or the page goes.
    func uninstallQuestion(
        _ question: RemovalQuestion,
        content: @escaping () -> UninstallQuestion.Content,
        move: @escaping (RemovalRequest) -> Void
    ) -> some View {
        modifier(UninstallQuestionAlert(question: question, content: content, move: move))
    }
}

private struct UninstallQuestionAlert: ViewModifier {
    let question: RemovalQuestion
    let content: () -> UninstallQuestion.Content
    let move: (RemovalRequest) -> Void
    @State private var shown: NSAlert?
    /// The page's window, so the alert is its sheet even while Peel is behind another app.
    @State private var page = PageWindow()

    func body(content view: Content) -> some View {
        view
            .background(PageWindow.Reader(page: page))
            .onChange(of: question.isAsking) { _, isAsking in
                if isAsking { ask() } else { close() }
            }
            // The question goes with its page, as a dialog of the page would.
            .onDisappear {
                close()
                question.isAsking = false
            }
    }

    /// Ends the alert, which then answers nothing.
    private func close() {
        guard let shown else { return }
        self.shown = nil
        shown.window.sheetParent?.endSheet(shown.window, returnCode: .cancel)
    }

    private func ask() {
        let made = content()
        let alert = NSAlert()
        alert.messageText = made.words.title
        alert.informativeText = made.words.message
        if let icon = made.icon { alert.icon = icon }
        alert.addButton(withTitle: String(localized: "Move to Trash"))
        alert.addCancelButton(withTitle: String(localized: "Cancel"))
        var options: [String] = []
        if made.privacy != nil { options.append(String(localized: "Reset privacy permissions")) }
        if made.dock != nil { options.append(String(localized: "Remove from the Dock")) }
        let width = UninstallQuestion.accessoryWidth(title: made.words.title, options: options)
        let details = NSHostingView(
            rootView: UninstallQuestionDetails(privacy: made.privacy, dock: made.dock, notes: made.notes)
                .frame(width: width, alignment: .leading)
        )
        details.frame.size = details.fittingSize
        alert.accessoryView = details
        shown = alert
        Task {
            let answer = if let window = page.window ?? NSApp.keyWindow {
                await alert.beginSheetModal(for: window)
            } else {
                alert.runModal()
            }
            // The question closed under it.
            guard shown === alert else { return }
            shown = nil
            if answer == .alertFirstButtonReturn, let request = question.start() {
                question.isAsking = false
                move(request)
            } else {
                question.isAsking = false
            }
        }
    }
}

extension NSAlert {
    /// Adds the button that cancels, which answers Escape whatever a language calls it: AppKit gives Escape only to
    /// a button titled with its own word for Cancel.
    @discardableResult
    func addCancelButton(withTitle title: String) -> NSButton {
        let button = addButton(withTitle: title)
        button.keyEquivalent = "\u{1b}"
        return button
    }
}

/// The notes, then the options, right above the buttons.
private struct UninstallQuestionDetails: View {
    let privacy: Binding<Bool>?
    let dock: Binding<Bool>?
    let notes: [Text]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(notes.indices, id: \.self) { index in
                notes[index]
                    .fixedSize(horizontal: false, vertical: true)
            }
            if privacy != nil || dock != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let privacy {
                        Toggle("Reset privacy permissions", isOn: privacy)
                    }
                    if let dock {
                        Toggle("Remove from the Dock", isOn: dock)
                    }
                }
                .toggleStyle(.checkbox)
                .lineLimit(1)
            }
        }
    }
}

/// The window a page stands in, kept where SwiftUI does not watch it, so finding it redraws nothing.
private final class PageWindow {
    weak var window: NSWindow?

    struct Reader: NSViewRepresentable {
        let page: PageWindow

        func makeNSView(context: Context) -> Marker {
            Marker(page: page)
        }

        func updateNSView(_ marker: Marker, context: Context) {}

        final class Marker: NSView {
            let page: PageWindow

            init(page: PageWindow) {
                self.page = page
                super.init(frame: .zero)
            }

            required init?(coder: NSCoder) { nil }

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                page.window = window
            }
        }
    }
}
