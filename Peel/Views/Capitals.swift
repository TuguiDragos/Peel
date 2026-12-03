import SwiftUI

/// Where a mark beside words goes: its middle on their capitals' middle, where macOS draws a symbol in text, or on
/// their lowercase letters' middle for a mark shorter than their capitals, which would float above the line there.
nonisolated struct WordsMiddle {
    let capitals: CGFloat
    let lowercaseLetters: CGFloat
    let scale: CGFloat

    init(of font: Font, in context: Font.Context, onPixelsOf scale: CGFloat) {
        let resolved = font.resolve(in: context).ctFont
        capitals = CTFontGetCapHeight(resolved)
        lowercaseLetters = CTFontGetXHeight(resolved)
        self.scale = scale
    }

    /// How far above the words' baseline a mark `height` tall has its top: whole pixels, since SwiftUI draws the words
    /// and the mark each from the pixel nearest its place, and only so does the mark keep one place on every row.
    func topOfAMark(_ height: CGFloat) -> CGFloat {
        onPixels(height / 2 + (height < capitals ? lowercaseLetters / 2 : capitals / 2))
    }

    func onPixels(_ length: CGFloat) -> CGFloat {
        length.onPixels(of: scale)
    }
}

extension CGFloat {
    nonisolated func onPixels(of scale: CGFloat) -> CGFloat {
        scale > 0 ? (self * scale).rounded() / scale : self
    }
}

/// What `middleOfCapitals(in:)` names: a `FlowLayout` keeps the other views of the words' line whole pixels from them.
nonisolated struct MiddleOfWords: LayoutValueKey {
    static let defaultValue: WordsMiddle? = nil
}

extension View {
    /// Puts the view's middle where `WordsMiddle` says, beside words in `font`, in a stack aligned on their baseline.
    func besideWords(in font: Font) -> some View {
        modifier(BesideWords(font: font))
    }

    /// Names the middle of the capitals of its first line in `font` as its `center`, which a `FlowLayout` lines up.
    func middleOfCapitals(in font: Font) -> some View {
        modifier(MiddleOfCapitals(font: font))
    }
}

private struct BesideWords: ViewModifier {
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.displayScale) private var displayScale
    let font: Font

    func body(content: Content) -> some View {
        let middle = WordsMiddle(of: font, in: fontContext, onPixelsOf: displayScale)
        content
            .alignmentGuide(.firstTextBaseline) { middle.topOfAMark($0.height) }
            .alignmentGuide(.lastTextBaseline) { middle.topOfAMark($0.height) }
    }
}

private struct MiddleOfCapitals: ViewModifier {
    @Environment(\.fontResolutionContext) private var fontContext
    @Environment(\.displayScale) private var displayScale
    let font: Font

    func body(content: Content) -> some View {
        let middle = WordsMiddle(of: font, in: fontContext, onPixelsOf: displayScale)
        content
            .alignmentGuide(VerticalAlignment.center) { $0[.firstTextBaseline] - middle.capitals / 2 }
            .layoutValue(key: MiddleOfWords.self, value: middle)
    }
}
