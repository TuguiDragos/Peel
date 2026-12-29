import Foundation
@testable import Peel
import PeelCore
import Testing

@MainActor
struct HomeBannerTests {
    @Test func eachStepSaysItsDeedThenWhatToDoAfterItsButton() {
        let fullDiskAccess = PermissionStep.turnOnFullDiskAccess
        #expect(fullDiskAccess.title.key == "Turn on Full Disk Access")
        #expect(fullDiskAccess.button?.key == "Open System Settings")
        for release in [PermissionStep.Release.macOS26, .macOS27] {
            #expect(fullDiskAccess.line(on: release)?.key == "In the list that opens, turn on Peel. If macOS asks, click %@.")
        }
        #expect(fullDiskAccess.line(on: .macOS27Point3)?.key == "Click %@ and turn on Peel, or add it with +.\nWhen macOS offers folders, click %@, then %@.")
        #expect(PermissionStep.fullDiskAccessStillOff.line(on: .macOS27Point3)?.key == "If you chose folders, Peel still cannot look in the Trash. Try again and click %@.")

        #expect(PermissionStep.allowTheHelper.line(on: .macOS26)?.key == "In the list that opens, turn on the switch beside Peel.")
        #expect(PermissionStep.allowTheHelper.line(on: .macOS27Point3)?.key == "In the list that opens, under %@, turn on the switch beside Peel.")
        #expect(PermissionStep.allowTheHelper.button?.key == "Open Login Items & Extensions")

        #expect(PermissionStep.installTheHelper(.administrator).line(on: .macOS26)?.key == "It moves what needs an administrator. macOS asks you to allow it once.")
        #expect(PermissionStep.installTheHelper(.peelAsks).line(on: .macOS26)?.key == "It moves what needs an administrator. Peel first asks for an administrator name and password.")
        #expect(PermissionStep.installTheHelper(.macOSAsks).line(on: .macOS27)?.key == "It moves what needs an administrator. macOS asks for an administrator name and password.")

        #expect(PermissionStep.reopenForFullDiskAccess.button?.key == "Reopen Peel")
        #expect(PermissionStep.appManagementRefused(app: "Editor").title.key == "macOS did not let Peel move %@")
        #expect(PermissionStep.appManagementRefused(app: nil).title.key == "macOS did not let Peel move an app")
        let homebrew = PermissionStep.homebrewRefused(app: "Editor"), refused = PermissionStep.appManagementRefused(app: nil)
        #expect(homebrew.title.key == "macOS did not let Homebrew change %@")
        #expect(PermissionStep.homebrewRefused(app: nil).title.key == "macOS did not let Homebrew change an app")
        #expect(homebrew.line(on: .macOS27)?.key == refused.line(on: .macOS26)?.key)
        #expect(homebrew.button?.key == refused.button?.key)
    }

    @Test func aNameMacOSShowsStandsWholeInEveryLineThatNamesIt() throws {
        let names = [
            MacOSName.quitAndReopen, MacOSName.bypassSystemProtections, MacOSName.turnOnFullDiskAccess,
            MacOSName.backgroundAppActivity, HomeModel.Permission.fullDiskAccess.title,
            HomeModel.Permission.appManagement.title,
        ]
        for name in names {
            #expect(!MacOSName.kept(name).contains(" "))
            #expect(MacOSName.spoken(MacOSName.kept(name)) == String(localized: name))
        }
        func line(_ step: PermissionStep, _ release: PermissionStep.Release) throws -> String {
            String(localized: try #require(step.line(on: release)))
        }
        let quit = MacOSName.kept(MacOSName.quitAndReopen)
        let bypass = MacOSName.kept(MacOSName.bypassSystemProtections)
        let fullDiskAccess = MacOSName.kept(HomeModel.Permission.fullDiskAccess.title)
        #expect(try line(.turnOnFullDiskAccess, .macOS26).contains(quit))
        #expect(try line(.appManagementRefused(app: nil), .macOS26).contains(quit))
        #expect(try line(.appManagementRefused(app: nil), .macOS26)
            .contains(MacOSName.kept(HomeModel.Permission.appManagement.title)))
        let foldersOffered = try line(.turnOnFullDiskAccess, .macOS27Point3)
        #expect(foldersOffered.contains(fullDiskAccess))
        #expect(foldersOffered.contains(bypass))
        #expect(foldersOffered.contains(MacOSName.kept(MacOSName.turnOnFullDiskAccess)))
        #expect(try line(.fullDiskAccessStillOff, .macOS27Point3).contains(bypass))
        #expect(try line(.reopenForFullDiskAccess, .macOS26).contains(fullDiskAccess))
        #expect(try line(.allowTheHelper, .macOS27Point3).contains(MacOSName.kept(MacOSName.backgroundAppActivity)))
    }

    @Test func aHelperStillWaitingSaysTheNextStepAndGivesTheCommandAfterARestart() {
        let still = PermissionStep.helperStillWaiting
        #expect(still.title.key == "The Peel helper is still waiting")
        #expect(still.line(on: .macOS26)?.key == "If the switch beside Peel is already on, restart your Mac.")
        #expect(still.button?.key == "Open Login Items & Extensions")
        #expect(still.isButtonQuiet)
        #expect(!PermissionStep.allowTheHelper.isButtonQuiet)
        #expect(still.command == nil)

        let administrator = PermissionStep.helperWaitingAfterARestart(isAdministrator: true)
        #expect(administrator.title.key == "Still waiting after a restart")
        #expect(administrator.line(on: .macOS26)?.key == "If the switch beside Peel is on, run the command below in Terminal, then restart.\nIt also turns on every background item you turned off.")
        #expect(administrator.button?.key == "Open Login Items & Extensions")
        #expect(administrator.isButtonQuiet)
        #expect(administrator.command == "sudo sfltool resetbtm")
        let standard = PermissionStep.helperWaitingAfterARestart(isAdministrator: false)
        #expect(standard.line(on: .macOS27Point3)?.key == "If the switch beside Peel is on, run the command below in Terminal, enter an administrator name and password, then restart.\nIt also turns on every background item you turned off.")
        #expect(standard.command == "sfltool resetbtm")
    }

    /// A switch left off and one macOS does not follow read alike (`SMAppService.h`).
    @Test func aSwitchLeftOffStillLeadsToItAfterARestart() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let status = StatusOfAHelper(.requiresApproval)
        func opened(_ frontmost: FrontmostApp, in start: String) -> HomeModel {
            HomeModel(
                helper: status.helper(), defaults: madeUp.defaults, frontmost: frontmost,
                readsFullDiskAccess: { .granted }, readsModelName: { nil }, start: start
            )
        }
        let frontmost = FrontmostApp(observing: false)
        let before = opened(frontmost, in: "one")
        await before.refresh()
        frontmost.note("com.apple.systempreferences")
        await before.refresh()

        let after = opened(FrontmostApp(observing: false), in: "two")
        await after.refresh()
        let step = try #require(after.step)
        #expect(step == .helperWaitingAfterARestart(isAdministrator: true))
        #expect(step.button != nil)
        #expect(String(localized: try #require(step.line(on: after.release))).hasPrefix("If the switch beside Peel is on"))
        #expect(after.action(for: .helper) == nil, "the card holds the button of its permission")
    }

    @Test func theCommandTurnsOnEveryBackgroundItemAsMacOSSays() throws {
        let table = URL(filePath: "/System/Library/Frameworks/CoreServices.framework/Frameworks/SharedFileList.framework/Resources/Localizable.loctable")
        let words = try #require(NSDictionary(contentsOf: table) as? [String: Any])
        let english = try #require(words["en"] as? [String: String])
        #expect(try #require(english["RESET_BTM_PROMPT"]).contains("enable all"))
    }

    @Test func aHelperStillWaitingClimbsFromSystemSettingsToARestartAndIsForgottenOnceAllowed() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let status = StatusOfAHelper(.requiresApproval)
        let frontmost = FrontmostApp(observing: false)
        let model = HomeModel(
            helper: status.helper(), defaults: madeUp.defaults, frontmost: frontmost,
            readsFullDiskAccess: { .granted }, readsModelName: { nil }, start: "one"
        )
        await model.refresh()
        #expect(model.step == .allowTheHelper)
        frontmost.note("com.apple.systempreferences")
        await model.refresh()
        #expect(model.step == .helperStillWaiting)

        func reopened(in start: String) async -> PermissionStep? {
            let model = HomeModel(
                helper: status.helper(), defaults: madeUp.defaults, frontmost: FrontmostApp(observing: false),
                readsFullDiskAccess: { .granted }, readsModelName: { nil }, start: start
            )
            await model.refresh()
            return model.step
        }
        #expect(await reopened(in: "one") == .helperStillWaiting)
        #expect(await reopened(in: "two") == .helperWaitingAfterARestart(isAdministrator: true))

        status.value = .enabled
        await model.refresh()
        #expect(model.step == nil)
        status.value = .requiresApproval
        #expect(await reopened(in: "two") == .allowTheHelper)
    }

    @Test func aStepWithNoButtonLeavesItsRowItsOwn() {
        #expect(PermissionStep.checkFullDiskAccess.title.key == "Check %@ in System Settings")
        #expect(PermissionStep.checkFullDiskAccess.line(on: .macOS27Point3) == nil)
        #expect(PermissionStep.checkFullDiskAccess.button == nil)
        #expect(PermissionStep.helperOfAnotherCopy.button == nil)
    }

    @Test func theRowTheCardIsAboutLeavesItsButtonToTheCard() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let off = home(.notAsking(), fullDiskAccess: .missing, defaults: madeUp.defaults)
        await off.refresh()
        #expect(off.step == .turnOnFullDiskAccess)
        #expect(off.action(for: .fullDiskAccess) == nil)
        #expect(off.action(for: .helper)?.key == "Install")
        #expect(off.needsAttention)

        let on = home(.notAsking(), fullDiskAccess: .granted, defaults: madeUp.defaults)
        await on.refresh()
        #expect(on.step == .installTheHelper(.administrator))
        #expect(on.action(for: .helper) == nil)

        let unknown = home(.answering(), fullDiskAccess: .unknown, defaults: madeUp.defaults)
        await unknown.refresh()
        #expect(unknown.step == .checkFullDiskAccess)
        #expect(unknown.action(for: .fullDiskAccess)?.key == "Open System Settings")
        #expect(!unknown.needsAttention)
    }

    @Test func aWaitingHelperIsAStepToTake() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let waiting = HelperModel(status: .requiresApproval, reading: {
            .init(status: .requiresApproval, isAdministrator: true, isResponding: nil, isRegisteredByAnotherCopy: false)
        })
        let model = home(waiting, fullDiskAccess: .granted, defaults: madeUp.defaults)
        await model.refresh()
        #expect(model.step == .allowTheHelper)
        #expect(model.needsAttention)
        #expect(model.action(for: .helper) == nil)
    }

    @Test func theStepAfterSystemSettingsIsTheOneOfTheReleaseHomeIsFor() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        frontmost.note("com.apple.systempreferences")
        for (release, step) in [
            (PermissionStep.Release.macOS26, PermissionStep.reopenForFullDiskAccess),
            (.macOS27, .turnOnFullDiskAccess), (.macOS27Point3, .fullDiskAccessStillOff),
        ] {
            let model = HomeModel(
                helper: .answering(), defaults: madeUp.defaults, frontmost: frontmost,
                readsFullDiskAccess: { .missing }, readsModelName: { nil }, release: release
            )
            await model.refresh()
            #expect(model.step == step)
        }
    }

    @Test func aVisitPeelAskedForSomethingElseLeavesFullDiskAccessToTurnOn() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        for release in [PermissionStep.Release.macOS26, .macOS27Point3] {
            let frontmost = FrontmostApp(observing: false)
            let model = HomeModel(
                helper: .answering(), defaults: madeUp.defaults, frontmost: frontmost,
                readsFullDiskAccess: { .missing }, readsModelName: { nil }, release: release
            )
            frontmost.peelOpens(.loginItems)
            frontmost.note("com.apple.systempreferences")
            await model.refresh()
            #expect(model.step == .turnOnFullDiskAccess)
        }
    }

    @Test func theRowKeepsTheWayToTheListWhileTheCardOffersToReopen() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        frontmost.note("com.apple.systempreferences")
        let model = HomeModel(
            helper: .answering(), defaults: madeUp.defaults, frontmost: frontmost,
            readsFullDiskAccess: { .missing }, readsModelName: { nil }, release: .macOS26
        )
        await model.refresh()
        #expect(model.step == .reopenForFullDiskAccess)
        #expect(model.action(for: .fullDiskAccess)?.key == "Open System Settings")
    }

    private func home(_ helper: HelperModel, fullDiskAccess: AccessState, defaults: UserDefaults) -> HomeModel {
        HomeModel(
            helper: helper, defaults: defaults, frontmost: FrontmostApp(observing: false),
            readsFullDiskAccess: { fullDiskAccess }, readsModelName: { nil }
        )
    }

    @Test func theCircledINotesSayWhatEachPermissionDoes() {
        #expect(HomeModel.Permission.fullDiskAccess.detail.key == "Lets Peel look inside the Trash and the private folders where apps keep their data. Without it, Peel cannot watch the Trash or find everything an app leaves behind.")
        #expect(HomeModel.Permission.helper.detail.key == "Moves the leftovers that sit in folders only an administrator can change. macOS asks you to approve it once, in Login Items & Extensions.")
        #expect(HomeModel.Permission.notifications.detail.key == "Tells you about app updates and Homebrew upgrades and, if you turn them on in Settings, about apps you move to the Trash and a disk that is almost full.")
    }
}
