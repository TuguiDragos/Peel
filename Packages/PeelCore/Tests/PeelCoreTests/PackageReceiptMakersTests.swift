import Foundation
@testable import PeelCore
import Synchronization
import Testing

struct PackageReceiptMakersTests {
    /// The receipt of `package`, which wrote the programs `teams` names, each signed by its team.
    private func receipt(
        _ package: String, in directory: borrowing TemporaryDirectory, signedBy teams: KeyValuePairs<String, String>,
        installed: [InstalledApp] = [], asked: @escaping @Sendable (URL) -> Void = { _ in }
    ) async throws -> PackageReceipt? {
        let volume = PathPattern.canonical(directory.url)
        for (name, _) in teams {
            try directory.setPermissions(0o755, of: directory.file("Library/\(package)/\(name)"))
        }
        let listing = ([package] + teams.map { "\(package)/\($0.key)" }).joined(separator: "\n")
        let signers = Dictionary(uniqueKeysWithValues: teams.map { ($0.key, $0.value) })
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages(package)
            case "--pkg-info-plist":
                PkgutilAnswer.packageInfo(package, volume: volume.path(percentEncoded: false), location: "Library")
            case "--files": listing
            default: nil
            }
        }
        let scan = await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil,
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume),
            teamOf: { url in
                asked(url)
                return signers[url.lastPathComponent]
            },
            installedApps: { installed }
        )
        return scan.receipts.first
    }

    @Test func aPackageOfAProductWhoseAppsLeftNamesItsMakersStep() async throws {
        let directory = try TemporaryDirectory()

        let found = try await receipt(
            "com.box.desktop.installer", in: directory, signedBy: ["helper": "ABCDE12345", "agentd": "M683GB7CPW"]
        )

        #expect(found?.makersUninstaller?.maker == "Box")
        #expect(found?.makersUninstaller?.step == .fromTheMakersPage)
    }

    @Test func bitdefendersAgentPackageIsBitdefenders() async throws {
        let directory = try TemporaryDirectory()

        let found = try await receipt("com.bitdefender.agent", in: directory, signedBy: ["bdagentd": "GUNFMW623Y"])

        #expect(found?.makersUninstaller?.maker == "Bitdefender")
    }

    @Test func aPackageNamesNoStepWhileAnAppOfItsProductIsInstalled() async throws {
        func found(beside identifier: String) async throws -> PackageReceipt? {
            let directory = try TemporaryDirectory()
            let app = InstalledApp(
                url: URL(filePath: "/Applications/Box.app"), bundleIdentifier: identifier, name: "Box",
                teamIdentifier: "M683GB7CPW"
            )
            return try await receipt(
                "com.box.desktop.installer", in: directory, signedBy: ["agentd": "M683GB7CPW"], installed: [app]
            )
        }

        let besideItsApp = try await found(beside: "com.box.desktop")
        let besideAnotherProduct = try await found(beside: "com.box.tools")

        #expect(besideItsApp != nil)
        #expect(besideItsApp?.makersUninstaller == nil)
        #expect(besideAnotherProduct?.makersUninstaller?.maker == "Box")
    }

    /// The receipt of `package`, which wrote only the files of launchd jobs, by label, each with the program it starts.
    private func receipt(
        _ package: String, ofJobs jobs: KeyValuePairs<String, String>, signedBy team: String,
        installed: [InstalledApp], asked: @escaping @Sendable (URL) -> Void = { _ in }
    ) async throws -> PackageReceipt? {
        let directory = try TemporaryDirectory()
        let volume = PathPattern.canonical(directory.url)
        let files = jobs.map { "Library/LaunchDaemons/\($0.key).plist" }
        for (job, file) in zip(jobs, files) {
            try directory.file(file, contents: PropertyListSerialization.data(
                fromPropertyList: ["Label": job.key, "ProgramArguments": [job.value]], format: .xml, options: 0
            ))
        }
        let listing = files.joined(separator: "\n")
        let pkgutil: PackageReceipts.Pkgutil = { arguments in
            switch arguments.first {
            case "--pkgs-plist": PkgutilAnswer.packages(package)
            case "--pkg-info-plist":
                PkgutilAnswer.packageInfo(package, volume: volume.path(percentEncoded: false), location: "/")
            case "--files": listing
            default: nil
            }
        }
        return await PackageReceipts.list(
            exclusions: .none, pkgutil: pkgutil,
            environment: SearchEnvironment(homeDirectory: volume.appending(path: "home"), rootDirectory: volume),
            teamOf: { asked($0); return team }, installedApps: { installed }
        ).receipts.first
    }

    private static let munki = InstalledApp(
        url: URL(filePath: "/Applications/Managed Software Center.app"),
        bundleIdentifier: "com.googlecode.munki.ManagedSoftwareCenter", name: "Managed Software Center",
        teamIdentifier: "T4SK8ZXCXG"
    )
    private static let iLok = InstalledApp(
        url: URL(filePath: "/Applications/iLok License Manager.app"),
        bundleIdentifier: "com.paceap.eden.iLokLicenseManager", name: "iLok License Manager",
        teamIdentifier: "TFZ8226T6X"
    )

    @Test("The jobs of an agent are left to the organization, whichever package put them", arguments: [true, false])
    func theJobsOfAnAgentAreLeftToTheOrganization(isItsAppThere: Bool) async throws {
        let found = try await receipt(
            "com.googlecode.munki.launchd",
            ofJobs: [
                "com.googlecode.munki.logouthelper": "/usr/local/munki/logouthelper",
                "com.googlecode.munki.managedsoftwareupdate-check": "/usr/local/munki/supervisor",
            ],
            signedBy: "T4SK8ZXCXG", installed: isItsAppThere ? [Self.munki] : []
        )

        let agent = try #require(ManagedAgent.of(team: "T4SK8ZXCXG", identifier: "com.googlecode.munki"))
        #expect(found?.items.count == 2)
        #expect(found?.items.allSatisfy { $0.removedElsewhere == .byYourOrganization(agent) } == true)
        #expect(found?.selectableRows(canUseHelper: true).selectable.isEmpty == true)
    }

    @Test func thePartsOfAnInstalledAppAreLeftToItsMakerWhicheverPackagePutThem() async throws {
        let directory = try TemporaryDirectory()
        let part = "com.paceap.pkg.eden.activationexperience"
        let rule = try #require(Self.iLok.removedElsewhere)

        let itsPackage = try await receipt(part, in: directory, signedBy: ["agentd": "TFZ8226T6X"], installed: [Self.iLok])
        #expect(itsPackage?.items.allSatisfy { $0.removedElsewhere == rule } == true)
        #expect(itsPackage?.selectableRows(canUseHelper: true).selectable.isEmpty == true)

        let another = try TemporaryDirectory()
        let ofAnotherTeam = try await receipt(
            part, in: another, signedBy: ["agentd": "ABCDE12345"], installed: [Self.iLok]
        )
        #expect(ofAnotherTeam?.selectableRows(canUseHelper: true).selectable.isEmpty == false)
    }

    @Test func aJobInAPackageNamedForNoMakerFollowsTheRuleOfItsOwnProduct() async throws {
        let jobs: KeyValuePairs = [
            "com.paceap.eden.licensed.agent": "/Library/PrivilegedHelperTools/licenseDaemon.app/Contents/MacOS/licenseDaemon",
            "org.example.sync": "/usr/local/example/sync",
        ]
        let asked = Mutex(0)
        let found = try await receipt(
            "org.example.plugins", ofJobs: jobs, signedBy: "TFZ8226T6X", installed: [Self.iLok]
        ) { _ in asked.withLock { $0 += 1 } }

        let free = try #require(found?.selectableRows(canUseHelper: true).selectable)
        #expect(free.map(\.lastPathComponent) == ["org.example.sync.plist"])
        #expect(asked.withLock { $0 } == 1, "only a name a maker gives has its program's signature read")
    }

    @Test func aPackageNamedLikeAProductIsNotItsWithoutItsMakersSignature() async throws {
        let directory = try TemporaryDirectory()

        let found = try await receipt("com.box.desktop.installer", in: directory, signedBy: ["agentd": "ABCDE12345"])

        #expect(found != nil)
        #expect(found?.makersUninstaller == nil)
    }

    @Test func whatOnlyAnAdministratorMovesIsLeftToTheMakersStep() throws {
        let item = PackageReceipt.Item(
            url: URL(filePath: "/Library/Box/agentd"), size: 16, requiresPrivileges: true, refusal: nil,
            heldBack: .beyondTheHelper, removedElsewhere: nil
        )
        var receipt = PackageReceipt(
            identifier: "com.box.desktop.installer", version: "1", installDate: nil, volume: URL(filePath: "/"),
            items: [item]
        )
        #expect(receipt.itemsLeftForAnAdministrator == [item])

        receipt.makersUninstaller = MakersUninstaller.ofWhatIsLeft(
            team: "M683GB7CPW", part: receipt.identifier, installed: []
        )

        #expect(receipt.makersUninstaller != nil)
        #expect(receipt.itemsLeftForAnAdministrator.isEmpty)
    }

    @Test func everyItemOfAProductWithNoAppIsLeftToItsMakersStep() async throws {
        let noApp = try TemporaryDirectory()
        let withAnApp = try TemporaryDirectory()

        let gcm = try await receipt(
            "com.microsoft.gitcredentialmanager", in: noApp, signedBy: ["git-credential-manager": "UBF8T346G9"]
        )
        let box = try await receipt("com.box.desktop.installer", in: withAnApp, signedBy: ["agentd": "M683GB7CPW"])
        let leftToItsMaker = gcm?.makersUninstaller.map(RemovedElsewhere.byItsMaker)

        #expect(leftToItsMaker != nil)
        #expect(gcm?.items.isEmpty == false)
        #expect(gcm?.items.allSatisfy { $0.removedElsewhere == leftToItsMaker } == true)
        #expect(gcm?.selectableRows(canUseHelper: true).selectable.isEmpty == true)
        #expect(box?.makersUninstaller != nil)
        #expect(box?.selectableRows(canUseHelper: true).selectable.isEmpty == false)
    }

    @Test func aPackageNoMakerNamesHasNoSignatureRead() async throws {
        let directory = try TemporaryDirectory()
        let asked = Mutex(0)

        let found = try await receipt("org.example.agent", in: directory, signedBy: ["agentd": "M683GB7CPW"]) { _ in
            asked.withLock { $0 += 1 }
        }

        #expect(found != nil)
        #expect(found?.makersUninstaller == nil)
        #expect(asked.withLock { $0 } == 0)
    }
}
