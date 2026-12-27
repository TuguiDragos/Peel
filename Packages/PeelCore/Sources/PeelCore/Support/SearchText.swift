import Foundation

/// How every search field matches: every word typed, in any order, within one line of the text (a list's key puts each
/// field on a line), so `visual code` finds Visual Studio Code. Case, accents and width (full-width letters) are
/// ignored, by the rule of no language: in Turkish `I` folds to `ı`, and `iina` would miss IINA. That rule matches `ı`
/// to itself alone, so it is read as `i`.
public enum SearchText {
    public static func matches(_ text: String, _ query: String) -> Bool {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        let words = words(in: query).map(dotted)
        guard !words.isEmpty else { return false }
        return text.split(separator: "\n").contains { line in
            let line = dotted(line)
            return words.allSatisfy { line.range(of: $0, options: options) != nil }
        }
    }

    private static func dotted(_ text: Substring) -> String {
        // The first byte of `ı`, since hardly any text holds one.
        text.utf8.contains(0xC4) ? text.replacingOccurrences(of: "ı", with: "i") : String(text)
    }

    static func words(in query: String) -> [Substring] {
        query.split(whereSeparator: \.isWhitespace)
    }

    /// The items whose key holds `query`, in their order, worked out off the main actor for keys that are long, such
    /// as History's, where a removal's key names every item in it. Nil when the task that asked was canceled first, as
    /// it is when another key is typed.
    @concurrent
    public static func matching<Item: Identifiable & Sendable>(
        _ query: String, among items: [Item], keys: [Item.ID: String]
    ) async -> [Item]? where Item.ID: Sendable {
        var found: [Item] = []
        for item in items {
            if Task.isCancelled { return nil }
            if let key = keys[item.id], matches(key, query) {
                found.append(item)
            }
        }
        return found
    }
}

/// A list and what a search looks in for each of its items, read once: typing in a search field would otherwise
/// read every item again at each key.
public struct SearchableList<Item: Sendable>: Sendable {
    public let items: [Item]
    private let keys: [String]

    public init(_ items: [Item], key: (Item) -> String) {
        self.items = items
        keys = items.map(key)
    }

    /// The items whose key holds `query`, as `SearchText` compares; all of them for an empty query.
    public func matching(_ query: String) -> [Item] {
        guard !query.isEmpty else { return items }
        return zip(items, keys).filter { SearchText.matches($0.1, query) }.map(\.0)
    }
}
