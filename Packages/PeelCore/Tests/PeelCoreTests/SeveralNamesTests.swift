import Foundation
import Testing

/// A place the code fills with a list of names takes no quotation marks in any language, or the whole list reads as
/// one name: “Safari, Mail, and Notes”.
struct SeveralNamesTests {
    /// The sentences the code chooses for a single name, which a language may quote.
    static let forOneName: Set<String> = [
        "It is in use by %@. Quit %@, or stop it in Background Items (View > Background Items) if it has no window, then try again.",
        "It is in use by %@, which has no icon in the Dock. Quit it in Activity Monitor, then try again.",
        "It is in use by %@, which runs as another account or as the system, so neither you nor Peel can quit it. Stop it in Background Items, or with the uninstaller of its app, then try again.",
        "It is in use by %@ in another user’s account on this Mac. Quit it in that account, then try again.",
        "They are in use by %@. Quit %@, or stop it in Background Items (View > Background Items) if it has no window, then try again.",
        "They are in use by %@, which has no icon in the Dock. Quit it in Activity Monitor, then try again.",
        "They are in use by %@, which runs as another account or as the system, so neither you nor Peel can quit it. Stop it in Background Items, or with the uninstaller of its app, then try again.",
        "They are in use by %@ in the account of another user on this Mac. Quit that program in that account, then try again.",
        "Left alone: macOS runs %@ for an app bundled inside this app. Turn it off first in System Settings > General > Login Items & Extensions.",
        "Left alone: only macOS removes the system extension %@, when the app goes to the Trash in Finder.",
        "Left alone: only macOS removes the system extension %@, when the app goes to the Trash in Finder. If it stays, delete it in System Settings > General > Login Items & Extensions > By Category > Network Extensions.",
        "macOS installed %@, which came with %@, and removes it only when the app goes to the Trash in Finder, sometimes at the next restart. Orphaned Files then lists what the app left.",
        "While %@ runs, it keeps %@ from being moved, even by Finder. Turn it off in System Settings > General > Login Items & Extensions, and Peel then moves the app and its files.",
        "macOS runs %@ for an app inside %@, and moving the app does not remove it. Turn it off in System Settings > General > Login Items & Extensions, and Peel then moves the app and its files.",
        "macOS keeps the audio driver %@ running until you restart your Mac.",
        "Peel cannot tell whether one item was in %@ before it moved to the Trash, and another program may be sending it there. Put it back only if it was there.",
        "Quit %@", "Quit %@ to include its folders",
    ]

    @Test func aPlaceForSeveralNamesIsNeverInQuotationMarks() throws {
        let checker = CatalogChecker(root: StringCatalogTests.repository, required: [])
        let catalog = try StringCatalogTests.localizable()
        let filled = try Self.placesFilledWithLists(catalog)
        #expect(filled.count > 60)
        #expect(Self.forOneName.subtracting(filled.keys).isEmpty)
        var problems: [String] = []
        for (key, places) in filled where !Self.forOneName.contains(key) {
            for language in try StringCatalogTests.declaredLanguages() {
                let node = (catalog[key]?["localizations"] as? [String: Any])?[language] as? [String: Any] ?? [:]
                for leaf in checker.leaves(node) where !Self.quotedPlaces(leaf.text).isDisjoint(with: places) {
                    problems.append("\(language): \(leaf.text)")
                }
            }
        }
        #expect(problems.isEmpty, "\(problems.sorted().joined(separator: "\n"))")
    }

    @Test func aQuotedPlaceIsKnownByItsNumber() {
        #expect(Self.quotedPlaces("它正在被“%@”使用。请退出%@。") == [1])
        #expect(Self.quotedPlaces("„%2$@“ läuft in %1$@") == [2])
        #expect(Self.quotedPlaces("Quit %@ (“%lld” files)") == [2])
        #expect(Self.quotedPlaces("Quit %1$@, “then” %2$@").isEmpty)
    }

    /// The keys whose places the code fills with a list, each with those places, counted from one.
    static func placesFilledWithLists(_ catalog: [String: [String: Any]]) throws -> [String: Set<Int>] {
        let keys = Dictionary(grouping: catalog.keys) { $0.replacing(/%(?:\d+\$)?(?:@|lld)/, with: "\0") }
        let app = StringCatalogTests.repository.appending(path: "Peel")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        var found: [String: Set<Int>] = [:]
        for file in files where file.pathExtension == "swift" {
            let code = try String(contentsOf: file, encoding: .utf8)
            let lists = Set(code.matches(of: /let (\w+) = [^\n]*(?:\.list\(type|\.listed\()/).map { String($0.1) })
            for (text, values) in literals(in: code) {
                let places = values.indices.filter { place in
                    let value = values[place]
                    return value.contains(".list(type") || value.contains(".listed(") || lists.contains(value)
                        || value == "quitting.names"
                }
                guard !places.isEmpty else { continue }
                for key in keys[text] ?? [] { found[key, default: []].formUnion(places.map { $0 + 1 }) }
            }
        }
        return found
    }

    /// The literals of `code` that hold an interpolation: the text with a NUL for each, and the code inside each.
    static func literals(in code: String) -> [(text: String, values: [String])] {
        let scalars = Array(code.unicodeScalars)
        var found: [(String, [String])] = []
        func literal(from start: Int) -> (text: String, values: [String], end: Int) {
            var text = String.UnicodeScalarView(), values: [String] = [], at = start + 1
            while at < scalars.count, scalars[at] != "\"", scalars[at] != "\n" {
                guard scalars[at] == "\\", at + 1 < scalars.count else {
                    text.append(scalars[at])
                    at += 1
                    continue
                }
                guard scalars[at + 1] == "(" else {
                    text.append(scalars[at + 1])
                    at += 2
                    continue
                }
                var depth = 1, value = String.UnicodeScalarView()
                at += 2
                while at < scalars.count, depth > 0 {
                    if scalars[at] == "\"" {
                        let inner = literal(from: at)
                        value.append(contentsOf: scalars[at...min(inner.end, scalars.count - 1)])
                        at = inner.end + 1
                        continue
                    }
                    depth += scalars[at] == "(" ? 1 : scalars[at] == ")" ? -1 : 0
                    if depth > 0 { value.append(scalars[at]) }
                    at += 1
                }
                text.append("\0")
                values.append(String(value))
            }
            return (String(text), values, at)
        }
        var at = 0
        while at < scalars.count {
            guard scalars[at] == "\"" else {
                at += 1
                continue
            }
            let next = literal(from: at)
            if !next.values.isEmpty { found.append((next.text, next.values)) }
            at = next.end + 1
        }
        return found
    }

    /// The places of a translation that stand between quotation marks, counted from one or by the number they carry.
    static func quotedPlaces(_ text: String) -> Set<Int> {
        let marks = CatalogChecker.doubleQuotationMarks.union(["‘", "’", "'"])
        var count = 0
        return Set(text.matches(of: /%(?:(\d+)\$)?(?:@|lld)/).compactMap { match in
            count += 1
            guard let before = text[..<match.range.lowerBound].last(where: { !$0.isWhitespace }),
                  let after = text[match.range.upperBound...].first(where: { !$0.isWhitespace }),
                  marks.contains(before), marks.contains(after)
            else { return nil }
            return match.output.1.flatMap { Int($0) } ?? count
        })
    }
}
