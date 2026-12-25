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
    /// As narrow as the alert may be with notes in it. macOS draws a tall alert that is narrower 520 points wide, with
    /// the notes in a strip at its side.
    static let narrowestWithNotes: CGFloat = 340
    /// The alert is never taller, so its buttons are in reach on the smallest screen a Mac shows, 633 points high.
    static let tallest: CGFloat = 600
    /// About how much of a line the message's last line may be for the alert to widen and take it up.
    private static let shortLastLine: CGFloat = 0.5
    /// What a text field of the alert needs beyond its words: it is laid out 8 points narrower than the accessory
    /// view and its words 4 narrower than it, and 2 are to spare.
    private static let fieldPadding: CGFloat = 14
    /// How far in from the accessory view's edges the alert lays out its text fields, where macOS puts the checkbox of
    /// its own alerts and where the options go, so their boxes start where the message's words do.
    static let fieldInset: CGFloat = 4
    /// Where the words of a field start, which is where the notes' words start.
    static let wordsInset: CGFloat = fieldInset + 2
    /// The Dock option's help: taking an icon out restarts the Dock, as Tweaks says of the settings that do.
    static let dockRestart: LocalizedStringResource = "The Dock restarts, which brings minimized windows back onto the screen."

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

    /// The folders of an app or its maker that the move leaves empty and takes too.
    static func leftEmpty(_ folders: [URL]) -> String? {
        switch folders.count {
        case 0: nil
        case 1: String(localized: "\(folders[0].abbreviatedPath) goes too, since nothing else is in it.")
        default:
            String(localized: "\(RemovalFailureAlert.listedFolders(folders.map(\.abbreviatedPath))) go too, since nothing else is in them.")
        }
    }

    /// Which of several apps have `commands` to run, since the page gives each command with its sentence.
    static func naming(_ commands: [CommandToRun]) -> [String] {
        guard !commands.isEmpty else { return [] }
        func apps(afterwards: Bool) -> String? {
            let apps = commands.filter { $0.isForAfterwards == afterwards }.map(\.app)
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            return apps.isEmpty ? nil : RemovalFailureAlert.listed(apps)
        }
        return [
            apps(afterwards: false).map { String(localized: "Apps with a command to run first: \($0)") },
            apps(afterwards: true).map { String(localized: "Apps with a command to run afterwards: \($0)") },
            String(localized: "The commands are on this page, under Commands to Run."),
        ].compactMap(\.self)
    }

    /// So wide that the title and each option stay on one line, then wider by as little as takes a short last line of
    /// the message up into the lines above it, which leaves no word alone there.
    static func accessoryWidth(title: String, message: String, options: [String]) -> CGFloat {
        let bold = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let regular = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let titleWidth = (title as NSString).size(withAttributes: [.font: bold]).width + fieldPadding
        // The checkbox, its gap, and the inset the options stand at.
        let optionWidth = options.map {
            ($0 as NSString).size(withAttributes: [.font: regular]).width + 24 + fieldInset
        }.max() ?? 0
        let unwidened = min(max(narrowest, titleWidth.rounded(.up), optionWidth.rounded(.up)), widest)

        func height(at width: CGFloat) -> CGFloat {
            let room = NSSize(width: width - fieldPadding, height: .greatestFiniteMagnitude)
            return (message as NSString)
                .boundingRect(with: room, options: .usesLineFragmentOrigin, attributes: [.font: regular]).height
        }
        let oneLine = height(at: .greatestFiniteMagnitude)
        let lines = oneLine > 0 ? (height(at: unwidened) / oneLine).rounded() : 1
        guard lines > 1 else { return unwidened }
        // The lines above the last share the room a short last line needs.
        let room = (unwidened - fieldPadding) * shortLastLine / (lines - 1)
        var narrow = unwidened
        var wide = min((unwidened + room).rounded(.down), widest)
        let lower = height(at: wide)
        guard lower < height(at: narrow) else { return unwidened }
        while wide - narrow > 1 {
            let middle = ((narrow + wide) / 2).rounded(.down)
            if height(at: middle) > lower { narrow = middle } else { wide = middle }
        }
        return wide
    }

    /// The alert that asks, with its notes and options above its buttons.
    static func alert(_ content: Content) -> NSAlert {
        var options: [String] = []
        if content.privacy != nil { options.append(String(localized: "Reset privacy permissions")) }
        if content.dock != nil { options.append(String(localized: "Remove from the Dock")) }
        let fitted = accessoryWidth(title: content.words.title, message: content.words.message, options: options)
        let width = content.notes.isEmpty ? fitted : max(fitted, narrowestWithNotes)
        var details = UninstallQuestionDetails(privacy: content.privacy, dock: content.dock, notes: content.notes)
        let whole = view(of: details, width: width)
        guard !content.notes.isEmpty else { return alert(content, holding: whole) }
        // Another alert is measured, since one that was laid out goes on drawing what it held then.
        let empty = alert(content, holding: NSView(frame: NSRect(x: 0, y: 0, width: width, height: 1)))
        empty.layout()
        let room = tallest - empty.window.frame.height
        guard whole.frame.height > room else { return alert(content, holding: whole) }
        details.scrollsItsNotes = true
        return alert(content, holding: view(of: details, width: width, height: room))
    }

    private static func alert(_ content: Content, holding accessory: NSView) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = content.words.title
        alert.informativeText = content.words.message
        if let icon = content.icon { alert.icon = icon }
        alert.addButton(withTitle: String(localized: "Move to Trash"))
        alert.addCancelButton(withTitle: String(localized: "Cancel"))
        alert.accessoryView = accessory
        return alert
    }

    private static func view(
        of details: UninstallQuestionDetails, width: CGFloat, height: CGFloat? = nil
    ) -> NSView {
        let view = NSHostingView(rootView: details.frame(width: width, height: height, alignment: .leading))
        view.frame.size = view.fittingSize
        return view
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
            .onAppear { question.isOnScreen = true }
            // The question goes with its page, as a dialog of the page would.
            .onDisappear {
                close()
                question.isAsking = false
                question.isOnScreen = false
            }
    }

    /// Ends the alert, which then answers nothing.
    private func close() {
        guard let shown else { return }
        self.shown = nil
        shown.window.sheetParent?.endSheet(shown.window, returnCode: .cancel)
    }

    private func ask() {
        let alert = UninstallQuestion.alert(content())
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
    var scrollsItsNotes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if scrollsItsNotes {
                ScrollView { allNotes }
                    .scrollIndicatorsFlash(onAppear: true)
            } else if !notes.isEmpty {
                allNotes
            }
            if privacy != nil || dock != nil {
                VStack(alignment: .leading, spacing: 8) {
                    if let privacy {
                        Toggle("Reset privacy permissions", isOn: privacy)
                    }
                    if let dock {
                        Toggle("Remove from the Dock", isOn: dock)
                            .help(Text(UninstallQuestion.dockRestart))
                    }
                }
                .toggleStyle(.checkbox)
                .lineLimit(1)
                .padding(.leading, UninstallQuestion.fieldInset)
            }
        }
    }

    private var allNotes: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(notes.indices, id: \.self) { index in
                notes[index]
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, UninstallQuestion.wordsInset)
        .frame(maxWidth: .infinity, alignment: .leading)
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
