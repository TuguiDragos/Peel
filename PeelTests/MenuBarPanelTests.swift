import AppKit
import Foundation
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct MenuBarPanelTests {
    @Test func updatesWaitingAskTheWindowAndChangeNoPageThemselves() {
        defer {
            Navigator.shared.requestedApp = nil
            _ = Navigator.shared.takeNoChosenApp()
        }
        let apps = ["Editor", "Viewer"].map { name in
            InstalledApp(
                url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
                bundleIdentifier: "org.example.\(name.lowercased())", name: name
            )
        }

        MenuBarPanel.askForUpdates(waiting: [apps[0]])
        #expect(Navigator.shared.requestedApp == apps[0].url)
        #expect(!Navigator.shared.takeNoChosenApp())

        MenuBarPanel.askForUpdates(waiting: apps)
        #expect(Navigator.shared.requestedApp == nil)
        #expect(Navigator.shared.takeNoChosenApp())
    }

    private static let lookedAround: [(Tool, Looked)] = [
        (.orphans, Looked(count: 1, size: SizeTotal(known: 4_000, isComplete: true))),
        (.space, Looked(count: 8, size: nil)),
        (.developer, Looked(count: 12, size: SizeTotal(known: 2_820_000_000, isComplete: true))),
    ]

    private func panel<Result>(
        updater: PeelUpdater = PeelUpdater(),
        hasMoved: Bool = false,
        found: [(Tool, Looked)] = [],
        _ measure: (AnyView) throws -> Result
    ) throws -> Result {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "MenuBarPanelTests-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if hasMoved {
            let totals = RemovalTotals(
                bytes: SizeTotal(known: 141_480_000_000, isComplete: true), items: 300, apps: 11,
                biggest: SizeTotal(known: 59_320_000_000, isComplete: true)
            )
            try JSONEncoder().encode(totals).write(to: folder.appending(path: "totals.json"))
        }
        let store = FoundLastTimeStore(defaults: made.defaults)
        for (tool, looked) in found {
            store.record(looked, for: tool)
        }
        let panel = MenuBarPanel()
            .environment(AppLibrary(defaults: made.defaults, appMemory: AppMemory(url: folder.appending(path: "apps.json"))))
            .environment(HomebrewLibrary())
            .environment(LifetimeStats(
                defaults: made.defaults, bundle: folder, history: folder.appending(path: "removals.json")
            ))
            .environment(store)
            .environment(updater)
            .defaultAppStorage(made.defaults)
        return try measure(AnyView(panel))
    }

    private func size(found: [(Tool, Looked)]) throws -> CGSize {
        try panel(found: found) { NSHostingView(rootView: $0).fittingSize }
    }

    private func picture(contrast: ColorSchemeContrast = .standard) throws -> Pixels? {
        try panel(hasMoved: true, found: Self.lookedAround) { panel in
            Pixels(of: panel.environment(\.colorScheme, .light).environment(\._colorSchemeContrast, contrast))
        }
    }

    @Test func eachFigureSitsOnTheBaselineOfItsLabel() throws {
        try panel(hasMoved: true) { panel in
            let pixels = try Rendered(of: panel, scale: 4)

            let isText = { (gray: Int) in gray < 60 }
            var totals = 0
            for band in Self.bands(of: pixels, where: isText) {
                let parts = Self.parts(of: band, in: pixels, where: isText)
                guard parts.count == 2 else { continue }
                let label = try #require(pixels.baseline(of: parts[0], in: band, isInk: isText))
                let figure = try #require(pixels.baseline(of: parts[1], in: band, isInk: isText))
                #expect(abs(figure - label) <= 0.25, "figure at \(figure), label at \(label)")
                totals += 1
            }
            #expect(totals == 3, "the three totals")
        }
    }

    private static func bands(of pixels: Rendered, where isText: (Int) -> Bool) -> [Range<Int>] {
        var bands: [Range<Int>] = []
        var start: Int?
        for y in 0..<pixels.lines {
            let takes = (0..<pixels.columns).contains { isText(pixels.gray($0, y)) }
            if takes, start == nil {
                start = y
            } else if !takes, let begun = start {
                bands.append(begun..<y)
                start = nil
            }
        }
        if let begun = start { bands.append(begun..<pixels.lines) }
        return bands
    }

    private static func parts(of band: Range<Int>, in pixels: Rendered, where isText: (Int) -> Bool) -> [[Int]] {
        var parts: [[Int]] = []
        for x in 0..<pixels.columns where band.contains(where: { isText(pixels.gray(x, $0)) }) {
            if let last = parts.last?.last, CGFloat(x - last - 1) < 20 * pixels.scale {
                parts[parts.count - 1].append(x)
            } else {
                parts.append([x])
            }
        }
        return parts
    }

    @Test func itsSymbolsTakeTheThemesColorAndOnlyThePeelMarkKeepsPeelsOrange() throws {
        try panel(hasMoved: true, found: Self.lookedAround) { panel in
            let pixels = try Rendered(of: panel.tint(.green), scale: 2)
            let symbols = Int(70 * pixels.scale)
            var green: [Int] = [], orange: [Int] = []
            for y in 0..<pixels.lines {
                for x in 0..<pixels.columns {
                    let color = pixels.color(x, y)
                    if x < symbols, color.green - max(color.red, color.blue) > 60 { green.append(y) }
                    if color.red - color.blue > 120, color.red - color.green > 50 { orange.append(y) }
                }
            }
            func bands(_ rows: [Int]) -> Int {
                let sorted = Set(rows).sorted()
                return sorted.indices.count { $0 == 0 || sorted[$0] - sorted[$0 - 1] > 1 }
            }
            #expect(bands(orange) == 1, "only the mark keeps Peel's orange")
            #expect(bands(green) >= 6, "each row's symbol takes the theme's color")
        }
    }

    @Test func aNewVersionOfPeelHasARowOfItsOwn() throws {
        let plain = try panel(updater: PeelUpdater()) { NSHostingView(rootView: $0).fittingSize.height }
        let withIt = try panel(updater: PeelUpdater(found: "9.9")) { NSHostingView(rootView: $0).fittingSize.height }
        #expect(withIt > plain)
    }

    @Test func theFiguresAndWhatWasFoundSitOnCards() throws {
        let pixels = try #require(try picture())
        let cards = pixels.runs(downAt: 18) { $0.isWhite }.filter { $0.count >= 40 }
        #expect(cards.count == 2, "\(cards)")
    }

    @Test func theCardsStandAsFarApartAsFromTheSidesOfThePanel() throws {
        let pixels = try #require(try picture())
        let cards = pixels.runs(downAt: 52) { $0.isWhite }.filter { $0.count >= 40 }
        try #require(cards.count == 2, "\(cards)")
        #expect(abs(cards[1].lowerBound - cards[0].upperBound - 12) <= 1, "\(cards)")
    }

    @Test func thePanelEndsWithItsCardsAsFarFromItsFootAsFromItsSides() throws {
        let pixels = try #require(try picture())
        let cards = pixels.runs(downAt: 52) { $0.isWhite }.filter { $0.count >= 40 }
        let last = try #require(cards.last)
        #expect(abs(pixels.height - Double(last.upperBound) - 12) <= 1, "\(pixels.height) high, cards \(cards)")
    }

    @Test func noLineCrossesThePanel() throws {
        let pixels = try #require(try picture())
        let longest = pixels.longestThinLine(from: 40, to: pixels.width - 40)
        #expect(longest < 120, "a line \(longest) points long crosses the panel")
    }

    @Test func aCardHasAnEdgeOnlyUnderIncreaseContrast() throws {
        let plain = try #require(try picture())
        let contrast = try #require(try picture(contrast: .increased))
        let card = try #require(plain.runs(downAt: 18) { $0.isWhite }.first { $0.count >= 40 })
        let middle = (card.lowerBound + card.upperBound) / 2
        #expect(plain.color(at: 12.5, middle).isLight)
        #expect(contrast.color(at: 12.5, middle).isDark)
    }

    @Test func aCardsRoundedCornersShowNothingLighterThanTheCardInDark() throws {
        let card = MenuBarCard { SwiftUI.Color.clear.frame(height: 100) }
            .frame(width: 320)
            .padding(.vertical, 20)
            .background(Album.sheet)
            .environment(\.colorScheme, .dark)
        let pixels = try #require(Pixels(of: card))
        let body = pixels.color(at: 160, 70)
        let corners = [CGRect(x: 12, y: 20, width: 14, height: 14), CGRect(x: 294, y: 114, width: 14, height: 14)]
        let lightest = corners.flatMap { pixels.colors(in: $0) }.map(\.red).max() ?? 0
        #expect(lightest <= body.red + 3, "a corner reaches \(lightest) where the card is \(body.red)")
    }

    @Test(arguments: [false, true])
    func aCardsShadowFadesFromItsEdgeWithNoDarkRim(dark: Bool) throws {
        let card = MenuBarCard { SwiftUI.Color.clear.frame(height: 100) }
            .frame(width: 320)
            .padding(.vertical, 30)
            .background(Album.sheet)
            .environment(\.colorScheme, dark ? .dark : .light)
        let pixels = try #require(Pixels(of: card))
        let paper = pixels.color(at: 160, 2).red
        let darkest = pixels.colors(in: CGRect(x: 100, y: 138, width: 120, height: 2)).map(\.red).min() ?? 0
        #expect(paper - darkest <= (dark ? 8 : 20), "right under the card \(darkest), the paper \(paper)")
    }

    @Test func aFigureTooLongForTheNarrowestPanelWidensItRatherThanGoingUnderItsName() throws {
        let short = try size(found: [(.duplicates, Looked(count: 3, size: nil))])
        let long = try size(found: [(.duplicates, Looked(count: 123_456_789_012, size: nil))])
        #expect(short.width == 320)
        #expect(long.width > 320 && long.width < 480, "\(long)")
        #expect(long.height == short.height)
    }

    @Test func thePanelIsAsWideAsItsWidestLineBetween320And480Points() {
        let widths = [100.0, 350, 900].map { ideal in
            NSHostingView(rootView: WidestLine(minimum: 320, maximum: 480) {
                Color.clear.frame(idealWidth: ideal, idealHeight: 10)
            }).fittingSize.width
        }
        #expect(widths == [320, 350, 480])
    }

    @Test func showsAHiddenPeel() {
        let app = StandInApp(isHidden: true)
        MenuBarPanel.showPeelIfHidden(app)
        #expect(!app.isHidden)
        #expect(app.unhides == 1)
    }

    @Test func leavesAPeelThatIsNotHiddenAlone() {
        let app = StandInApp(isHidden: false)
        MenuBarPanel.showPeelIfHidden(app)
        #expect(app.unhides == 0)
    }
}

@MainActor
private struct Pixels {
    struct Color {
        let red: Int
        let green: Int
        let blue: Int

        var isWhite: Bool { min(red, green, blue) >= 252 }
        var isDark: Bool { max(red, green, blue) < 120 }
        var isLight: Bool { min(red, green, blue) > 180 }

        func differs(from other: Color, by step: Int) -> Bool {
            abs(red - other.red) > step || abs(green - other.green) > step || abs(blue - other.blue) > step
        }
    }

    private let bytes: [UInt8]
    private let columns: Int
    private let rows: Int

    var width: Double { Double(columns) / 2 }
    var height: Double { Double(rows) / 2 }

    init?(of view: some View) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        self.bytes = bytes
        columns = image.width
        rows = image.height
    }

    func color(at x: Double, _ y: Int) -> Color {
        pixel(min(max(Int(x * 2), 0), columns - 1), y * 2)
    }

    private func pixel(_ x: Int, _ y: Int) -> Color {
        let at = (y * columns + x) * 4
        return Color(red: Int(bytes[at]), green: Int(bytes[at + 1]), blue: Int(bytes[at + 2]))
    }

    func colors(in points: CGRect) -> [Color] {
        let columns = Int(points.minX * 2)..<min(Int(points.maxX * 2), self.columns)
        return (Int(points.minY * 2)..<min(Int(points.maxY * 2), rows)).flatMap { y in columns.map { pixel($0, y) } }
    }

    func runs(downAt x: Double, where matches: (Color) -> Bool) -> [Range<Int>] {
        let column = Int(x * 2)
        var runs: [Range<Int>] = []
        var start: Int?
        for y in 0..<rows {
            if matches(pixel(column, y)) {
                start = start ?? y
            } else if let begun = start {
                runs.append((begun / 2)..<(y / 2))
                start = nil
            }
        }
        if let begun = start { runs.append((begun / 2)..<(rows / 2)) }
        return runs
    }

    func longestThinLine(from: Double, to: Double) -> Int {
        var longest = 0
        for y in 3..<(rows - 3) {
            var run = 0
            for x in Int(from * 2)..<Int(to * 2) {
                let above = pixel(x, y - 3), here = pixel(x, y), below = pixel(x, y + 3)
                if !above.differs(from: below, by: 4), here.differs(from: above, by: 10) {
                    run += 1
                    longest = max(longest, run)
                } else {
                    run = 0
                }
            }
        }
        return longest / 2
    }
}

/// The test host can't be hidden on demand: its activation policy is prohibited while it hosts tests.
private final class StandInApp: HidingApp {
    var isHidden: Bool
    var unhides = 0

    init(isHidden: Bool) { self.isHidden = isHidden }

    func unhideWithoutActivation() {
        unhides += 1
        isHidden = false
    }
}
