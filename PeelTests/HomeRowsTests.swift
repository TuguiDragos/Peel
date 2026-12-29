import Foundation
@testable import Peel
import PeelCore
import ServiceManagement
import SwiftUI
import Testing
import UserNotifications

@MainActor
struct HomeRowsTests {
    @Test func eachRequiredRowSaysItsStateInAFewWords() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let unread = home(helper(.requiresApproval), fullDiskAccess: .unknown, defaults: madeUp.defaults)
        await unread.refresh()
        #expect(unread.status(of: .fullDiskAccess) == "Could not check")
        #expect(unread.action(for: .fullDiskAccess) == "Open System Settings")
        #expect(unread.status(of: .helper) == "Waiting to be allowed")

        let administrator = home(helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults)
        await administrator.refresh()
        #expect(administrator.status(of: .helper) == "On")

        let notAnAdministrator = helper(.enabled, isAdministrator: false)
        let standard = home(notAnAdministrator, fullDiskAccess: .granted, defaults: madeUp.defaults)
        await standard.refresh()
        #expect(standard.status(of: .helper) == "On. Each use asks for an administrator.")
        #expect(standard.action(for: .helper) == nil)
    }

    @Test func appManagementAsksNothingUntilMacOSRefusesAMove() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let administrator = home(helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults)
        await administrator.refresh()
        #expect(administrator.status(of: .appManagement)
            == "Nothing to do now. Peel cannot see this switch until it uninstalls an app.")
        #expect(administrator.action(for: .appManagement) == nil)

        let notAnAdministrator = helper(.enabled, isAdministrator: false)
        let standard = home(notAnAdministrator, fullDiskAccess: .granted, defaults: madeUp.defaults)
        await standard.refresh()
        #expect(standard.status(of: .appManagement) == "Nothing to do. On this account the helper moves apps.")
        #expect(standard.action(for: .appManagement) == nil)

        let refused = home(helper(.enabled), fullDiskAccess: .missing, defaults: madeUp.defaults)
        await refused.refresh()
        refused.record(appManagement: .missing, refusedApp: "Editor")
        #expect(refused.step == .turnOnFullDiskAccess)
        #expect(refused.status(of: .appManagement) == "Off")
        #expect(refused.action(for: .appManagement) == "Open System Settings")
    }

    @Test(arguments: [PermissionStep.Release.macOS27, .macOS27Point3])
    func fromMacOS27OnAppManagementIsOptionalAndWaitsForHomebrew(release: PermissionStep.Release) async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let appManagement = HomeModel.Permission.appManagement
        #expect(appManagement.isRecommended(on: .macOS26) && !appManagement.isRecommended(on: release))
        let why = "Homebrew needs this when Peel runs it to upgrade an app that another account installed. Peel moves apps to the Trash without it."
        for isAdministrator in [true, false] {
            let row = home(
                helper(.enabled, isAdministrator: isAdministrator), fullDiskAccess: .granted, defaults: madeUp.defaults,
                release: release
            )
            await row.refresh()
            #expect(row.status(of: .appManagement) == "Nothing to do until Homebrew needs it.")
            #expect(row.action(for: .appManagement) == nil)
            #expect(row.appManagementNote == why)
        }

        let frontmost = FrontmostApp(observing: false)
        let refused = home(
            helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults, release: release,
            frontmost: frontmost
        )
        await refused.refresh()
        refused.record(appManagement: .missing, refusedApp: "Editor")
        #expect(refused.step == .homebrewRefused(app: "Editor"))
        #expect(refused.status(of: .appManagement) == "Off")
        #expect(refused.action(for: .appManagement) == nil, "the card holds the button")
        #expect(refused.detail(of: .appManagement) == Text(verbatim: why), "the card says what was refused")

        frontmost.note("com.apple.systempreferences")
        refused.followSystemSettings()
        #expect(refused.status(of: .appManagement) == "Nothing to do until Homebrew needs it.")
        #expect(refused.appManagementNote.hasPrefix(why + " macOS did not let Homebrew change Editor on "))
    }

    @Test func anOptionalRowThatIsOffAlwaysHasAButton() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let denied = home(helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults, notifications: .denied)
        await denied.refresh()
        #expect(denied.status(of: .notifications) == "Off in System Settings")
        #expect(denied.action(for: .notifications) == "Open System Settings")
        #expect(denied.status(of: .finderExtension) == "Off")
        #expect(denied.action(for: .finderExtension) == "Open System Settings")

        let notAsked = home(helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults)
        await notAsked.refresh()
        #expect(notAsked.status(of: .notifications) == "Off")
        #expect(notAsked.action(for: .notifications) == "Turn On")

        let elsewhere = home(
            helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults, finderExtensionInAnotherCopy: true
        )
        await elsewhere.refresh()
        #expect(elsewhere.status(of: .finderExtension) == "On in another copy of Peel")
        #expect(elsewhere.action(for: .finderExtension) == nil)
    }

    @Test func onMacOS27Point3TheFinderExtensionRowNamesTheWindowItOpens() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let ready = helper(.enabled)
        let latest = home(ready, fullDiskAccess: .granted, defaults: madeUp.defaults, release: .macOS27Point3)
        await latest.refresh()
        let line = latest.status(of: .finderExtension)
        #expect(line.key == "Turn on Peel there, even if the window says %@.")
        #expect(String(localized: line).contains(MacOSName.kept(MacOSName.fileProviders)))
        #expect(latest.action(for: .finderExtension) == "Open System Settings")

        let earlier = home(helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults, release: .macOS26)
        await earlier.refresh()
        #expect(earlier.status(of: .finderExtension) == "Off")
    }

    @Test func theCommandLineRowSaysWhatToDoWithTheCommandItCopied() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let model = home(helper(.enabled), fullDiskAccess: .granted, defaults: madeUp.defaults)
        await model.refresh()
        let offered = model.action(for: .commandLine)
        let before = model.status(of: .commandLine)
        #expect(offered == nil || offered == "Copy Command")

        model.noteCommandCopied()
        #expect(model.status(of: .commandLine) == (offered == nil ? before : "Copied. Paste it in Terminal and press Return."))

        await model.refresh()
        #expect(model.status(of: .commandLine) == before)
    }

    @Test func theCircledINoteSaysWhyPeelNeedsItAndNoStep() async throws {
        let madeUp = try MadeUpDefaults()
        defer { madeUp.forget() }
        let frontmost = FrontmostApp(observing: false)
        let model = HomeModel(
            helper: helper(.enabled), loginItem: loginItem(), defaults: madeUp.defaults, frontmost: frontmost,
            readsFinderExtension: (isEnabled: { false }, runsFromAnotherCopy: { false }),
            readsFullDiskAccess: { .missing }, readsModelName: { nil }, readsNotifications: { .notDetermined },
            release: .macOS26
        )
        await model.refresh()
        #expect(model.detail(of: .fullDiskAccess) == Text(HomeModel.Permission.fullDiskAccess.detail))
        #expect(model.detail(of: .finderExtension) == Text(HomeModel.Permission.finderExtension.detail))

        let why = String(localized: HomeModel.Permission.appManagement.detail)
        let edge = "An app the helper moves, or one no developer signed, tells Peel nothing, so this row can stay as it is after an uninstall."
        #expect(model.appManagementNote == why + " " + edge)

        frontmost.note("com.apple.systempreferences")
        frontmost.note("org.example.other")
        model.record(appManagement: .missing, refusedApp: "Editor")
        frontmost.note("com.apple.systempreferences")
        model.followSystemSettings()
        #expect(model.state(of: .appManagement) == .pending)
        #expect(model.appManagementNote.hasPrefix(why + " macOS did not let Peel move Editor to the Trash on "))
        #expect(model.appManagementNote.hasSuffix(" " + edge))
    }

    @Test func aRowPutsItsButtonUnderItsWordsWhenTheyDoNotFitBesideIt() async throws {
        let words = VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: "Peel bei der Anmeldung öffnen").font(.system(.body, design: .rounded, weight: .bold))
            Text(verbatim: "Off in Login Items & Extensions").font(.system(size: 11.5, weight: .medium))
        }
        let button = Button {} label: { Text(verbatim: "Systemeinstellungen öffnen") }.buttonStyle(.stickerQuiet)
        let (wordsSize, buttonSize) = (try await OwnSize.of(words), try await OwnSize.of(button))
        let row = { (width: CGFloat) in WordsAndButton { words } button: { button }.frame(width: width) }

        let under = try await OwnSize.of(row(wordsSize.width + 12 + buttonSize.width - 2)).height
        #expect(abs(under - (wordsSize.height + 6 + buttonSize.height)) <= 1, "\(under) points high")
        let beside = try await OwnSize.of(row(wordsSize.width + 12 + buttonSize.width + 2)).height
        #expect(abs(beside - max(wordsSize.height, buttonSize.height)) <= 1, "\(beside) points high")
    }

    private func home(
        _ helper: HelperModel, fullDiskAccess: AccessState, defaults: UserDefaults,
        notifications: UNAuthorizationStatus = .notDetermined, finderExtensionInAnotherCopy: Bool = false,
        release: PermissionStep.Release = .macOS26, frontmost: FrontmostApp = FrontmostApp(observing: false)
    ) -> HomeModel {
        HomeModel(
            helper: helper, loginItem: loginItem(), defaults: defaults, frontmost: frontmost,
            readsFinderExtension: (isEnabled: { false }, runsFromAnotherCopy: { finderExtensionInAnotherCopy }),
            readsFullDiskAccess: { fullDiskAccess }, readsModelName: { nil }, readsNotifications: { notifications },
            release: release
        )
    }

    private func helper(_ status: PrivilegedHelper.Status, isAdministrator: Bool = true) -> HelperModel {
        HelperModel(status: status, reading: {
            .init(
                status: status, isAdministrator: isAdministrator, isResponding: status == .enabled ? true : nil,
                isRegisteredByAnotherCopy: false
            )
        })
    }

    private func loginItem() -> LoginItem {
        LoginItem(read: { .notRegistered }, change: { _ in LoginItem.Answer(status: .notRegistered) })
    }
}
