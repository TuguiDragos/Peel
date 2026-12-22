import AppKit
import SwiftUI

/// The page of what is chosen beside it, built once the chosen row has lit up, so a click is answered at once however
/// long the page takes. Of several choices made before then, only the page of the last one is built.
struct PageOfChoice<Choice: Hashable, Page: View>: View {
    private let choice: () -> Choice
    /// The choice whose page shows.
    @State private var shown: Choice
    @State private var pages: Pages<Choice, Page>

    init(_ choice: @autoclosure @escaping () -> Choice, @ViewBuilder page: @escaping (Choice) -> Page) {
        self.choice = choice
        _shown = State(initialValue: choice())
        _pages = State(initialValue: Pages(page: page))
    }

    var body: some View {
        let chosen = choice()
        ShownPage(choice: shown, pages: pages)
            .onAppear {
                pages.standing.isLeft = { [choice, shown = _shown] in choice() != shown.wrappedValue }
            }
            .task(id: chosen) {
                guard chosen != shown else { return }
                await MainLoopPass.ends()
                guard !Task.isCancelled else { return }
                shown = chosen
            }
    }
}

/// Kept as one object, so the page about to be left is equal to what it was and is not built again first. A page
/// follows the models it reads, never a value `page` captured.
private final class Pages<Choice, Page: View> {
    let page: (Choice) -> Page
    let standing = PageStanding()

    init(page: @escaping (Choice) -> Page) {
        self.page = page
    }
}

private struct ShownPage<Choice: Hashable, Page: View>: View {
    let choice: Choice
    let pages: Pages<Choice, Page>

    var body: some View {
        pages.page(choice)
            .environment(\.pageStanding, pages.standing)
    }
}

/// Tells what a page offers whether its row is still the chosen one. The page stays on screen while the next is built,
/// and a key pressed meanwhile would act on the row before.
final class PageStanding {
    /// Asked when a command runs: keys pressed close together arrive before SwiftUI draws anything between them.
    fileprivate(set) var isLeft: () -> Bool = { false }
}

extension EnvironmentValues {
    @Entry var pageStanding: PageStanding?
}

extension MenuCommand {
    /// The command as a page offers it. Once another row is chosen it only sounds, as macOS does for the key of a
    /// command that is off.
    func from(_ page: PageStanding?) -> MenuCommand {
        MenuCommand(title: title, isEnabled: isEnabled) { [perform] in
            if page?.isLeft() == true { NSSound.beep() } else { perform() }
        }
    }
}

extension SelectCommands {
    func from(_ page: PageStanding?) -> SelectCommands {
        SelectCommands(part: part?.from(page), all: all.from(page), none: none.from(page))
    }
}
