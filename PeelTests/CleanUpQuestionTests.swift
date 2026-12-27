import Foundation
@testable import Peel
import Testing

struct CleanUpQuestionTests {
    private let prefix = URL(filePath: "/opt/homebrew")

    @Test func theQuestionDescribesTheFormulaeOnceThenNamesThem() {
        let size = Int64(2_000_000_000)
        let formulae = ["alpha", "beta"]

        let warning = HomebrewList.cleanUpWarning(
            before: .cleanup, reclaimable: size, keepsDependencies: false, prefix: prefix, formulae: formulae
        )

        #expect(warning == [
            String(localized: "Homebrew deletes these for good: about \(size.byteCount) of downloads and old versions, and the formulae nothing needs anymore, which that figure leaves out. Nothing goes to the Trash, and History cannot put it back."),
            String(inflecting: "Homebrew would uninstall ^[\(formulae.count) formula](inflect: true) now: \(RemovalFailureAlert.listedFormulae(formulae))."),
            HomebrewList.prunes(prefix),
        ].joined(separator: "\n\n"))
    }

    @Test(arguments: [HomebrewLibrary.Command.cleanup, .clearOlderDownloads, .clearEveryDownload])
    func eachQuestionSaysThatFormulaeGoAndWhich(_ command: HomebrewLibrary.Command) {
        func asked(keepsDependencies: Bool, formulae: [String]) -> [String] {
            HomebrewList.cleanUpWarning(
                before: command, reclaimable: nil, keepsDependencies: keepsDependencies, prefix: prefix,
                formulae: formulae
            ).components(separatedBy: "\n\n")
        }

        let warning = asked(keepsDependencies: false, formulae: ["alpha", "beta"])
        #expect(warning[0].contains("the formulae nothing needs anymore"))
        #expect(warning[1].contains("alpha") && warning[1].contains("beta"))
        #expect(asked(keepsDependencies: true, formulae: []).allSatisfy { !$0.contains("formulae") })
    }

    @Test func theNoteNamesTheFirstFormulaeCountsTheOthersAndSaysHowToSeeThem() {
        let formulae = (1...200).map { "formula\($0)x" }

        let note = HomebrewList.cleanUpNote(
            keepsDependencies: false, prefix: nil, formulae: formulae, brew: "/opt/brew/bin/brew"
        )

        #expect(note.contains("formula4x") && !note.contains("formula5x") && !note.contains("formula200x"))
        #expect(note.hasSuffix("/opt/brew/bin/brew autoremove --dry-run"))
        #expect(!HomebrewList.uninstalls(["alpha"]).contains("autoremove"))
    }
}
