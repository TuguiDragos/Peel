import AppKit
import PeelCore
import SwiftUI

/// What a chooser offers: an app, a command-line tool Homebrew installed, or a command in the tool folders.
enum OwnerChoice: Identifiable, Hashable {
    case app(InstalledApp)
    case tool(HomebrewPackage)
    case command(CommandLineTools.Command)

    enum ID: Hashable {
        case app(InstalledApp.ID)
        case tool(String)
        case command(URL)
    }

    var id: ID {
        switch self {
        case .app(let app): .app(app.id)
        case .tool(let tool): .tool(tool.name)
        case .command(let command): .command(command.url)
        }
    }

    var name: String {
        switch self {
        case .app(let app): app.name
        case .tool(let tool): tool.name
        case .command(let command): command.name
        }
    }

    /// How Orphaned Files keeps the choice.
    var owner: OrphanOwner {
        switch self {
        case .app(let app): app.bundleIdentifier.map(OrphanOwner.app) ?? .appWithNoIdentifier(at: app.url)
        case .tool(let tool): .formula(tool.name)
        case .command(let command): .command(command.name, at: command.url)
        }
    }

    /// Where the choice is: an app's or a command's folder, and Homebrew for a formula. It tells two choices of one
    /// name apart, as Finder's Open With menu tells two apps of one name apart by what differs between them.
    var place: String {
        switch self {
        case .app(let app): app.url.deletingLastPathComponent().abbreviatedPath
        case .tool: "Homebrew"
        case .command(let command): command.url.deletingLastPathComponent().abbreviatedPath
        }
    }

    /// The place of each of `choices` whose name another of them has too, by id.
    static func places(whereNamesRepeat choices: [OwnerChoice]) -> [ID: String] {
        let counts = Dictionary(choices.map { ($0.name, 1) }, uniquingKeysWith: +)
        let repeated = choices.filter { counts[$0.name, default: 0] > 1 }
        return Dictionary(repeated.map { ($0.id, $0.place) }, uniquingKeysWith: { first, _ in first })
    }
}

/// A short list of apps, and of command-line tools when any are offered, to choose one from, under a search field. A
/// menu of every app would run to the screen's edge, and macOS gives a menu no shorter limit, so this list shows a few
/// rows and scrolls past them.
struct AppChooser: View {
    private static let visibleRows = 8
    private static let rowHeight: CGFloat = 28
    private static let headingHeight: CGFloat = 22

    @Environment(AppLibrary.self) private var library
    private let apps: [InstalledApp]
    private let tools: [HomebrewPackage]
    private let commands: [CommandLineTools.Command]
    private let choose: (OwnerChoice) -> Void

    @State private var search = ""
    @State private var highlighted: OwnerChoice.ID?

    init(apps: [InstalledApp], choose: @escaping (InstalledApp) -> Void) {
        self.init(apps: apps, tools: [], commands: []) { choice in
            if case .app(let app) = choice { choose(app) }
        }
    }

    init(
        apps: [InstalledApp],
        tools: [HomebrewPackage],
        commands: [CommandLineTools.Command],
        choose: @escaping (OwnerChoice) -> Void
    ) {
        self.apps = apps
        self.tools = tools
        self.commands = commands
        self.choose = choose
    }

    private var offersTools: Bool { !tools.isEmpty || !commands.isEmpty }

    private var shownApps: [InstalledApp] {
        apps.filter { AppListFilter.matches($0, text: search, developer: library.developer(of: $0)) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Homebrew's formulae and the commands together, by name.
    private var shownTools: [OwnerChoice] {
        (tools.map(OwnerChoice.tool) + commands.map(OwnerChoice.command))
            .filter { search.isEmpty || SearchText.matches($0.name, search) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var shown: [OwnerChoice] {
        shownApps.map(OwnerChoice.app) + shownTools
    }

    /// What tells two offered choices of one name apart, judged among everything offered, so a row reads the same
    /// however the search narrows the list.
    private var places: [OwnerChoice.ID: String] {
        OwnerChoice.places(
            whereNamesRepeat: apps.map(OwnerChoice.app) + tools.map(OwnerChoice.tool)
                + commands.map(OwnerChoice.command)
        )
    }

    var body: some View {
        let apps = shownApps
        let tools = shownTools
        let shown = apps.map(OwnerChoice.app) + tools
        let places = self.places
        // The two kinds get a heading each only while both are offered.
        let headings = offersTools ? (apps.isEmpty ? 0 : 1) + (tools.isEmpty ? 0 : 1) : 0
        ScrollViewReader { proxy in
            VStack(spacing: 8) {
                SearchBox(text: $search, prompt: prompt) { step in
                    highlighted = ListHighlight.moved(from: highlighted, by: step, among: shown.map(\.id))
                    if let highlighted { proxy.scrollTo(highlighted) }
                    // The search field keeps the focus, so VoiceOver hears which row Return would choose.
                    if let chosen = shown.first(where: { $0.id == highlighted }) {
                        AccessibilityNotification.Announcement(chosen.name).post()
                    }
                } onReturn: {
                    if let choice = shown.first(where: { $0.id == highlighted }) { choose(choice) }
                }
                ScrollView {
                    LazyVStack(spacing: 0) {
                        if headings > 0, !apps.isEmpty { heading("Apps") }
                        ForEach(apps.map(OwnerChoice.app)) { row($0, place: places[$0.id]) }
                        if headings > 0, !tools.isEmpty { heading("Command-Line Tools") }
                        ForEach(tools) { row($0, place: places[$0.id]) }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(
                    height: CGFloat(min(max(shown.count, 1), Self.visibleRows)) * Self.rowHeight
                        + CGFloat(headings) * Self.headingHeight
                )
                .overlay {
                    if shown.isEmpty {
                        Text("No Results")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onChange(of: search) {
            highlighted = search.isEmpty ? nil : self.shown.first?.id
        }
    }

    private var prompt: String {
        offersTools ? String(localized: "Search Apps and Tools") : String(localized: "Search Applications")
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .frame(height: Self.headingHeight)
    }

    private func row(_ choice: OwnerChoice, place: String?) -> some View {
        ChooserRow(choice: choice, place: place, isHighlighted: highlighted == choice.id, height: Self.rowHeight) {
            choose(choice)
        } hover: {
            highlighted = choice.id
        }
    }
}

/// One choice of an `AppChooser`: its icon or symbol, and its name with the place that tells it apart. The row the
/// arrows or the pointer chose is drawn as macOS draws a chosen row, and VoiceOver hears it as selected.
struct ChooserRow: View {
    private static let onTheSelection = Color(nsColor: .alternateSelectedControlTextColor)

    let choice: OwnerChoice
    let place: String?
    let isHighlighted: Bool
    let height: CGFloat
    let choose: () -> Void
    let hover: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                switch choice {
                case .app(let app):
                    AppIcon(url: app.url)
                        .frame(width: 20, height: 20)
                case .tool, .command:
                    Image(systemName: "terminal")
                        .frame(width: 20, height: 20)
                }
                title
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .frame(height: height)
            .contentShape(.rect)
            .foregroundStyle(isHighlighted ? AnyShapeStyle(Self.onTheSelection) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain)
        .background(
            Color(nsColor: .selectedContentBackgroundColor).opacity(isHighlighted ? 1 : 0), in: .rect(cornerRadius: 6)
        )
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
        .onHover { if $0 { hover() } }
        .help(Text(verbatim: help))
    }

    /// The name and, in brackets after it and dimmer than the name, the place that tells it apart.
    private var title: Text {
        var title = AttributedString(choice.name)
        if let place {
            var suffix = AttributedString(" (\(place))")
            suffix.foregroundColor = isHighlighted ? Self.onTheSelection.opacity(0.8) : .secondary
            title.append(suffix)
        }
        return Text(title)
    }

    /// Where an app or a command is, or what a tool does, as Homebrew says it.
    private var help: String {
        switch choice {
        case .app(let app): app.url.abbreviatedPath
        case .tool(let tool): tool.summary ?? tool.name
        case .command(let command): command.url.abbreviatedPath
        }
    }
}

/// macOS's own search field, holding the focus so typing goes on filtering, while its arrow keys move through the list
/// under it and its Return chooses.
private struct SearchBox: NSViewRepresentable {
    @Binding var text: String
    let prompt: String
    let onMove: (Int) -> Void
    let onReturn: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> FocusedSearchField {
        let field = FocusedSearchField()
        field.placeholderString = prompt
        field.focusRingType = .none
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: FocusedSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != text { field.stringValue = text }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: SearchBox

        init(_ parent: SearchBox) {
            self.parent = parent
        }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { parent.text = field.stringValue }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.insertNewline(_:)): parent.onReturn()
            default: return false
            }
            return true
        }
    }
}

private final class FocusedSearchField: NSSearchField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Once the window is set up: focused before its first layout, the field draws its prompt under what is typed.
        DispatchQueue.main.async { [weak self] in
            self?.window?.makeFirstResponder(self)
        }
    }
}
