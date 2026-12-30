import Foundation
@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct SelfUninstallWayTests {
    /// Finder moves only the app, so the advice to use it says what it leaves.
    @Test func theAdviceToUseFinderSaysWhatStaysBehind() {
        func words(_ block: SelfRemoval.Block) -> String {
            SelfUninstall.explanation(of: block, isAdministrator: true, helperIsRegistered: true)
        }
        for block in [SelfRemoval.Block.needsItsOwner("Alex"), .leftToFinder] {
            #expect(words(block).contains("Finder"))
            #expect(words(block).localizedCaseInsensitiveContains("helper"))
            #expect(words(block).contains("login item"))
        }
        #expect(words(.needsItsOwner("Alex")).contains("the account Alex"))
        #expect(!words(.needsItsOwner("Alex")).contains("as an administrator"))
        #expect(!words(.leftToFinder).contains("Log in"))
    }

    @Test func saysThePeelCommandStaysUnlessTheCaskMadeItsLink() {
        func leaves(
            _ way: SelfUninstall.Way?, _ status: PrivilegedHelper.Status = .enabled, needs: Bool = true
        ) -> Bool {
            SelfUninstall.leavesCommandLineTool(way: way, helper: status, needsAnAdministrator: needs)
        }
        let homebrew = { SelfUninstall.Way.homebrew(command: "brew uninstall --zap --cask peel", takesThePeelCommand: $0) }

        #expect(leaves(homebrew(false)))
        #expect(!leaves(homebrew(true)))
        #expect(!leaves(homebrew(false), needs: false))
        #expect(!leaves(.removePeel))
        #expect(leaves(.removePeel, .requiresApproval))
        #expect(!leaves(.removePeel, .requiresApproval, needs: false))
        #expect(!leaves(nil, .requiresApproval))
    }

    @Test func aCopyHomebrewInstalledIsRemovedWithTheCommandOfThatHomebrew() {
        func way(_ brew: String, _ token: String) -> SelfUninstall.Way {
            SelfUninstall.way(
                origin: Homebrew.Origin(brew: URL(filePath: brew), token: token),
                inTerminal: { $0.path(percentEncoded: false) }
            )
        }
        #expect(way("/opt/homebrew/bin/brew", "peel") == .homebrew(
            command: "/opt/homebrew/bin/brew uninstall --zap --cask peel", takesThePeelCommand: false
        ))
        #expect(way("/usr/local/bin/brew", "peel;id") == .homebrew(
            command: "/usr/local/bin/brew uninstall --zap --cask 'peel;id'", takesThePeelCommand: true
        ))
    }

    @Test func aCopyNoHomebrewInstalledIsRemovedWithRemovePeelOnceTheChosenOneCanBeLookedInto() {
        #expect(SelfUninstall.way(origin: nil) == .removePeel)
        #expect(SelfUninstall.way(origin: nil, unrunnable: .notAProgram) == .removePeel)
        #expect(SelfUninstall.way(origin: nil, unrunnable: .missing) == .removePeel)
        #expect(SelfUninstall.way(origin: nil, unrunnable: .unreadable) == .notKnown(.unreadable))
        #expect(SelfUninstall.way(origin: nil, unrunnable: .diskDidNotAnswer) == .notKnown(.diskDidNotAnswer))
    }

    @Test func theButtonWaitsInSilenceForTheFirstLookAndThenGivesWayToTheCommand() async throws {
        let command = "/usr/local/bin/brew uninstall --zap --cask peel"
        let (looked, look) = AsyncStream<Void>.makeStream()
        let found = Task { () -> SelfUninstall.Way in
            for await _ in looked { break }
            return .homebrew(command: command, takesThePeelCommand: true)
        }
        let pane = try MadeUpGeneralPane { await found.value }
        defer { pane.forget() }
        let size = CGSize(width: 640, height: 2400)
        let button = String(localized: "Remove Peel")

        let before = VoiceOverHears(in: pane.view, size: size)
        look.yield()
        await pane.selfUninstall.lookAhead(exclusions: .none)
        let after = VoiceOverHears(in: pane.view, size: size)

        #expect(before.dimmedButtons.contains(button) && !before.values.contains { $0.contains(command) })
        #expect(!after.dimmedButtons.contains(button) && after.values.contains { $0.contains(command) })
        // Other rows of the page say it too, each until its own check ends.
        let ofItsRow = before.inOrder.drop { $0 != button }
        #expect(!ofItsRow.isEmpty && !ofItsRow.contains(String(localized: "Checking…")))
    }
}
