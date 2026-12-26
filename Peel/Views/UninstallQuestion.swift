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
    /// An alert with notes is at least this wide: macOS draws a narrower one, once it is tall, 520 points wide with the
    /// notes in a strip at its side.
    static let narrowestWithNotes: CGFloat = 340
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
    static func leftEmpty(_ folders: [URL]) -> LocalizedStringResource? {
        switch folders.count {
        case 0: nil
        case 1: "\(folders[0].abbreviatedPath) goes too, since nothing else is in it."
        default:
            "\(RemovalFailureAlert.listedFolders(folders.map(\.abbreviatedPath))) go too, since nothing else is in them."
        }
    }

    /// What the person should know before one app moves, or only its files when `app` is nil.
    static func notes(
        about app: InstalledApp?, uninstaller: UninstallsItself.Uninstaller?, commands: [CommandToRun], leftEmpty: [URL]
    ) -> [Text] {
        var notes: [Text] = []
        if let app, let uninstaller { notes.append(uninstaller.warning(of: app.name)) }
        if let app, let root = TrustedRoot.of(app) {
            notes.append(Text("\(app.name)’s root certificate stays trusted on this Mac after the app goes."))
            notes.append(root.step(in: app.name))
        }
        return notes + [pointing(to: commands), self.leftEmpty(leftEmpty)].compactMap(\.self).map { Text($0) }
    }

    /// Where the commands are, since the page gives each with its sentence. The warning about an app that uninstalls
    /// itself gives the command of its uninstaller already.
    static func pointing(to commands: [CommandToRun]) -> LocalizedStringResource? {
        let commands = commands.filter { !$0.isInsteadOfTheMove }
        return switch (commands.contains { !$0.isForAfterwards }, commands.contains(where: \.isForAfterwards)) {
        case (true, true): "This page says what to run in Terminal before it goes, and afterwards."
        case (true, false): "This page says what to run in Terminal before it goes."
        case (false, true): "This page says what to run in Terminal afterwards."
        case (false, false): nil
        }
    }

    /// What the person should know before several apps move, each fact on a line. The page gives each app its steps, so
    /// one line counts the apps that have any.
    struct SeveralApps {
        var staying: [String] = []
        var filesWithoutTheirApp = 0
        var uninstallingThemselves: [String] = []
        var leavingARootCertificate: [String] = []
        var commands: [CommandToRun] = []
        var leftEmpty: [URL] = []

        var lines: [LocalizedStringResource] {
            var lines: [LocalizedStringResource] = []
            func add(_ names: [String], _ line: (String) -> LocalizedStringResource) {
                guard !names.isEmpty else { return }
                lines.append(line(RemovalFailureAlert.listed(names, atMost: names.count > 2 ? 1 : 2)))
            }
            add(staying) { "Apps that stay: \($0)" }
            if filesWithoutTheirApp > 0 {
                lines.append("Files that go without their app: \(filesWithoutTheirApp)")
            }
            if !leftEmpty.isEmpty { lines.append("Empty folders that go too: \(leftEmpty.count)") }
            add(uninstallingThemselves) { "Apps whose own uninstaller then runs, which History cannot undo: \($0)" }
            let withSteps = Set(leavingARootCertificate + commands.map(\.app))
            if !withSteps.isEmpty {
                lines.append("Apps with steps for you before or after they go, listed on this page: \(withSteps.count)")
            }
            return lines
        }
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
        let details = UninstallQuestionDetails(privacy: content.privacy, dock: content.dock, notes: content.notes)
        let accessory = NSHostingView(rootView: details.frame(width: width, alignment: .leading))
        accessory.frame.size = accessory.fittingSize
        let alert = NSAlert()
        alert.messageText = content.words.title
        alert.informativeText = content.words.message
        if let icon = content.icon { alert.icon = icon }
        alert.addButton(withTitle: String(localized: "Move to Trash"))
        alert.addCancelButton(withTitle: String(localized: "Cancel"))
        alert.accessoryView = accessory
        return alert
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

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(notes.indices, id: \.self) { index in
                        notes[index]
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, UninstallQuestion.wordsInset)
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
