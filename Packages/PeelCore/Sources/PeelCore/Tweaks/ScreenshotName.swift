import Foundation

public enum ScreenshotName {
    public enum Problem: Sendable, Equatable {
        case separator
        case hidden
        case tooLong
        /// A line break, a tab, or another control character, which would go into the file names as it is.
        case controlCharacter
    }

    public enum AfterSaving: Sendable, Equatable {
        case saved
        case refused
        case typedOn
    }

    static let longestName = 200

    public static func isEdited(draft: String?, saved: String?) -> Bool {
        draft.map { $0.trimmingCharacters(in: .whitespaces) != saved ?? "" } ?? false
    }

    public static func afterSaving(_ asked: String, draftNow: String?, refused: Bool) -> AfterSaving {
        guard draftNow == asked else { return .typedOn }
        return refused ? .refused : .saved
    }

    public static func problem(with name: String) -> Problem? {
        if name.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
            return .controlCharacter
        }
        if name.contains("/") || name.contains(":") { return .separator }
        if name.hasPrefix(".") { return .hidden }
        if name.utf8.count > longestName { return .tooLong }
        return nil
    }

    /// What macOS names a screenshot. `screencaptureui` names its files in the language of the session, which a person
    /// can set apart from this app's.
    public static var macOSDefault: String? {
        let languages = CFPreferencesCopyValue(
            "AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost
        ) as? [String]
        return macOSDefault(preferring: languages ?? Locale.preferredLanguages)
    }

    static func macOSDefault(preferring languages: [String]) -> String? {
        guard let bundle = Bundle(path: "/System/Library/CoreServices/screencaptureui.app"),
              let language = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: languages).first
        else { return nil }
        return bundle.localizedString(
            forKey: "Screenshot", value: nil, table: "Localizable", localizations: [Locale.Language(identifier: language)]
        )
    }
}
