import Foundation

/// The languages of a bundle somebody else made, among which the system chooses the one a person reads.
enum BundleLanguages {
    /// The system takes room on the stack for each language it chooses among, and a scan runs on a thread whose stack
    /// is small, where a few thousand end Peel. The apps with the most have a little over a hundred.
    static let mostOffered = 1_000

    /// The language the system picks: one even when none matches, the first, or `en` when none is offered.
    static func preferred(among languages: some Sequence<String>, for preferences: [String]? = nil) -> String? {
        let offered = Array(languages.prefix(mostOffered))
        guard let preferences else { return Bundle.preferredLocalizations(from: offered).first }
        return Bundle.preferredLocalizations(from: offered, forPreferences: preferences).first
    }

    /// The bundle at `url`, to ask for its words in the language of the person, or nil when it has too many languages.
    static func localizing(at url: URL) -> Bundle? {
        guard let bundle = Bundle(url: url), bundle.localizations.count <= mostOffered else { return nil }
        return bundle
    }
}
