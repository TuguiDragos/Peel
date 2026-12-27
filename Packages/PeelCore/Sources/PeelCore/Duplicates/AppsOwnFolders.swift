import Darwin
import Foundation
internal import PeelPrivileged
import Synchronization

/// An app that finds the files of its own folder by their place there, as a note in a vault names its image.
public enum AppWithItsOwnFolder: Sendable, Hashable, CaseIterable {
    case obsidian, logseq, calibre, zotero, abletonLive, virtualBox, wine, steam

    public var name: String {
        switch self {
        case .obsidian: "Obsidian"
        case .logseq: "Logseq"
        case .calibre: "calibre"
        case .zotero: "Zotero"
        case .abletonLive: "Ableton Live"
        case .virtualBox: "VirtualBox"
        case .wine: "Wine"
        case .steam: "Steam"
        }
    }

    private func keeps(_ folder: String, _ holds: (String) -> Bool) -> Bool {
        switch self {
        // help.obsidian.md/data-storage
        case .obsidian: holds(".obsidian")
        // github.com/logseq/logseq/blob/637288608264a4dcbea33530b8094e57f721fcb7/src/main/frontend/config.cljs
        case .logseq: holds("logseq/config.edn")
        // github.com/kovidgoyal/calibre/blob/ad9eb2475977bae18eeec576da84ae7390fdc62e/src/calibre/db/backend.py
        // `metadata.db` alone is a name other programs use too.
        case .calibre: holds("metadata.db") && (holds("metadata_db_prefs_backup.json") || holds(".calnotes"))
        // zotero.org/support/zotero_data
        case .zotero: holds("zotero.sqlite") && holds("storage")
        // help.ableton.com/hc/en-us/articles/115000915804-Saving-Projects
        case .abletonLive: holds("Ableton Project Info")
        // virtualbox.org/manual/ch10.html, "The Machine Folder"
        case .virtualBox: holds("\(folder).vbox")
        // github.com/wine-mirror/wine/blob/4b6832c74120862389b8a273a68a00efd1fbc288/server/registry.c
        case .wine: holds("drive_c") && holds("system.reg")
        // help.steampowered.com/en/faqs/view/4BD4-4528-6B2E-8327
        case .steam: folder.lowercased() == "steamapps"
        }
    }

    static func keeping(_ folder: String, _ holds: (String) -> Bool) -> AppWithItsOwnFolder? {
        allCases.first { $0.keeps(folder, holds) }
    }
}

final class AppsOwnFolders: Sendable {
    private let answers = Mutex<[String: AppWithItsOwnFolder?]>([:])

    func app(atOrAbove folder: URL) -> AppWithItsOwnFolder? {
        app(of: PathComponents.of(folder.path(percentEncoded: false))[...])
    }

    private func app(of names: ArraySlice<String>) -> AppWithItsOwnFolder? {
        guard let name = names.last else { return nil }
        let folder = "/" + names.joined(separator: "/")
        if let known = answers.withLock({ $0[folder] }) { return known }
        var info = stat()
        let app = AppWithItsOwnFolder.keeping(name) { lstat("\(folder)/\($0)", &info) == 0 }
            ?? app(of: names.dropLast())
        answers.withLock { $0[folder] = app }
        return app
    }
}
