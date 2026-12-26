import Foundation

enum BundleLanguages {
    /// Choosing among thousands of languages overflows the small stack of a scan's thread. Apps have up to about 100.
    static let mostOffered = 1_000

    /// The language the system picks: one even when none matches, the first, or `en` when none is offered.
    static func preferred(among languages: some Sequence<String>, for preferences: [String]? = nil) -> String? {
        let offered = Array(languages.prefix(mostOffered))
        guard let preferences else { return Bundle.preferredLocalizations(from: offered).first }
        return Bundle.preferredLocalizations(from: offered, forPreferences: preferences).first
    }

    static func localizing(at url: URL) -> Bundle? {
        guard let bundle = Bundle(url: url), bundle.localizations.count <= mostOffered else { return nil }
        return bundle
    }
}
