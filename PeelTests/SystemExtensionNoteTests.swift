import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct SystemExtensionNoteTests {
    /// One note on macOS 26 and 27: how macOS removes the extensions and that Orphaned Files lists what the app left,
    /// with System Settings' step only where macOS 27 deletes a network extension there.
    @Test func everyNoteSaysHowMacOSRemovesThemAndWhatOrphanedFilesLists() {
        for isOne in [true, false] {
            for deletes in [true, false] {
                let said = SystemExtensionNotice.said(
                    names: "Example Extension", app: "Example", isOne: isOne, systemSettingsDeletesThem: deletes
                ).map { String(localized: $0) }
                #expect(said.count == (deletes ? 2 : 1))
                #expect(said.first?.contains("Orphaned Files then lists what the app left.") == true)
                #expect(said.last?.contains("Network Extensions") == deletes)
            }
        }
    }

    @Test func anAppThatHasNotAskedForItsExtensionAgainIsOpenedFirst() {
        func said(isOne: Bool, appHasYetToAsk: Bool, deletes: Bool = false) -> [String] {
            SystemExtensionNotice.said(
                names: "Example Extension", app: "Example", isOne: isOne, systemSettingsDeletesThem: deletes,
                appHasYetToAsk: appHasYetToAsk
            ).map { String(localized: $0) }
        }

        for isOne in [true, false] {
            #expect(said(isOne: isOne, appHasYetToAsk: true).last?.hasPrefix("First open Example") == true)
            #expect(said(isOne: isOne, appHasYetToAsk: false).count == 1)
            #expect(said(isOne: isOne, appHasYetToAsk: true, deletes: true).last?.contains("delete") == true)
        }
    }

    @Test func anExtensionNamedAsItsAppIsNotNamedTwice() {
        let said = SystemExtensionNotice.said(names: "LuLu", app: "LuLu", isOne: true, systemSettingsDeletesThem: false)
            .map { String(localized: $0) }
        #expect(said == ["macOS installed the system extension of LuLu, and removes it only when the app goes to the Trash in Finder, sometimes at the next restart. Orphaned Files then lists what the app left."])
        let other = SystemExtensionNotice.said(
            names: "LuLu Helper", app: "LuLu", isOne: true, systemSettingsDeletesThem: false
        ).map { String(localized: $0) }
        #expect(other.first?.hasPrefix("macOS installed LuLu Helper, which came with LuLu,") == true)
    }

    @Test func aRowLeftToFinderSaysItIsASystemExtensionThatMacOSRemoves() {
        let one = RemovedElsewhere.byFinder(systemExtensions: CarriedSystemExtensions(names: ["LuLu"])).explanation
        let two = RemovedElsewhere.byFinder(systemExtensions: CarriedSystemExtensions(names: ["Alpha", "Beta"])).explanation

        #expect(String(localized: one) == "Left alone: only macOS removes the system extension LuLu, when the app goes to the Trash in Finder.")
        #expect(String(localized: two) == "Left alone: only macOS removes the system extensions Alpha and Beta, when the app goes to the Trash in Finder.")
    }
}
