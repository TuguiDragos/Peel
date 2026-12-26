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
        receipt: Bool = false
    ) -> IntelDetailView.Advice {
        IntelDetailView.advice(
            for: finding(kind, formula: formula, cask: cask, onPlugIns: onPlugIns), hasReceipt: receipt
        )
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
        #expect(advice(.driver).step.key == "Remove it with its software")
        #expect(advice(.app).step.key == "Remove it in Applications")
        #expect(advice(.app).why?.key == "There you see everything that goes with the app.")
        #expect(advice(.insideApp).step.key == "Comes with its app")
        #expect(advice(.plugin, onPlugIns: true).step.key == "Remove it in Plug-ins")
        #expect(advice(.plugin, onPlugIns: true).why == nil)
        #expect(advice(.plugin).step.key == "Remove it with its software")
        #expect(advice(.backgroundItem).why?.key == "Background Items moves only the file of the job, not the program it runs.")
        #expect(advice(.javaRuntime).step.key == "Remove it in Finder")
        #expect(advice(.javaRuntime, receipt: true).step.key == "Remove it in Package Receipts")
        #expect(advice(.javaRuntime, formula: "openjdk").step.key == "Remove it with Homebrew")
    }

    @Test func theOtherSentencesAreShorter() {
        #expect(IntelDetailView.rosettaChoiceAfterTheUpdate.key == "An app set to open using Rosetta before the update to macOS 27 now opens natively. To load this with Rosetta, select Open using Rosetta again in the Get Info window of the app that loads it.")
        #expect(IntelDetailView.intelBasedAppsList.key == "System Settings > General > About > Intel-based Apps lists the apps macOS 28 will not run. Peel also looks inside apps and at plug-ins and drivers.")
    }
}
