import SwiftUI

extension View {
    func centeredOnALine(of font: Font? = nil) -> some View {
        modifier(CenteredOnALine(font: font))
    }
}

private struct CenteredOnALine: ViewModifier {
    let font: Font?

    func body(content: Content) -> some View {
        ZStack {
            line
                .hidden()
                .frame(width: 0)
                .accessibilityHidden(true)
            content
                .alignmentGuide(.firstTextBaseline) { $0.height }
                .alignmentGuide(.lastTextBaseline) { _ in 0 }
        }
    }

    @ViewBuilder
    private var line: some View {
        let line = Text(verbatim: " ").checkboxTitleLine()
        if let font {
            line.font(font)
        } else {
            line
        }
    }
}
