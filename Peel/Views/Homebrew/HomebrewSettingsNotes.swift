import PeelCore
import SwiftUI

/// What Homebrew's own settings change of how Peel runs it, said above the lists before anything is run. Each note is a
/// section of its own and, like every notice in a list, draws no row line under its box.
struct HomebrewSettingsNotes: View {
    static func unreadSettingsNote(_ file: String) -> LocalizedStringResource {
        "Peel runs Homebrew without your shell settings, so Homebrew reads ~/.homebrew/brew.env and not \(file). Put what it should follow from Peel, such as a proxy, in ~/.homebrew/brew.env."
    }

    let overrides: Homebrew.Overrides
    /// Where the brew.env files are that set the overrides.
    let settingsFolders: [URL]
    let leavesChangesToTerminal: Bool
    let unreadSettingsFile: URL?

    var body: some View {
        if !overrides.isEmpty {
            Section {
                Notice(
                    title: Text("Homebrew settings files change how Peel runs it"),
                    detail: Text(verbatim: explanation),
                    kind: .caution
                ) {}
                .listRowSeparator(.hidden)
            }
        }
        if leavesChangesToTerminal {
            Section {
                Notice(
                    title: Text("Upgrades and uninstalls go to Terminal"),
                    detail: Text(HomebrewLibrary.homebrewElsewhere),
                    kind: .note
                ) {}
                .listRowSeparator(.hidden)
            }
        }
        if let unreadSettingsFile {
            Section {
                Notice(
                    title: Text("Homebrew run from Peel does not read one of your settings files"),
                    detail: Text(Self.unreadSettingsNote(unreadSettingsFile.abbreviatedPath)),
                    kind: .note
                ) {}
                .listRowSeparator(.hidden)
            }
        }
    }

    private var explanation: String {
        var sentences: [String] = []
        if overrides.contains(.cleansUp) { sentences.append(String(localized: HomebrewLibrary.cleansUp)) }
        if overrides.contains(.sendsAnalytics) { sentences.append(String(localized: "Homebrew sends its makers analytics whenever Peel runs it.")) }
        if overrides.contains(.updatesItself) { sentences.append(String(localized: "Homebrew may download its list of packages when Peel only asks about them.")) }
        if overrides.contains(.leavesAppsThatUpdateThemselves) { sentences.append(String(localized: "When Peel runs it, Homebrew doesn’t compare the versions of apps that update themselves, so it can’t say whether they’re behind.")) }
        if overrides.contains(.keepsDependencies) { sentences.append(String(localized: "Homebrew keeps the formulae nothing needs anymore: Uninstall and Clean Up leave them where they are.")) }
        if settingsFolders.isEmpty {
            sentences.append(String(localized: "A brew.env file sets this."))
        } else {
            let folders = settingsFolders.map(\.abbreviatedPath).formatted(.list(type: .or))
            sentences.append(String(localized: "A brew.env file sets this, in \(folders)."))
        }
        // A line each, since Chinese and Japanese put no space between sentences.
        return sentences.joined(separator: "\n")
    }
}
