import SwiftUI

extension View {
    /// Keeps a detail page's name on one line: it first shrinks a little to fit its width, never its height, then is
    /// cut in the middle. Otherwise a name that is one long word, such as an identifier or a file name, breaks in two.
    func titleLine() -> some View {
        lineLimit(1)
            .minimumScaleFactor(0.7)
            .truncationMode(.middle)
            .fixedSize(horizontal: false, vertical: true)
    }
}
