import Darwin
import Foundation
internal import PeelPrivileged
import Synchronization

/// An app that finds the files of a folder of its own by their place there, as a note in a vault names the image it
/// shows. The folder is known by what the app keeps at its top, each name from the app's own documentation or source.
public enum AppWithItsOwnFolder: Sendable, Hashable, CaseIterable {
    case obsidian, logseq, calibre, zotero, abletonLive

    public var name: String {
        switch self {
        case .obsidian: "Obsidian"
        case .logseq: "Logseq"
        case .calibre: "calibre"
        case .zotero: "Zotero"
        case .abletonLive: "Ableton Live"
        }
    }

    /// What stands at the folder's top: one name of each list.
    private var marks: [[String]] {
        switch self {
        // help.obsidian.md/data-storage
        case .obsidian: [[".obsidian"]]
        // github.com/logseq/logseq/blob/637288608264a4dcbea33530b8094e57f721fcb7/src/main/frontend/config.cljs
        case .logseq: [["logseq/config.edn"]]
        // github.com/kovidgoyal/calibre/blob/ad9eb2475977bae18eeec576da84ae7390fdc62e/src/calibre/db/backend.py
        // `metadata.db` alone is a name other programs use too.
        case .calibre: [["metadata.db"], ["metadata_db_prefs_backup.json", ".calnotes"]]
        // zotero.org/support/zotero_data
        case .zotero: [["zotero.sqlite"], ["storage"]]
        // help.ableton.com/hc/en-us/articles/115000915804-Saving-Projects
        case .abletonLive: [["Ableton Project Info"]]
        }
    }

    /// The app a folder is of, `holds` saying whether a name stands at its top.
    static func marking(_ holds: (String) -> Bool) -> AppWithItsOwnFolder? {
        allCases.first { $0.marks.allSatisfy { $0.contains(where: holds) } }
    }
}

/// Which app a folder is of, or sits in a folder of, each folder on the way asked once.
final class AppsOwnFolders: Sendable {
    private let answers = Mutex<[String: AppWithItsOwnFolder?]>([:])

    func app(atOrAbove folder: URL) -> AppWithItsOwnFolder? {
        app(of: PathComponents.of(folder.path(percentEncoded: false))[...])
    }

    private func app(of names: ArraySlice<String>) -> AppWithItsOwnFolder? {
        guard !names.isEmpty else { return nil }
        let folder = "/" + names.joined(separator: "/")
        if let known = answers.withLock({ $0[folder] }) { return known }
        var info = stat()
        let app = AppWithItsOwnFolder.marking { lstat(folder + "/" + $0, &info) == 0 } ?? app(of: names.dropLast())
        answers.withLock { $0[folder] = app }
        return app
    }
}
