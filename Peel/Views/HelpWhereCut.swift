import SwiftUI

extension View {
    /// Shows `words` in a tooltip only where this line of text is cut short, as a table of macOS does. A tooltip on a
    /// view around it, even one with no words, hides this one.
    func helpWhereCut(_ words: Text) -> some View {
        ViewThatFits(in: .horizontal) {
            self
            help(words)
        }
    }
}
