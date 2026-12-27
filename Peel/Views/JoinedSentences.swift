import Foundation

/// Japanese and Chinese write no space between two sentences, so the catalog says what stands there.
extension Sequence<String> {
    nonisolated func joinedAsSentences() -> String {
        reduce(nil) { said, next in
            guard let said else { return next }
            return String(localized: "Two sentences", defaultValue: "\(said) \(next)")
        } ?? ""
    }
}

extension Sequence<AttributedString> {
    nonisolated func joinedAsSentences() -> AttributedString {
        reduce(nil) { said, next in
            guard let said else { return next }
            return AttributedString(localized: "Two sentences", defaultValue: "\(said) \(next)")
        } ?? AttributedString()
    }
}
