import AppKit
@testable import Peel
import SwiftUI
import Testing

/// Each mark beside words drawn sixteen times, a sixteenth of a pixel lower each time at two pixels to a point: it
/// keeps its place beside the words only while as many pixels stay between them wherever they fall.
@MainActor
struct MarksKeepTheirPixelTests {
    enum Capsule: CaseIterable, Sendable {
        case state, badge, count
    }

    private enum Mark {
        case grayAfterTheWords
        case capsuleAfterTheWords
        case colored
    }

    @Test(arguments: [Font.caption, .subheadline.weight(.semibold), .body, .title.bold()])
    func aNotesCircleKeepsItsPixelBesideItsWords(font: Font) throws {
        let gaps = try Self.gaps(of: .grayAfterTheWords) { offset in
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: "Hxe").font(font)
                InfoNote(name: "Hxe", detail: nil).beside(font)
            }
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the circle's top \(gaps) pixels above the baseline")
    }

    @Test func aNotesCircleKeepsItsPixelBesideFigures() throws {
        let gaps = try Self.gaps(of: .grayAfterTheWords) { offset in
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: "471")
                InfoNote(name: "471", detail: nil).besideFigures()
            }
            .font(.body)
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the circle's top \(gaps) pixels above the baseline")
    }

    @Test func aNoticesCircleAndSymbolKeepTheirPixelsBesideItsTitle() throws {
        let notice = { (offset: CGFloat) in
            Notice(title: Text(verbatim: "Hxe notice"), detail: Text(verbatim: "More."), kind: .caution) {
                EmptyView()
            }
            .padding(.top, offset)
        }
        let circle = try Self.gaps(of: .grayAfterTheWords, notice)
        let symbol = try Self.gaps(of: .colored, notice)

        #expect(Set(circle).count == 1, "the circle's top \(circle) pixels above the baseline")
        #expect(Set(symbol).count == 1, "the symbol's top \(symbol) pixels above the baseline")
    }

    @Test(arguments: Capsule.allCases)
    func aCapsuleKeepsItsPixelBesideItsWords(capsule: Capsule) throws {
        let gaps = try Self.gaps(of: .capsuleAfterTheWords) { offset in
            Group {
                switch capsule {
                case .state:
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: "Hxe")
                        StatePill(title: "On", symbol: "checkmark.circle.fill", tint: .green)
                    }
                    .font(.body)
                case .badge:
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(verbatim: "Hxe")
                        Badge(title: Text(verbatim: "Shared"), systemImage: "person.2").besideWords(in: .callout)
                    }
                    .font(.callout)
                case .count:
                    TitleWithCount(count: 3, systemImage: "doc") { Text(verbatim: "Hxe").pageTitle() }
                }
            }
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the capsule's top \(gaps) pixels above the baseline")
    }

    @Test func theBadgesUnderAnAppsNameKeepTheirPixelBesideItsIdentifier() throws {
        let gaps = try Self.gaps(of: .capsuleAfterTheWords) { offset in
            FlowLayout(spacing: 6) {
                Text(verbatim: "Hxe")
                    .font(.subheadline.monospaced())
                    .middleOfCapitals(in: .subheadline.monospaced())
                Badge(title: Text(verbatim: "App Store"), systemImage: "bag")
            }
            .padding(.top, offset)
        }

        #expect(Set(gaps).count == 1, "the badge's top \(gaps) pixels above the baseline")
    }

    /// For each offset, how many pixels above the words' baseline the top of `mark` is drawn.
    private static func gaps(of mark: Mark, _ view: (CGFloat) -> some View) throws -> [Int] {
        try (0..<16).map { step in
            let pixels = try Rendered(of: view(CGFloat(step) / 32), width: 420, scale: 2)
            let words = (0..<pixels.columns).filter { x in
                (0..<pixels.lines).contains { !pixels.isColored(x, $0) && pixels.gray(x, $0) < 60 }
            }
            let end = try #require(words.last)
            let baseline = try #require(pixels.baseline(of: words, in: 0..<pixels.lines, isInk: { $0 < 60 }))
            let isMark: (Int, Int) -> Bool = switch mark {
            case .grayAfterTheWords: { x, y in x > end && !pixels.isColored(x, y) && pixels.gray(x, y) < 200 }
            case .capsuleAfterTheWords: { x, y in x > end && pixels.gray(x, y) < 250 }
            case .colored: { x, y in pixels.isColored(x, y) }
            }
            let top = try #require((0..<pixels.lines).first { y in (0..<pixels.columns).contains { isMark($0, y) } })
            return Int((baseline * pixels.scale).rounded()) - top
        }
    }
}
