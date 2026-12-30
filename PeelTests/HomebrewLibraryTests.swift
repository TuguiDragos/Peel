import Foundation
import Observation
@testable import Peel
@testable import PeelCore
import Synchronization
import Testing

@Suite(.serialized) struct HomebrewLibraryTests {
    @Test func theEvidenceIsLookedForOnce() async {
        let homebrew = HomebrewLibrary()
        #expect(!homebrew.hasLookedForEvidence)

        await homebrew.loadKnownCasks(for: [])

        #expect(homebrew.hasLookedForEvidence)
    }

    @Test func aReadingAsksOnceWhatBrewShAnswersOnItsOwn() async throws {
        let brew = try StandInBrew()
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh(includingReclaimable: true) }

        #expect(homebrew.installation?.version == "7.0.0")
        #expect(homebrew.hasAnswered)
        let asked = try brew.asked()
        for question in ["--version", "--prefix", "--cellar", "--repository", "--cache", "--caskroom"] {
            #expect(asked.count { $0 == question } == 1, "\(question), in \(asked)")
        }
    }

    @Test func whatCleanUpWouldDeleteIsForgottenOnceOtherPackagesAreInstalled() async throws {
        let before = #"{"formulae":[{"name":"tide","installed":[{"version":"1.0","installed_on_request":true}],"versions":{"stable":"1.0"}}],"casks":[]}"#
        let brew = try StandInBrew(
            info: #"cat "$(dirname "$0")/../info.json""#,
            cleanup: "echo '==> This operation would free approximately 2GB of disk space.'"
                + "; echo '==> Would autoremove 1 unneeded formula:'; echo libtide"
        )
        defer { brew.goAway() }
        let answer = brew.folder.appending(path: "info.json")
        try Data(before.utf8).write(to: answer)
        let homebrew = HomebrewLibrary()
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh(includingReclaimable: true) }

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(homebrew.autoremovable == ["libtide"] && homebrew.reclaimable == 2_000_000_000, "nothing changed")

        try Data(before.replacingOccurrences(of: "1.0", with: "2.0").utf8).write(to: answer)
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(homebrew.autoremovable.isEmpty && homebrew.reclaimable == nil)
    }

    @Test(.untilItIsAHang) func aPageOpenedDuringTheReadingAtLaunchAsksWhatCleanUpDeletesAfterIt() async throws {
        let brew = try StandInBrew(
            info: #"waitFor "$(dirname "$0")/../open"; echo '{"formulae":[],"casks":[]}'"#,
            cleanup: "echo '==> Would autoremove 1 unneeded formula:'; echo libtide"
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()

        try await Homebrew.$standIn.withValue(brew.url) {
            let launch = Task { await homebrew.refresh() }
            try await until("the reading at launch is under way") { homebrew.scanRun.isWaitedFor }
            let page = Task { await homebrew.keepAskingWhatCleanUpDeletes() }
            defer { page.cancel() }
            try Data().write(to: brew.folder.appending(path: "open"))
            await launch.value

            try await until("the page asks") { homebrew.autoremovable == ["libtide"] }
        }
        #expect(try brew.asked().count { $0 == "cleanup" } == 1)
    }

    @Test(.untilItIsAHang) func aPageOpenedAgainAsksAgainWhatHomebrewDidNotAnswer() async throws {
        let brew = try StandInBrew(
            cleanup: #"[ -e "$(dirname "$0")/../answers" ] || exit 1; echo '==> Would autoremove 1 unneeded formula:'; echo libtide"#
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()

        try await Homebrew.$standIn.withValue(brew.url) {
            let first = Task { await homebrew.keepAskingWhatCleanUpDeletes() }
            try await until("the page has an answer") { homebrew.askedWhatCleanUpDeletes && !homebrew.scanRun.isRunning }
            first.cancel()
            await first.value
            #expect(homebrew.reclaimable == nil)
            try Data().write(to: brew.folder.appending(path: "answers"))

            let second = Task { await homebrew.keepAskingWhatCleanUpDeletes() }
            defer { second.cancel() }
            try await until("the page asks again") { homebrew.autoremovable == ["libtide"] }
        }
        #expect(try brew.asked().count { $0 == "cleanup" } == 2)
    }

    @Test func aFormulaHomebrewLeavesOutIsListedWithTheTapToTrust() async throws {
        let brew = try StandInBrew(
            tapInfo: #"echo '[{"name":"example/test","installed":true,"trusted":false}]'"#
        )
        defer { brew.goAway() }
        let keg = brew.folder.appending(path: "Cellar/tide/1.0", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: keg, withIntermediateDirectories: true)
        try Data(#"{"installed_on_request":true,"time":1,"source":{"tap":"example/test"}}"#.utf8)
            .write(to: keg.appending(path: "INSTALL_RECEIPT.json"))
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.formulae.map(\.name) == ["tide"])
        #expect(homebrew.formulae.first?.untrustedTap == "example/test")
        #expect(homebrew.outdated.isEmpty)
    }

    @Test func aPackageTheExclusionsKeepIsNeverUninstalledOrUpgraded() async throws {
        let installed = #"{"formulae":[],"casks":[{"token":"kept","installed":"1.0","version":"2.0","outdated":true,"artifacts":[{"uninstall":[{"quit":"org.example.kept"}]}]}]}"#
        let brew = try StandInBrew(info: "echo '\(installed)'")
        defer { brew.goAway() }
        var exclusions = Exclusions(bundleIdentifiers: ["org.example.kept"])
        let homebrew = HomebrewLibrary(exclusions: { exclusions })

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let package = try #require(homebrew.packages?.first { $0.name == "kept" })

        #expect(homebrew.exclusionRefusal(of: package)?.key == "Excluded in Settings")
        for command in [HomebrewLibrary.Command.uninstall(package.id), .upgrade(package.id)] {
            let result = await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(command) }
            #expect(result?.ending == .notRun)
        }
        let asked = try brew.asked()
        #expect(!asked.contains("uninstall") && !asked.contains("upgrade"), "asked \(asked)")

        exclusions = .none
        #expect(homebrew.exclusionRefusal(of: package) == nil)
        exclusions = .notYetRead
        #expect(homebrew.exclusionRefusal(of: package)?.key == "Checking…")
        exclusions = .unreadable(because: nil)
        #expect(homebrew.exclusionRefusal(of: package)?.key == "Exclusions can’t be read: see Settings")
    }

    @Test(arguments: [1, 0]) func onlyAFailedCommandTellsHomeOfAnAppThatAppManagementKept(status: Int) async throws {
        let installed = #"{"formulae":[],"casks":[{"token":"tide","installed":"1.0","version":"2.0","outdated":true,"artifacts":[]}]}"#
        let refusal = "Cannot upgrade '/Applications/Tide.app' because your terminal does not have App Management permissions."
        let brew = try StandInBrew(
            info: "echo '\(installed)'", config: "echo 'HOMEBREW_NO_INSTALL_CLEANUP: set'",
            upgrade: "echo \"\(refusal)\"; exit \(status)"
        )
        defer { brew.goAway() }
        var kept: [String] = []
        let homebrew = HomebrewLibrary(exclusions: { .none }, appManagementKept: { kept.append($0) })

        await Homebrew.$standIn.withValue(brew.url) {
            await homebrew.refresh()
            _ = await homebrew.run(.upgrade("cask/tide"))
        }

        #expect(homebrew.result?.output.contains(refusal) == true)
        #expect(homebrew.result?.keptApp == (status == 0 ? nil : "Tide"))
        #expect(kept == (status == 0 ? [] : ["Tide"]))
    }

    @Test func withTheChecksOffThePageShowsNoUpgradeNotEvenPeels() async throws {
        let installed = #"{"formulae":[{"name":"tool","installed":[{"version":"1.0","installed_on_request":true}],"versions":{"stable":"2.0"},"outdated":true,"dependencies":[]},{"name":"kept","installed":[{"version":"2.0","installed_on_request":true}],"versions":{"stable":"2.0"},"outdated":false,"dependencies":[]}],"casks":[{"token":"gone","installed":"1.0","version":"2.0","outdated":true,"artifacts":[{"uninstall":[{"pkgutil":"org.example.gone.pkg"}]}]},{"token":"peel","installed":"1.0","version":"2.0","outdated":true,"artifacts":[{"uninstall":[{"quit":"com.tuguidragos.Peel"}]}]}]}"#
        let brew = try StandInBrew(info: "echo '\(installed)'")
        defer { brew.goAway() }
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let homebrew = HomebrewLibrary(exclusions: { .none }, defaults: made.defaults)
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let names = { (packages: [HomebrewPackage]) in Set(packages.map(\.name)) }
        let tool = try #require(homebrew.packages?.first { $0.name == "tool" })
        let kept = try #require(homebrew.packages?.first { $0.name == "kept" })
        let hidden = { [tool, kept].filter(homebrew.hidesTheUpgrade).map(\.name) }
        #expect(names(homebrew.outdated) == ["tool", "gone", "peel"])
        #expect(homebrew.alreadyGone.isEmpty)
        #expect(homebrew.looked?.count == 3)
        #expect(homebrew.showsUpgrades && hidden().isEmpty)

        made.defaults.set(false, forKey: SettingsKey.checksForAppUpdates)

        #expect(homebrew.outdated.isEmpty)
        #expect(names(homebrew.alreadyGone) == ["gone"])
        #expect(homebrew.looked?.count == 0)
        #expect(!homebrew.showsUpgrades && hidden() == ["tool"])

        made.defaults.set(true, forKey: SettingsKey.checksForAppUpdates)
        #expect(names(homebrew.outdated) == ["tool", "gone", "peel"])
        #expect(homebrew.alreadyGone.isEmpty)
        #expect(homebrew.showsUpgrades && hidden().isEmpty)
    }

    @Test func aFormulaWhoseDependencyIsExcludedCanStillBeUninstalled() async throws {
        let installed = #"{"formulae":[{"name":"tool","installed":[{"version":"1.0","installed_on_request":true}],"versions":{"stable":"1.0"},"outdated":false,"dependencies":["dep"]},{"name":"dep","installed":[{"version":"1.0","installed_on_request":false}],"versions":{"stable":"2.0"},"outdated":true,"dependencies":[]}],"casks":[]}"#
        let brew = try StandInBrew(info: "echo '\(installed)'")
        defer { brew.goAway() }
        let dep = brew.folder.appending(path: "Cellar/dep", directoryHint: .isDirectory)
        let homebrew = HomebrewLibrary(exclusions: { Exclusions(paths: [dep]) })

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let tool = try #require(homebrew.packages?.first { $0.name == "tool" })

        #expect(homebrew.upgradeRefusal(of: tool) != nil)
        #expect(HomebrewDetailView.uninstallRefusal(of: tool, homebrew: homebrew, whoRemovesItsApps: []) == nil)
    }

    @Test func forgetLeavesACaskTheExclusionsKeep() {
        let kept = HomebrewPackage(name: "kept", kind: .cask, appTargets: ["/Applications/Kept.app"])
        let gone = HomebrewPackage(name: "gone", kind: .cask, appTargets: ["/Applications/Gone.app"])
        let homebrew = HomebrewLibrary(exclusions: { Exclusions(paths: [URL(filePath: "/Applications/Kept.app")]) })

        #expect(homebrew.forgettable([kept, gone]).map(\.name) == ["gone"])
    }

    @Test func aBrewOnASilentDiskIsNotAskedAtTheStartAndIsReadOnceItsDiskAnswers() async throws {
        let brew = try StandInBrew()
        defer { brew.goAway() }
        let choice = brew.folder.appending(path: "homebrew.json")
        try JSONEncoder().encode(brew.url.path(percentEncoded: false)).write(to: choice)
        let disk = MountTable.Mount(
            place: ("/private" + brew.folder.path(percentEncoded: false)).split(separator: "/").map(String.init),
            isTheAutomounters: false, isOnTheNetwork: true
        )
        let isSilent = Mutex(true)

        await HomebrewChoice.$standIn.withValue(choice) {
            await MountTable.$alsoMounted.withValue([disk]) {
                await SlowRead.$isSilent.withValue({ $0 == disk.path && isSilent.withLock { $0 } }) {
                    let homebrew = HomebrewLibrary()
                    #expect(homebrew.isInstalled && !homebrew.brew.isNotRun)

                    await homebrew.refresh()
                    #expect(homebrew.brew.unrunnableChoice?.refusal == .diskDidNotAnswer)
                    #expect(homebrew.packages == nil && homebrew.isOnThisMac)

                    isSilent.withLock { $0 = false }
                    await homebrew.checkInstalled()
                    #expect(homebrew.brew.executable == brew.url)
                    #expect(homebrew.hasAnswered && homebrew.leavesChangesToTerminal)
                }
            }
        }
    }

    @Test func thePageOffersASearchOnlyOnceABrewRuns() throws {
        let made = try MadeUpDefaults()
        defer { made.forget() }
        let choice = made.folder.appending(path: "homebrew.json")
        try JSONEncoder().encode("/org.example/bin/brew").write(to: choice)

        let none = HomebrewChoice.$standIn.withValue(choice) { HomebrewLibrary() }
        #expect(none.brew.unrunnableChoice?.refusal == .missing)
        #expect(!HomebrewList.offersSearch(in: none, defaults: made.defaults))

        let one = Homebrew.$standIn.withValue(URL(filePath: "/org.example/bin/brew")) { HomebrewLibrary() }
        #expect(HomebrewList.offersSearch(in: one, defaults: made.defaults), "its first reading is on its way")
    }

    @Test(.untilItIsAHang) func aLookThatOutlastsAnotherChoiceDoesNotBringTheOldBrewBack() async throws {
        let brew = try StandInBrew()
        defer { brew.goAway() }
        let old = Homebrew.BrewToRun(executable: URL(filePath: "/org.example/old/bin/brew"))
        let new = Homebrew.BrewToRun(executable: brew.url)
        let (asked, ask) = AsyncStream<CheckedContinuation<Homebrew.BrewToRun?, Never>>.makeStream()
        let homebrew = Homebrew.$standIn.withValue(old.executable) {
            HomebrewLibrary(lookingForBrew: { await withCheckedContinuation { ask.yield($0) } })
        }

        await Homebrew.$standIn.withValue(brew.url) {
            var looks = asked.makeAsyncIterator()
            let before = Task { await homebrew.checkInstalled() }
            let first = await looks.next()
            let after = Task { await homebrew.readAnotherBrew() }
            let second = await looks.next()

            first?.resume(returning: old)
            await before.value
            #expect(homebrew.brew == new)

            second?.resume(returning: new)
            await after.value
            #expect(homebrew.brew == new && homebrew.hasAnswered)
        }
    }

    @Test func aBrewThatDoesNotAnswerIsAReadingThatFailed() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(
            path: "PeelTests-brew-\(UUID().uuidString)", directoryHint: .isDirectory
        )
        let brew = folder.appending(path: "bin/brew")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: brew.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\necho 'Error: made up' >&2\nexit 1\n".utf8).write(to: brew)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: brew.path(percentEncoded: false)
        )
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(brew) { await homebrew.refresh() }

        #expect(!homebrew.needsDefinitions)
        #expect(homebrew.couldNotRead?.output?.contains("made up") == true && !homebrew.hasAnswered)
        #expect(homebrew.didNotAnswer)
        #expect(homebrew.count(of: .formula) == nil)

        let cleaned = await Homebrew.$standIn.withValue(brew) { await homebrew.run(.cleanup, showsResult: false) }
        #expect(cleaned?.ending == .notRun, "what it would delete is not known")
    }

    @Test func countsNothingWhereNothingIsInstalled() async throws {
        let brew = try StandInBrew()
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.hasAnswered && homebrew.packages == [])
        #expect(homebrew.count(of: .formula) == nil && homebrew.count(of: .cask) == nil)
    }

    @Test func aBrewThatOnlySaysWhichOneItIsHasAnswered() async throws {
        let brew = try StandInBrew(info: "echo 'Error: made up' >&2; exit 1")
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.couldNotRead != nil && !homebrew.didNotAnswer)
        #expect(homebrew.installation?.version == "7.0.0" && homebrew.count(of: .formula) == nil)
    }

    @Test func whatHomebrewSaidStaysWhenItNoLongerAnswers() async throws {
        let tide = #"{"formulae":[{"name":"tide","installed":[{"version":"1.0","installed_on_request":true}],"versions":{"stable":"1.0"}}],"casks":[]}"#
        let brew = try StandInBrew(info: "echo '\(tide)'")
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(homebrew.count(of: .formula) == 1)

        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: brew.url)
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.couldNotRead != nil && !homebrew.didNotAnswer)
        #expect(homebrew.installation?.version == "7.0.0" && homebrew.count(of: .formula) == 1)
    }

    @Test func saysWhoseHomebrewItIsWhileItsDefinitionsAreMissing() async throws {
        let brew = try StandInBrew(hasDefinitions: false)
        let path = brew.folder.path(percentEncoded: false)
        defer {
            _ = chmod(path, 0o755)
            brew.goAway()
        }
        #expect(chmod(path, 0o555) == 0)
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }

        #expect(homebrew.needsDefinitions)
        #expect(homebrew.installation?.version == "7.0.0")
        #expect(!homebrew.mayChange)
        #expect(
            homebrew.whyItCantChange(isAdministrator: true)?.command
                == "chmod u+w '\(PathPattern.comparablePath(of: brew.folder))'"
        )
    }

    @Test(.untilItIsAHang) func needsItsDefinitionsUntilWhatIsInstalledIsRead() async throws {
        let brew = try StandInBrew(
            hasDefinitions: false,
            info: #"waitWhile "$0.waits"; echo '{"formulae":[],"casks":[]}'"#
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary()
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        #expect(homebrew.needsDefinitions)

        let waits = brew.url.appendingPathExtension("waits")
        try Data().write(to: waits)
        try brew.bringDefinitions()
        let reading = Homebrew.$standIn.withValue(brew.url) { Task { await homebrew.refresh() } }
        try await until("Homebrew is asked what is installed") { (try? brew.asked().contains("info")) == true }
        #expect(homebrew.needsDefinitions && !homebrew.hasAnswered, "the page would say nothing is installed")

        try FileManager.default.removeItem(at: waits)
        await reading.value
        #expect(!homebrew.needsDefinitions && homebrew.hasAnswered)
    }

    @Test func oneBrewsFigureDoesNotOutliveTheChoiceOfAnother() async throws {
        let first = try StandInBrew(cleanup: "echo '==> This operation would free approximately 2GB of disk space.'")
        let second = try StandInBrew(cleanup: "exit 1")
        defer {
            first.goAway()
            second.goAway()
        }
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(first.url) { await homebrew.refresh(includingReclaimable: true) }
        #expect(homebrew.reclaimable == 2_000_000_000)
        await Homebrew.$standIn.withValue(second.url) { await homebrew.readAnotherBrew() }

        #expect(homebrew.reclaimable == nil)
    }

    @Test func oneBrewsPackagesAndSettingsDoNotOutliveTheChoiceOfAnother() async throws {
        let installed = #"{"formulae":[{"name":"node","installed":[{"version":"1.0"}],"versions":{"stable":"1.0"}}],"casks":[]}"#
        let first = try StandInBrew(info: "echo '\(installed)'")
        let second = try StandInBrew(hasDefinitions: false)
        defer {
            first.goAway()
            second.goAway()
        }
        let homebrew = HomebrewLibrary()

        await Homebrew.$standIn.withValue(first.url) { await homebrew.refresh() }
        #expect(homebrew.packages?.map(\.name) == ["node"])
        await Homebrew.$standIn.withValue(second.url) { await homebrew.readAnotherBrew() }

        #expect(homebrew.needsDefinitions)
        #expect(homebrew.packages?.isEmpty != false)
        let prefix = try #require(homebrew.installation?.prefix)
        #expect(PathPattern.comparablePath(of: prefix) == PathPattern.comparablePath(of: second.folder))
        #expect(homebrew.settingsFolders == Homebrew.settingsFolders(prefix: prefix))
    }

    @Test(.untilItIsAHang) func anUpgradeThePersonStopsEndsAsStopped() async throws {
        let waiting = FileManager.default.temporaryDirectory.appending(path: "PeelTests-wait-\(UUID().uuidString)")
        let path = waiting.path(percentEncoded: false)
        #expect(mkfifo(path, 0o600) == 0)
        defer {
            // Lets a `brew` the stop missed read the end of the pipe and end.
            let end = open(path, O_WRONLY | O_NONBLOCK)
            if end >= 0 { close(end) }
            unlink(path)
        }
        let outdated = #"{"formulae":[{"name":"tool","installed":[{"version":"1.0","installed_on_request":true}],"versions":{"stable":"2.0"},"outdated":true,"dependencies":[]}],"casks":[]}"#
        let brew = try StandInBrew(
            info: "echo '\(outdated)'", config: "echo 'HOMEBREW_NO_INSTALL_CLEANUP: set'",
            upgrade: "echo started; read -r line < '\(path)'"
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(exclusions: { .none })
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let tool = try #require(homebrew.packages?.first { $0.name == "tool" })

        let run = Task {
            await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.upgrade(tool.id), showsResult: false) }
        }
        while homebrew.progress?.contains("started") != true {
            await withCheckedContinuation { going in
                withObservationTracking { _ = homebrew.progress } onChange: { going.resume() }
            }
        }
        homebrew.stopUpgrade()

        #expect(await run.value?.ending == .stopped)
    }

    @Test func eachUpgradeSaysWhichAppsItChanges() async throws {
        func cask(_ name: String, _ version: String) -> String {
            #"{"token":"\#(name)","installed":"1.0","version":"\#(version)","outdated":\#(version != "1.0"),"artifacts":[]}"#
        }
        let casks = [cask("reef", "2.0"), cask("tide", "2.0"), cask("wave", "1.0")].joined(separator: ",")
        let brew = try StandInBrew(
            info: #"echo '{"formulae":[],"casks":[\#(casks)]}'"#, config: "echo 'HOMEBREW_NO_INSTALL_CLEANUP: set'"
        )
        defer { brew.goAway() }
        func app(_ name: String) -> InstalledApp {
            let url = URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory)
            return InstalledApp(url: url, bundleIdentifier: "org.example.\(name)", name: name)
        }
        var asked: [[String]] = []
        let homebrew = HomebrewLibrary(
            appsOfCask: { [app($0.name)] }, exclusions: { .none },
            whileUpgrading: { apps, work in
                asked.append(apps.map { $0.deletingPathExtension().lastPathComponent }.sorted())
                return await work()
            }
        )

        try await Homebrew.$standIn.withValue(brew.url) {
            await homebrew.refresh()
            let tide = try #require(homebrew.packages?.first { $0.name == "tide" })
            #expect(homebrew.appsBeingUpgraded.isEmpty)
            await homebrew.run(.upgrade(tide.id), showsResult: false)
            await homebrew.run(.upgradeAll, showsResult: false)
            await homebrew.run(.update, showsResult: false)
            #expect(homebrew.appsBeingUpgraded.isEmpty)
        }

        #expect(asked == [["tide"], ["reef", "tide"], []])
    }

    @Test func historyListsWhatACleanupDeletedAndNothingOfOneThatNeverRan() async throws {
        let brew = try StandInBrew(cleanup: "echo 'Removing: /opt/homebrew/Cellar/tool/1.0 (4 files, 12KB)'")
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer {
            brew.goAway()
            try? FileManager.default.removeItem(at: folder)
        }
        try FileManager.default.createDirectory(at: brew.folder.appending(path: "Cellar"), withIntermediateDirectories: true)
        let deletions = HomebrewDeletionLog(url: folder.appending(path: "homebrew-deletions.json"))

        let unread = HomebrewLibrary(exclusions: { .none }, deletions: deletions)
        let notRun = await Homebrew.$standIn.withValue(brew.url) { await unread.run(.cleanup, showsResult: false) }
        #expect(notRun?.ending == .notRun)
        #expect(await deletions.load().records == [])

        let homebrew = HomebrewLibrary(exclusions: { .none }, deletions: deletions)
        await Homebrew.$standIn.withValue(brew.url) { await homebrew.refresh() }
        let ran = await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.cleanup, showsResult: false) }

        #expect(ran?.ending == .finished)
        let records = try #require(await deletions.load().records)
        #expect(records.map(\.command) == ["cleanup"])
        #expect(records.first?.output.contains("Removing: /opt/homebrew/Cellar/tool/1.0") == true)
    }

    @Test func aCommandPeelNeverStartedSaysSo() async throws {
        let brew = try StandInBrew()
        defer { brew.goAway() }
        // Nothing is read yet, so Peel can't tell which formulae the exclusions cover and starts no cleanup.
        let homebrew = HomebrewLibrary()

        let result = await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.cleanup, showsResult: false) }

        #expect(result?.ending == .notRun)
    }

    @Test func namesInHistoryOnlyTheCasksWhoseRecordMoved() throws {
        let caskroom = URL(filePath: "/opt/homebrew/Caskroom", directoryHint: .isDirectory)
        let casks = ["alpha", "beta", "gamma"].map { HomebrewPackage(name: $0, kind: .cask).kept(inCaskroom: caskroom) }
        let folder = try #require(casks[0].caskroomFolder)
        let trashed = TrashedItem(originalURL: folder, trashedURL: URL(filePath: "/Users/me/.Trash/alpha"), date: .now)

        #expect(HomebrewLibrary.source(of: casks, after: TrashResult(trashed: [trashed])).source == "alpha")
        #expect(HomebrewLibrary.source(of: casks, after: TrashResult()).source == "alpha, beta, gamma")
    }

    @Test(.homebrewWithItsDefinitions) func readsHomebrewAgainOnceItCheckedForNewVersions() async {
        let homebrew = HomebrewLibrary()
        await homebrew.refresh()
        let read = homebrew.revision
        let checked = await homebrew.lastUpdateCheck()

        #expect(await !homebrew.readAgain(ifHomebrewCheckedAt: checked))
        #expect(homebrew.revision == read)
        #expect(await homebrew.readAgain(ifHomebrewCheckedAt: (checked ?? .now) + 1))
        #expect(homebrew.revision == read + 1)
    }

    @Test(.homebrewWithItsDefinitions) func homebrewsOwnWorkEndsBeforePeelReadsWhatItChanged() async {
        // Nothing is read yet, so Upgrade All finds nothing to upgrade and runs no `brew upgrade`.
        let homebrew = HomebrewLibrary()

        let seen = await shownWhenTheReadingStarts(of: homebrew) { await homebrew.run(.upgradeAll, showsResult: false) }

        #expect(seen?.progress == nil)
        #expect(seen?.command == nil)
        #expect(seen?.isReading == true)
        #expect(seen?.isBusy == true)
        #expect(homebrew.runningCommand == nil && !homebrew.isReadingWhatChanged && homebrew.progress == nil)
    }

    @Test(.homebrewWithItsDefinitions) func whatAnUpgradeQuitOpensAgainBeforeAQuitOfPeelCanEnd() async {
        // Nothing is read yet, so Upgrade All finds nothing to upgrade and runs no `brew upgrade`.
        let homebrew = HomebrewLibrary()
        var wasReading: Bool?

        await homebrew.run(.upgradeAll, showsResult: false, reopening: { wasReading = homebrew.isReadingWhatChanged })

        #expect(wasReading == false, "an answer to a quit goes out before Homebrew is read again")
    }

    @Test(.untilItIsAHang) func theAppPeelQuitOpensAgainWhenHomebrewRefusesTheUninstall() async throws {
        let brew = try StandInBrew(
            info: #"echo '{"formulae":[],"casks":[{"token":"tide","installed":"1.0","version":"1.0"}]}'"#,
            uninstall: "echo 'Error: Refusing to uninstall tide' >&2; exit 1"
        )
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(exclusions: { .none })
        var opened: [URL] = []

        try await Homebrew.$standIn.withValue(brew.url) {
            await homebrew.refresh()
            let tide = try #require(homebrew.packages?.first)
            homebrew.run(.uninstall(tide.id), afterQuitting: QuitBeforeHomebrew(reopening: [Bundle.main.bundleURL]) {
                opened.append($0)
            })
            try await until("Homebrew never answered", observing: { homebrew.result?.ending }) { $0 != nil }
        }

        #expect(homebrew.result?.succeeded == false)
        #expect(opened == [Bundle.main.bundleURL])
    }

    @Test func aCommandThatReplacesPeelIsToldAboveEveryPage() async throws {
        let program = try madeUpProgram()
        defer { try? FileManager.default.removeItem(atPath: program) }
        let brew = try StandInBrew(update: "rm '\(program)'; echo new > '\(program)'")
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(ownProgram: { OwnProgram(path: program) })

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.update) }

        #expect(homebrew.replacedPeel != nil)
        #expect(homebrew.result == nil)
    }

    @Test func aPageThatShowsItsOwnResultStillLeavesAReplacedPeelToTheWindow() async throws {
        let program = try madeUpProgram()
        defer { try? FileManager.default.removeItem(atPath: program) }
        let brew = try StandInBrew(update: "rm '\(program)'; echo new > '\(program)'")
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(ownProgram: { OwnProgram(path: program) })

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.update, showsResult: false) }

        #expect(homebrew.replacedPeel != nil)
    }

    @Test func aCommandThatLeavesPeelAloneShowsItsResultOnItsPage() async throws {
        let program = try madeUpProgram()
        defer { try? FileManager.default.removeItem(atPath: program) }
        let brew = try StandInBrew()
        defer { brew.goAway() }
        let homebrew = HomebrewLibrary(ownProgram: { OwnProgram(path: program) })

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.update) }

        #expect(homebrew.replacedPeel == nil)
        #expect(homebrew.result != nil)
    }

    @Test func aProgramReplacedBeforeTheCommandIsNotTheCommandsDoing() async throws {
        let program = try madeUpProgram()
        defer { try? FileManager.default.removeItem(atPath: program) }
        let brew = try StandInBrew()
        defer { brew.goAway() }
        try FileManager.default.removeItem(atPath: program)
        try Data("rebuilt".utf8).write(to: URL(filePath: program))
        let homebrew = HomebrewLibrary(ownProgram: { OwnProgram(path: program) })

        await Homebrew.$standIn.withValue(brew.url) { await homebrew.run(.update) }

        #expect(homebrew.replacedPeel == nil)
    }

    private func madeUpProgram() throws -> String {
        let url = FileManager.default.temporaryDirectory.appending(path: "PeelTests-program-\(UUID().uuidString)")
        try Data("old".utf8).write(to: url)
        return url.path(percentEncoded: false)
    }

    @Test(.homebrewWithItsDefinitions) func aReadingIsLeftForTheEndOfWhatHomebrewIsDoing() async {
        let homebrew = HomebrewLibrary()
        homebrew.runningCommand = .upgradeAll
        let before = homebrew.revision

        await homebrew.refresh()

        #expect(homebrew.revision == before)
    }

    @Test(.homebrewWithItsDefinitions) func forgetsMovesEndBeforePeelReadsWhatChanged() async {
        let homebrew = HomebrewLibrary(exclusions: { .none })
        // A made-up cask has no folder in the Caskroom, so nothing moves.
        let cask = HomebrewPackage(name: "org-example-gone", kind: .cask, installedVersion: "1.0")

        let seen = await shownWhenTheReadingStarts(of: homebrew) { _ = await homebrew.forget([cask]) { _ in } }

        #expect(seen?.forgetting.isEmpty == true)
        #expect(seen?.isReading == true)
        #expect(seen?.isBusy == true)
        #expect(!homebrew.isForgetting && !homebrew.isReadingWhatChanged)
    }

    private struct Shown {
        let progress: String?
        let command: HomebrewLibrary.Command?
        let forgetting: Set<HomebrewPackage.ID>
        let isReading: Bool
        let isBusy: Bool
    }

    @MainActor private final class Seen {
        var shown: Shown?
    }

    private func shownWhenTheReadingStarts(
        of homebrew: HomebrewLibrary,
        during work: () async -> Void
    ) async -> Shown? {
        let seen = Seen()
        withObservationTracking {
            _ = homebrew.isScanning
        } onChange: {
            MainActor.assumeIsolated {
                seen.shown = Shown(
                    progress: homebrew.progress, command: homebrew.commandHomebrewRuns,
                    forgetting: homebrew.casksBeingForgotten, isReading: homebrew.isReadingWhatChanged,
                    isBusy: homebrew.runningCommand != nil || homebrew.isForgetting
                )
            }
        }
        await work()
        return seen.shown
    }
}

extension Trait where Self == ConditionTrait {
    /// A test of this Mac's own Homebrew: a Mac without one, or without its definitions, reports it skipped.
    static var homebrewWithItsDefinitions: Self {
        .enabled("Homebrew is on this Mac with its own copy of its definitions") {
            guard Homebrew.executableURL != nil else { return false }
            return await Homebrew.hasLocalDefinitions()
        }
    }
}
