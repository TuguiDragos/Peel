import Foundation
import Testing

struct SiteStyleTests {
    private struct Rule {
        let selector: String
        let media: [String]
    }

    private static let site = StringCatalogTests.repository.appending(path: "docs")

    private static func withoutComments(_ styles: String) -> String {
        var text = styles
        while let start = text.range(of: "/*"),
              let end = text.range(of: "*/", range: start.upperBound..<text.endIndex) {
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return text
    }

    private static func stylesheet() throws -> String {
        try withoutComments(String(contentsOf: site.appending(path: "style.css"), encoding: .utf8))
    }

    private static func everyStyleOfTheSite() throws -> String {
        var styles = ""
        let files = FileManager.default.enumerator(at: site, includingPropertiesForKeys: nil)
        for case let file as URL in try #require(files) {
            switch file.pathExtension {
            case "css":
                styles += try withoutComments(String(contentsOf: file, encoding: .utf8))
            case "html":
                let page = try String(contentsOf: file, encoding: .utf8)
                for block in page.matches(of: /<style[^>]*>(.*?)<\/style>/.dotMatchesNewlines()) {
                    styles += withoutComments(String(block.output.1))
                }
            default:
                continue
            }
        }
        return styles
    }

    private static func rules(in styles: String) -> [Rule] {
        var found: [Rule] = []
        var open: [String] = []
        var prelude = ""
        for character in styles {
            switch character {
            case "{":
                let name = prelude.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                if !name.hasPrefix("@") {
                    found.append(Rule(selector: name, media: open.filter { $0.hasPrefix("@media") }))
                }
                open.append(name)
                prelude = ""
            case "}":
                open.removeLast()
                prelude = ""
            case ";":
                prelude = ""
            default:
                prelude.append(character)
            }
        }
        return found
    }

    @Test func aHoverLookShowsOnlyWhereAPointerCanHover() throws {
        let hovered = try Self.rules(in: Self.everyStyleOfTheSite()).filter { $0.selector.contains(":hover") }
        #expect(!hovered.isEmpty)
        for rule in hovered {
            #expect(
                rule.media.contains { $0.contains("(hover: hover)") },
                "On a touch screen the hover of \(rule.selector) stays after a tap"
            )
        }
    }

    @Test func theLightOfACardNeverEndsAtZero() throws {
        let styles = try Self.stylesheet()
        let start = try #require(styles.range(of: "--light:"))
        let end = try #require(styles.range(of: ";", range: start.upperBound..<styles.endIndex))
        let light = styles[start.upperBound..<end.lowerBound]
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        #expect(
            light.hasSuffix("transparent max(var(--lit, 0%), 0.1%))"),
            "Safari on iPhone draws a mask whose stops all sit at or before 0% as full: \(light)"
        )
    }
}
