@testable import PeelCore
import Testing

struct PermissionStepTests {
    private typealias Readings = PermissionStep.Readings
    private let releases: [PermissionStep.Release] = [.macOS26, .macOS27, .macOS27Point3]

    @Test func fullDiskAccessComesBeforeTheHelperAndARefusal() {
        let readings = Readings(
            fullDiskAccess: .missing, helper: .notInstalled, appManagementRefused: true, refusedApp: "Editor"
        )
        for release in releases {
            #expect(PermissionStep(readings, on: release) == .turnOnFullDiskAccess)
        }
    }

    @Test func fullDiskAccessStillOffAfterSystemSettingsDependsOnTheRelease() {
        let readings = Readings(fullDiskAccess: .missing, systemSettingsCameForward: true)
        #expect(PermissionStep(readings, on: .macOS26) == .reopenForFullDiskAccess)
        #expect(PermissionStep(readings, on: .macOS27) == .turnOnFullDiskAccess)
        #expect(PermissionStep(readings, on: .macOS27Point3) == .fullDiskAccessStillOff)
    }

    @Test func theHelperSaysWhoAsksForAnAdministrator() {
        let administrator = Readings(fullDiskAccess: .granted, helper: .notInstalled)
        #expect(PermissionStep(administrator) == .installTheHelper(.administrator))
        var standard = administrator
        standard.isAdministrator = false
        #expect(PermissionStep(standard) == .installTheHelper(.peelAsks))
        standard.macOSAsksFirst = true
        #expect(PermissionStep(standard) == .installTheHelper(.macOSAsks))
    }

    @Test func eachStandingOfTheHelperHasItsStep() {
        func step(_ standing: PrivilegedHelper.Standing?, anotherCopy: Bool = false) -> PermissionStep? {
            let readings = Readings(fullDiskAccess: .granted, helper: standing, helperBelongsToAnotherCopy: anotherCopy)
            return PermissionStep(readings)
        }
        #expect(step(.waitingForApproval) == .allowTheHelper)
        #expect(step(.notAnswering) == .repairTheHelper)
        #expect(step(.notInstalled, anotherCopy: true) == .helperOfAnotherCopy)
        #expect(step(.waitingForApproval, anotherCopy: true) == .allowTheHelper)
        #expect(step(.ready) == nil)
        #expect(step(nil) == nil)
    }

    @Test func aRefusedMoveComesAfterTheHelperAndKeepsItsApp() {
        let refused = Readings(fullDiskAccess: .granted, appManagementRefused: true, refusedApp: "Editor")
        #expect(PermissionStep(refused) == .appManagementRefused(app: "Editor"))
        var unnamed = refused
        unnamed.refusedApp = nil
        #expect(PermissionStep(unnamed) == .appManagementRefused(app: nil))
        var withTheHelper = refused
        withTheHelper.helper = .notAnswering
        #expect(PermissionStep(withTheHelper) == .repairTheHelper)
    }

    @Test func fullDiskAccessNotKnownIsLookedAtOnlyWhenNothingElseIsAsked() {
        let unknown = Readings(fullDiskAccess: .unknown)
        #expect(PermissionStep(unknown) == .checkFullDiskAccess)
        #expect(PermissionStep(unknown)?.asksToAct == false)
        var withTheHelper = unknown
        withTheHelper.helper = .notInstalled
        #expect(PermissionStep(withTheHelper) == .installTheHelper(.administrator))
        #expect(PermissionStep(withTheHelper)?.asksToAct == true)
        #expect(PermissionStep(Readings(fullDiskAccess: .granted, helper: .ready)) == nil)
    }

    @Test func eachStepNamesThePermissionItIsAbout() {
        #expect(PermissionStep.fullDiskAccessStillOff.subject == .fullDiskAccess)
        #expect(PermissionStep.checkFullDiskAccess.subject == .fullDiskAccess)
        #expect(PermissionStep.helperOfAnotherCopy.subject == .helper)
        #expect(PermissionStep.installTheHelper(.peelAsks).subject == .helper)
        #expect(PermissionStep.appManagementRefused(app: nil).subject == .appManagement)
    }
}
