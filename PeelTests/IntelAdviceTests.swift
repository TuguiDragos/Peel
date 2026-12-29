import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct IntelAdviceTests {
    private static let usrLocal = URL(filePath: "/usr/local")

    private func finding(
        _ kind: IntelFinding.Kind, formula: String? = nil, cask: String? = nil, onPlugIns: Bool = false
    ) -> IntelFinding {
        IntelFinding(
            url: URL(filePath: "/usr/local/example"), kind: kind, name: "Example", owner: nil, size: 1,
            pluginCategory: onPlugIns ? .vst3 : nil, formula: formula.map { .init(name: $0, prefix: Self.usrLocal) },
            cask: cask.map { .init(token: $0, prefix: Self.usrLocal) }
        )
    }

    private func advice(
        _ kind: IntelFinding.Kind, formula: String? = nil, cask: String? = nil, onPlugIns: Bool = false,
        installer: IntelLibrary.Installer? = .noPackage, onAppleSilicon: Bool = true
    ) -> IntelDetailView.Advice {
        IntelDetailView.advice(
            for: finding(kind, formula: formula, cask: cask, onPlugIns: onPlugIns), installer: installer,
            onAppleSilicon: onAppleSilicon
        )
    }

    @Test(arguments: IntelFinding.Kind.allCases)
    func nothingIsToDoOnAnIntelMac(kind: IntelFinding.Kind) {
        let advice = advice(kind, onAppleSilicon: false)

        #expect(advice.step.key == "Nothing to do on this Mac")
        #expect(!advice.isToRemoveIt)
    }

    @Test func whatNothingLoadsIsToRemoveOnAnIntelMacToo() {
        var generator = finding(.plugin, onPlugIns: true)
        generator.noLongerLoaded = .quickLookGenerator

        let advice = IntelDetailView.advice(for: generator, installer: .noPackage, onAppleSilicon: false)

        #expect(advice.step.key == "To remove it, use Plug-ins")
    }

    @Test func anAppIsReplacedOrUpdatedBeforeItIsRemoved() {
        var universal = finding(.app)
        universal.prefersIntel = true
        let opensAsIntel = IntelDetailView.advice(for: universal, installer: .noPackage, onAppleSilicon: true)

        #expect(advice(.app).step.key == "Look for a version for Apple silicon")
        #expect(opensAsIntel.step.key == "Look for an update")
        #expect(!advice(.app).isToRemoveIt && !opensAsIntel.isToRemoveIt)
    }

    @Test func thePageOfHomebrewIsOfferedOnlyWhenItReadsTheOneThatHoldsIt() {
        let wget = HomebrewPackage(name: "wget", kind: .formula)
        let command = finding(.commandLineTool, formula: "wget")
        func page(_ prefix: String?, _ packages: [HomebrewPackage]?) -> HomebrewPackage.ID? {
            IntelDetailView.package(holding: command, among: packages, of: prefix.map { URL(filePath: $0) })
        }

        #expect(page("/usr/local/", [wget]) == wget.id)
        #expect(page("/opt/homebrew", [wget]) == nil, "the formula of the same name in the other Homebrew")
        #expect(page("/usr/local", [HomebrewPackage(name: "wget", kind: .cask)]) == nil)
        #expect(page("/usr/local", nil) == nil && page(nil, [wget]) == nil)
    }

    @Test func whatHomebrewInstalledNamesTheHomebrewThatHoldsIt() {
        let why = { (advice: IntelDetailView.Advice) in advice.why.map { String(localized: $0) } }

        #expect(why(advice(.commandLineTool, formula: "wget"))
            == "It goes when the Homebrew in /usr/local uninstalls the formula wget.")
        #expect(why(advice(.commandLineTool, cask: "inso"))
            == "It goes when the Homebrew in /usr/local uninstalls the cask inso.")
        #expect(why(advice(.javaRuntime, formula: "openjdk"))
            == "The Homebrew in /usr/local installed it with the formula openjdk, so uninstall that formula rather than moving the folder.")
    }

    @Test func eachFindingSaysTheStepWithWhyInItsNote() {
        #expect(advice(.commandLineTool, formula: "x").step.key == "Installed by Homebrew")
        #expect(advice(.driver).step.key == "To remove it, use the software it came with")
        #expect(advice(.insideApp).step.key == "Comes with its app")
        #expect(!advice(.insideApp).isToRemoveIt)
        #expect(advice(.plugin, onPlugIns: true).step.key == "To remove it, use Plug-ins")
        #expect(advice(.plugin, onPlugIns: true).why == nil)
        #expect(advice(.plugin).step.key == "To remove it, use the software it came with")
        #expect(advice(.backgroundItem).why?.key == "Background Items moves only the file of the job, not the program it runs.")
        #expect(advice(.javaRuntime).step.key == "To remove it, use Finder")
        #expect(advice(.javaRuntime).why?.key == "A Java runtime is its folder. Finder asks for an administrator password where needed, and can then delete it for good.")
        #expect(advice(.javaRuntime, installer: .package("org.example.jdk")).step.key == "To remove it, use Package Receipts")
        #expect(advice(.javaRuntime, formula: "openjdk").step.key == "To remove it, use Homebrew")
    }

    @Test func aJavaRuntimeIsGivenNoStepUntilItIsKnownWhatInstalledIt() {
        let asking = advice(.javaRuntime, installer: nil)
        let unanswered = advice(.javaRuntime, installer: .notKnown)

        #expect(asking.step.key == "Checking…" && asking.why == nil && !asking.isToRemoveIt)
        #expect(unanswered.step.key == "To remove it, use the software it came with")
        #expect(advice(.javaRuntime, formula: "openjdk", installer: nil).step.key == "To remove it, use Homebrew")
        #expect(advice(.javaRuntime, installer: nil, onAppleSilicon: false).step.key == "Nothing to do on this Mac")
        #expect(advice(.driver, installer: nil).step.key == advice(.driver).step.key)
    }

    @Test func theOtherSentencesAreShorter() {
        #expect(IntelDetailView.rosettaChoiceAfterTheUpdate.key == "An app set to open using Rosetta before the update to macOS 27 now opens natively. To load this with Rosetta, select Open using Rosetta again in the Get Info window of the app that loads it.")
        #expect(IntelDetailView.intelBasedAppsList.key == "System Settings > General > About > Intel-based Apps lists the apps macOS 28 will not run. Peel also looks inside apps and at plug-ins and drivers.")
    }
}
