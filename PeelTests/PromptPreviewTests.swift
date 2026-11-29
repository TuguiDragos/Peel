import AppKit
@testable import Peel
import PeelCore
import SwiftUI
import Testing

@MainActor
struct PromptPreviewTests {
    @Test func aDimmedPreviewKeepsTheBackgroundOfItsTerminalWhole() throws {
        let theme = try #require(TerminalThemeCatalog.all.first { $0.name == "Aerogel" })
        let preview = PromptPreview(prompt: Prompt.all[0], theme: theme, user: "you", host: "Mac", isDimmed: true)
            .frame(width: 400)
            .padding(10)
            .background(.white)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: preview)
        renderer.scale = 2
        let image = try #require(renderer.cgImage)
        let inside = try #require(Self.color(in: image, x: image.width - 32, y: image.height / 2))
        let background = [theme.background >> 16 & 0xFF, theme.background >> 8 & 0xFF, theme.background & 0xFF]

        #expect(zip(inside, background).allSatisfy { abs($0 - Int($1)) <= 3 }, "\(inside) where the theme has \(background)")
    }

    private static func color(in image: CGImage, x: Int, y: Int) -> [Int]? {
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return pixel.prefix(3).map(Int.init)
    }
}
