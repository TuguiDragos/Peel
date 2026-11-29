import PeelCore
import SwiftUI

struct ThemeBook: View {
    @Environment(TerminalLibrary.self) private var terminal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var book = ThemeBookModel()

    private let themes = TerminalThemeCatalog.all
    private static let aspect = 0.625

    var body: some View {
        let start = terminal.themeInUse.flatMap { themes.firstIndex(of: $0) } ?? 0
        GeometryReader { proxy in
            let page = Self.page(in: proxy.size)
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                ThemeBookStage(book: book, themes: themes, page: page, start: start, reduceMotion: reduceMotion)
                    .frame(height: page * Self.aspect)
                ThemeBookTitle(book: book, themes: themes, start: start)
                    .padding(.top, 34)
                Spacer(minLength: 24)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .edgeBar(.bottom) {
            ThemeBookActions(book: book, themes: themes, start: start)
        }
    }

    static func page(in size: CGSize) -> Double {
        let byWidth = (size.width / 2 - 28) / 1.06
        let byHeight = (size.height - 120) / aspect
        return max(280, min(560, min(byWidth, byHeight)))
    }
}

private struct ThemeBookStage: View {
    @Environment(TerminalLibrary.self) private var terminal
    let book: ThemeBookModel
    let themes: [TerminalTheme]
    let page: Double
    let start: Int
    let reduceMotion: Bool

    var body: some View {
        let theme = themes[book.shown ?? start]
        ThemeBookCards(model: book, themes: themes, page: page, start: start, reduceMotion: reduceMotion)
            .accessibilityElement()
            .accessibilityLabel(Text("Themes"))
            .accessibilityValue(Text(verbatim: theme.name))
            .accessibilityAddTraits(terminal.themeInUse == theme ? .isSelected : [])
            .accessibilityAdjustableAction { direction in
                book.step(direction == .increment ? 1 : -1)
            }
    }
}

private struct ThemeBookTitle: View {
    let book: ThemeBookModel
    let themes: [TerminalTheme]
    let start: Int

    var body: some View {
        let shown = book.shown ?? start
        HStack(spacing: 22) {
            Button {
                book.step(-1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.title3.weight(.medium))
                    .minimumTarget()
            }
            .buttonStyle(.borderless)
            .disabled(shown == 0)
            .help(Text("Previous Theme"))
            .accessibilityLabel(Text("Previous Theme"))
            Text(verbatim: themes[shown].name)
                .font(.title2.weight(.semibold))
                .lineLimit(1)
                .frame(minWidth: 280)
            Button {
                book.step(1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.title3.weight(.medium))
                    .minimumTarget()
            }
            .buttonStyle(.borderless)
            .disabled(shown == themes.count - 1)
            .help(Text("Next Theme"))
            .accessibilityLabel(Text("Next Theme"))
        }
    }
}

private struct ThemeBookActions: View {
    @Environment(TerminalLibrary.self) private var terminal
    let book: ThemeBookModel
    let themes: [TerminalTheme]
    let start: Int

    var body: some View {
        let theme = themes[book.shown ?? start]
        let isInUse = terminal.themeInUse == theme
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if isInUse, terminal.opensWith == nil {
                    Label("In Use", systemImage: "checkmark.circle.fill")
                        .labelStyle(.inline)
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 4)
                } else {
                    Button("Use This Theme") {
                        terminal.perform(.use(theme))
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(terminal.isManaged)
                }
                if isInUse {
                    Button(terminal.isTerminalOpen ? "Open a New Window" : "Open Terminal") {
                        terminal.openTerminal()
                    }
                    .buttonStyle(.glass)
                    if terminal.canPutBack {
                        Button("Put Back") {
                            terminal.perform(.putBack)
                        }
                        .buttonStyle(.glass)
                        .disabled(terminal.isManaged)
                        .transition(.opacity)
                    }
                }
            }
            .motion(.step, .movement, value: terminal.canPutBack)
            sentence(isInUse: isInUse)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: 680)
            if terminal.isManaged {
                StatusLabel(title: Text("Locked by a profile"), systemImage: "lock", tint: .accentColor)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if terminal.wasRefused {
                StatusLabel(title: Text("macOS refused the change"), tint: .accentColor)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if terminal.areProfilesUnreadable {
                NotedStatus(
                    title: Text(TerminalPage.profilesUnreadable), note: Text(TerminalPage.profilesUnreadableNote),
                    tint: .accentColor
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .disabled(terminal.isQuittingTerminal)
    }

    private func sentence(isInUse: Bool) -> Text {
        if isInUse, let startup = terminal.opensWith {
            return Text("Every new window uses this theme, while Terminal opens with \(startup). Use it again to open with it too.")
        }
        if isInUse {
            return Text("Terminal opens with this theme, and every new window uses it.")
        }
        if let current = terminal.themeInUse?.name ?? terminal.profileInUse {
            return Text("New Terminal windows use \(current).")
        }
        return Text(verbatim: "")
    }
}
