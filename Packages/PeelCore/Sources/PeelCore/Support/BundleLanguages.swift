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

    /// The bundle's `InfoPlist.strings` in the language the Mac would show, read from its files now. It isn't asked of
    /// `Bundle`, which keeps what it read for a path as long as the process runs, so an update would read as the old
    /// one; and asking for a display name registers the bundle with Launch Services.
    static func localizedInfo(of url: URL) -> [String: Any]? {
        let contents = url.appending(path: "Contents/Resources", directoryHint: .isDirectory)
        let resources = contents.isRealFolder ? contents : url
        let names = (try? FileManager.default.contentsOfDirectory(atPath: resources.path(percentEncoded: false))) ?? []
        let languages = names.filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(".lproj".count)) }
        guard languages.count <= mostOffered,
              let chosen = preferred(among: languages)
        else { return nil }
        return BoundedRead.propertyList(at: resources.appending(path: "\(chosen).lproj/InfoPlist.strings"))
    }
}
