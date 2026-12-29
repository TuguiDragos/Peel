import Darwin
import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct HomebrewChoiceTests {
    private func program(
        _ path: String, in directory: borrowing TemporaryDirectory, mode: mode_t = 0o755
    ) throws -> URL {
        let url = try directory.file(path)
        chmod(url.path(percentEncoded: false), mode)
        return url
    }

    @Test func takesOnlyARunnableBrewOfThisAccount() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/brew/bin/brew", in: directory)

        #expect(HomebrewChoice.refusal(of: brew) == nil)
        #expect(HomebrewChoice.refusal(of: try program("opt/brew/bin/python3", in: directory)) == .notBrew)
        #expect(HomebrewChoice.refusal(of: try program("plain/brew", in: directory, mode: 0o644)) == .notAProgram)
        #expect(HomebrewChoice.refusal(of: try directory.directory("folder/brew")) == .notAProgram)
        #expect(HomebrewChoice.refusal(of: directory.url.appending(path: "gone/bin/brew")) == .missing)
        #expect(HomebrewChoice.refusal(of: try program("open/brew", in: directory, mode: 0o757)) == .writableByEveryone)
        #expect(HomebrewChoice.refusal(of: brew, user: getuid() + 1) == .ownedByAnotherAccount(owner: NSUserName()))
    }

    @Test func takesTheUsualPlaceWhoseLinkLeadsToTheBrewChosen() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("usr/local/Homebrew/bin/brew", in: directory)
        let usual = directory.url.appending(path: "usr/local/bin/brew")
        try directory.directory("usr/local/bin")
        try FileManager.default.createSymbolicLink(
            atPath: usual.path(percentEncoded: false), withDestinationPath: "../Homebrew/bin/brew"
        )
        let elsewhere = try program("opt/other/bin/brew", in: directory)

        #expect(HomebrewChoice.asChosen(brew, usualPlaces: [usual]) == usual)
        #expect(HomebrewChoice.asChosen(elsewhere, usualPlaces: [usual]) == elsewhere)
    }

    @Test func keepsTheChoiceUntilItIsForgotten() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/brew/bin/brew", in: directory)
        let choice = HomebrewChoice(url: directory.url.appending(path: "Peel/homebrew.json"))

        #expect(choice.load() == nil)
        #expect(choice.save(brew) == nil)
        #expect(choice.load()?.path(percentEncoded: false) == brew.path(percentEncoded: false))
        #expect(choice.save(nil) == nil)
        #expect(choice.load() == nil)
    }

    @Test(.permissionsHold) func saysWhyTheChoiceCouldNotBeSaved() throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.directory("Peel")
        try directory.setPermissions(0o500, of: folder)
        defer { try? directory.setPermissions(0o755, of: folder) }

        let refusedWrite = SystemError(domain: NSCocoaErrorDomain, code: NSFileWriteNoPermissionError)
        #expect(HomebrewChoice(url: folder.appending(path: "homebrew.json")).save(nil) == .failed(refusedWrite))
    }

    @Test func runsNoOtherBrewWhileTheChosenOneCannotRun() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/brew/bin/brew", in: directory)
        let choice = HomebrewChoice(url: directory.url.appending(path: "homebrew.json"))
        #expect(choice.save(brew) == nil)

        chmod(brew.path(percentEncoded: false), 0o644)

        #expect(choice.load()?.path(percentEncoded: false) == brew.path(percentEncoded: false))
        let unrunnable = HomebrewChoice.Unrunnable(brew: brew, refusal: .notAProgram)
        #expect(Homebrew.brew(choice.reading()) == Homebrew.BrewToRun(isChosen: true, unrunnableChoice: unrunnable))
    }

    @Test func saysThatTheDiskOfTheChosenBrewDidNotAnswerRatherThanWaitForIt() async throws {
        let directory = try TemporaryDirectory()
        let brew = try program("nas/brew/bin/brew", in: directory)
        let nas = directory.url.appending(path: "nas")
        let file = directory.url.appending(path: "Peel/homebrew.json")
        #expect(HomebrewChoice(url: file).save(brew) == nil)
        let silent = HomebrewChoice.Unrunnable(brew: brew, refusal: .diskDidNotAnswer)

        await HomebrewChoice.$standIn.withValue(file) {
            await UnansweringDisk.mounted(at: [nas]) {
                let runs = Homebrew.BrewToRun(executable: brew, isChosen: true)
                #expect(Homebrew.brewAtOnce() == runs, "its disk is not asked")
                #expect(await Homebrew.brewToRun() == Homebrew.BrewToRun(isChosen: true, unrunnableChoice: silent))
                let canceled = Task {
                    withUnsafeCurrentTask { $0?.cancel() }
                    return await Homebrew.brewToRun()
                }
                #expect(await canceled.value == nil, "a stopped look learned nothing")
                #expect(Homebrew.executableURL == nil)
                #expect(Homebrew.leavesChangesToTerminal, "the choice alone says so")
                #expect(Homebrew.brew(.nothingChosen, usualPlaces: [brew]) == Homebrew.BrewToRun(refused: silent))
            }
            await UnansweringDisk.mounted(at: [nas], while: { false }) {
                #expect(await Homebrew.brewToRun() == Homebrew.BrewToRun(executable: brew, isChosen: true))
            }
        }
    }

    @Test func theFormulaeOfAHomebrewThatCannotRunNowAreNotKnown() async throws {
        let directory = try TemporaryDirectory()
        try directory.directory("opt/brew/Cellar/exampletool/1.0")
        let answer = "#!/bin/sh\necho \"${0%/bin/brew}/Cellar\"\n"
        let brew = try directory.file("opt/brew/bin/brew", contents: Data(answer.utf8))
        let path = brew.path(percentEncoded: false)
        let choice = HomebrewChoice(url: directory.url.appending(path: "Peel/homebrew.json"))
        func formulae(once permissions: Int) async throws -> Set<String>? {
            try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: path)
            return await HomebrewChoice.$standIn.withValue(choice.url) { await Homebrew.installedFormulae() }
        }
        #expect(choice.save(brew) == nil)
        #expect(try await formulae(once: 0o755) == ["exampletool"])

        #expect(try await formulae(once: 0o777) == nil, "anyone can change it")
        #expect(try await formulae(once: 0o644) == nil, "it is no program now")
        try Data("{".utf8).write(to: choice.url)
        #expect(try await formulae(once: 0o755) == nil, "which one was chosen cannot be read")
    }

    @Test func looksIntoNoCaskroomOnADiskThatDoesNotAnswer() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.directory("Applications/Peel.app")
        let chosen = try program("nas/brew/bin/brew", in: directory)
        try install(app, as: "peel", in: directory.url.appending(path: "nas/brew/Caskroom"))
        let found = {
            [
                Homebrew.brew(holding: "peel", chosen: chosen, root: directory.url),
                Homebrew.origin(of: app, chosen: chosen, root: directory.url)?.brew,
            ]
        }

        #expect(UnansweringDisk.mounted(at: [directory.url.appending(path: "nas")], found) == [nil, nil])
        #expect(found() == [chosen, chosen])
    }

    @Test(arguments: ["{", "", "[\"/opt/brew/bin/brew\"]", "42"])
    func aChoiceThatCannotBeReadRunsNoBrewUntilItIsChosenAgain(text: String) throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/brew/bin/brew", in: directory)
        let usual = try program("opt/homebrew/bin/brew", in: directory)
        let file = try directory.file("Peel/homebrew.json", contents: Data(text.utf8))
        let choice = HomebrewChoice(url: file)

        #expect(choice.reading() == .unreadable)
        #expect(choice.load() == nil)
        let unread = HomebrewChoice.Unrunnable(brew: nil, refusal: .unreadable)
        #expect(
            Homebrew.brew(choice.reading(), usualPlaces: [usual])
                == Homebrew.BrewToRun(isChosen: true, unrunnableChoice: unread)
        )
        #expect(Homebrew.brew(holding: "another-app", chosen: choice.load(), root: directory.url) == nil)

        #expect(choice.save(brew) == nil)
        #expect(choice.load()?.path(percentEncoded: false) == brew.path(percentEncoded: false))
        #expect(DamagedFile.copies(of: file)?.count == 1)
    }

    @Test func noChoiceAndUsingTheUsualPlacesAreNotAChoiceThatCannotBeRead() throws {
        let directory = try TemporaryDirectory()
        let usual = try program("opt/homebrew/bin/brew", in: directory)
        let choice = HomebrewChoice(url: directory.url.appending(path: "Peel/homebrew.json"))

        #expect(choice.reading() == .nothingChosen)
        #expect(choice.save(nil) == nil)
        #expect(choice.reading() == .nothingChosen)
        #expect(Homebrew.brew(choice.reading(), usualPlaces: [usual]) == Homebrew.BrewToRun(executable: usual))
    }

    @Test func runsABrewInAUsualPlaceOnlyByTheRuleAChosenOneFollows() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/homebrew/bin/brew", in: directory)
        let missing = directory.url.appending(path: "usr/local/bin/brew")

        #expect(Homebrew.brew(.nothingChosen, usualPlaces: [missing]) == Homebrew.BrewToRun())
        #expect(Homebrew.brew(.nothingChosen, usualPlaces: [missing, brew]) == Homebrew.BrewToRun(executable: brew))

        let anothers = { (place: URL) in HomebrewChoice.refusal(of: place, user: getuid() + 1) }
        let refused = HomebrewChoice.Unrunnable(brew: brew, refusal: .ownedByAnotherAccount(owner: NSUserName()))
        #expect(
            Homebrew.brew(.nothingChosen, usualPlaces: [missing, brew], refusal: anothers)
                == Homebrew.BrewToRun(refused: refused)
        )
        #expect(
            Homebrew.brew(.chosen(brew), usualPlaces: [missing, brew], refusal: anothers)
                == Homebrew.BrewToRun(isChosen: true, unrunnableChoice: refused)
        )
    }

    @Test func namesInACommandForTerminalOnlyABrewPeelWouldRun() throws {
        let directory = try TemporaryDirectory()
        let chosen = try program("opt/brew/bin/brew", in: directory)
        let usual = try program("usr/local/bin/brew", in: directory)
        for prefix in ["opt/brew", "opt/homebrew", "usr/local"] {
            try directory.file("\(prefix)/Caskroom/flox/\(definition(of: "flox"))")
        }
        let named = { Homebrew.brew(holding: "flox", chosen: chosen, root: directory.url) }

        #expect(named() == chosen)
        chmod(chosen.path(percentEncoded: false), 0o757)
        #expect(named() == usual, "anyone on the Mac could change the one chosen, and the first usual one is not there")
        chmod(usual.path(percentEncoded: false), 0o777)
        #expect(named() == nil)
    }

    @Test func tellsFromTheirCaskroomsWhichHomebrewInstalledACask() throws {
        let directory = try TemporaryDirectory()
        for prefix in ["opt/homebrew", "usr/local"] { _ = try program("\(prefix)/bin/brew", in: directory) }
        try directory.file("opt/homebrew/Caskroom/git-credential-manager/\(definition(of: "git-credential-manager"))")
        try directory.file("usr/local/Caskroom/another-app/\(definition(of: "another-app"))")
        try directory.directory("opt/homebrew/Caskroom/another-app/2.0")
        let brew = { (cask: String) in Homebrew.brew(holding: cask, chosen: nil, root: directory.url) }
        #expect(brew("git-credential-manager") == directory.url.appending(path: "opt/homebrew/bin/brew"))
        #expect(brew("another-app") == directory.url.appending(path: "usr/local/bin/brew"))
        #expect(brew("a-third-app") == nil)
    }

    @Test func knowsTheHomebrewThatInstalledAnAppByTheLinkItLeavesInItsPlace() throws {
        let directory = try TemporaryDirectory()
        let folder = directory.url
        func origin(_ app: URL, _ chosen: URL?) -> Homebrew.Origin? {
            Homebrew.origin(of: app, chosen: chosen, root: folder)
        }
        let usual = try directory.directory("Applications/Peel.app")
        let elsewhere = try directory.directory("home/Apps/Peel.app")
        for prefix in ["opt/homebrew", "usr/local", "opt/brew"] {
            try directory.directory("\(prefix)/Caskroom/another-app/2.0")
        }
        let second = try program("usr/local/bin/brew", in: directory)
        #expect(origin(usual, nil) == nil)

        // Without its `brew`, a Caskroom is only a folder that was left behind.
        try install(usual, as: "peel", in: folder.appending(path: "opt/homebrew/Caskroom"))
        #expect(origin(usual, nil) == nil)

        try install(usual, as: "peel", in: folder.appending(path: "usr/local/Caskroom"))
        #expect(origin(usual, nil) == Homebrew.Origin(brew: second, token: "peel"))
        #expect(origin(elsewhere, nil) == nil)

        let chosen = try program("opt/brew/bin/brew", in: directory)
        try install(elsewhere, as: "peel-elsewhere", in: folder.appending(path: "opt/brew/Caskroom"))
        #expect(origin(elsewhere, nil) == nil)
        #expect(origin(elsewhere, chosen) == Homebrew.Origin(brew: chosen, token: "peel-elsewhere"))
        #expect(origin(usual, chosen) == Homebrew.Origin(brew: second, token: "peel"))
    }

    /// `Caskroom.cask_installed_caskfile` reads the newest folder of a cask's metadata and no other.
    @Test func aLinkWithoutTheDefinitionHomebrewKnowsACaskByIsNoInstalledCask() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/homebrew/bin/brew", in: directory)
        let app = try directory.directory("Applications/Peel.app")
        let caskroom = directory.url.appending(path: "opt/homebrew/Caskroom")
        try install(app, as: "peel", in: caskroom)
        let found = {
            [
                Homebrew.origin(of: app, chosen: nil, root: directory.url)?.brew,
                Homebrew.brew(holding: "peel", chosen: nil, root: directory.url),
            ]
        }
        #expect(found() == [brew, brew])

        try directory.directory("opt/homebrew/Caskroom/peel/.metadata/1.4.2/20261228090000.000/Casks")
        #expect(found() == [nil, nil], "an upgrade that never finished left only its folder")

        try directory.file("opt/homebrew/Caskroom/peel/.metadata/1.4.2/20261228090000.000/Casks/peel.internal.json")
        #expect(found() == [brew, brew])

        try FileManager.default.createSymbolicLink(
            at: caskroom.appending(path: "a-name-before"), withDestinationURL: caskroom.appending(path: "peel")
        )
        #expect(Homebrew.origin(of: app, chosen: nil, root: directory.url)?.token == "peel")
    }

    private func definition(of cask: String) -> String { ".metadata/1.4.1/20261128090000.000/Casks/\(cask).json" }

    /// What `brew install --cask` leaves in the Caskroom: a link in place of the app, and the definition of the cask.
    private func install(_ app: URL, as cask: String, in caskroom: URL) throws {
        let version = caskroom.appending(path: "\(cask)/1.4.1")
        let definition = caskroom.appending(path: "\(cask)/\(definition(of: cask))")
        for folder in [version, definition.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data().write(to: definition)
        try FileManager.default.createSymbolicLink(at: version.appending(path: "Peel.app"), withDestinationURL: app)
    }

    @Test func runsTheChosenBrewAndFindsItsOwnPrograms() throws {
        let directory = try TemporaryDirectory()
        let brew = try program("opt/brew/bin/brew", in: directory)
        let prefix = directory.url.appending(path: "opt/brew").path(percentEncoded: false)
        let standard = URL(filePath: "/opt/homebrew/bin/brew")

        #expect(Homebrew.brew(.chosen(brew)) == Homebrew.BrewToRun(executable: brew, isChosen: true))
        let path = try #require(Homebrew.environment(autoUpdate: false, executable: brew)["PATH"])
        #expect(path.hasPrefix("\(prefix)/bin:\(prefix)/sbin:"))
        let usual = Homebrew.environment(autoUpdate: false)["PATH"]
        #expect(Homebrew.environment(autoUpdate: false, executable: standard)["PATH"] == usual)
    }

    @Test func runsTheHomebrewInUsrLocalThroughRosettaOnAppleSilicon() {
        let intel = URL(filePath: "/usr/local/bin/brew")
        let expected = ["-x86_64", "/usr/local/bin/brew", "--version"]

        let translated = Homebrew.launch(of: intel, ["--version"], isAppleSilicon: true, hasRosetta: true)
        #expect(translated.program == "/usr/bin/arch")
        #expect(translated.arguments == expected)
        for (brew, isAppleSilicon, hasRosetta) in [
            (intel, false, false),
            (intel, true, false),
            (URL(filePath: "/opt/homebrew/bin/brew"), true, true),
            (URL(filePath: "/opt/brew/bin/brew"), true, true),
        ] {
            let plain = Homebrew.launch(of: brew, ["--version"], isAppleSilicon: isAppleSilicon, hasRosetta: hasRosetta)
            #expect(plain.program == brew.path(percentEncoded: false))
            #expect(plain.arguments == ["--version"])
        }
    }
}
