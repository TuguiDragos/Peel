import Foundation
@testable import Peel
import PeelCore
import Testing

struct BackgroundItemTextTests {
    @Test func aJobPeelLeavesAloneSaysWhyInItsCircledI() {
        #expect(BackgroundItemDetailView.doesNotChangeIt.key == "Peel does not change this job")
        #expect(BackgroundItemDetailView.whyItsNameIsUnusable(.holdsASlash).key == "launchctl reads its name only up to a slash, so a command for it could reach another job.")
        #expect(BackgroundItemDetailView.whyItsNameIsUnusable(.notTakenByTheHelper).key == "Its name has characters the Peel helper never passes to launchctl.")
        #expect(BackgroundItemDetailView.whyItsNameIsUnusable(.holdsAControlCharacter).key == "Its name has a control character, which Peel never passes to launchctl.")
        #expect(BackgroundItemDetailView.loadedInsteadNote(.anotherFile).key == "macOS runs this job from another file with the same name, so this file is not loaded.")
        #expect(BackgroundItemDetailView.loadedInsteadTitle(.aJobWithoutAFile).key == "A job with this name runs without a file")
        #expect(BackgroundItemDetailView.loadedInsteadNote(.aJobWithoutAFile).key == "macOS runs a job with the same name that was added without a file, so this file is not loaded.")
        #expect(BackgroundItemDetailView.systemExtensionNote.key == "Only System Settings > General > Login Items & Extensions changes it.")
    }

    @Test func aJobWithAnAppleNameMacOSDidNotInstallSaysSo() {
        #expect(BackgroundItemDetailView.notInstalledByMacOS.key == "Not installed by macOS")
        #expect(BackgroundItemDetailView.appleNameNote.key == "Its name says Apple, but macOS did not install it. Look at the file to see what put it there.")
        #expect(BackgroundItemDetailView.macOSJobNameNote.key == "macOS runs a job by this name, but it did not install this file. Look at the file to see what put it there.")
    }

    @Test func anAgentForAnotherSessionSaysWhichOne() {
        #expect(BackgroundItemDetailView.title(ofAnAgentFor: .loginWindow).key == "Loaded only at the login window")
        #expect(BackgroundItemDetailView.title(ofAnAgentFor: .another).key == "Never loaded in your session")
        #expect(BackgroundItemDetailView.note(ofAnAgentFor: .another).key == "Its file says macOS loads it only in another kind of session, so it does not start when you log in, and Peel does not load it.")
    }

    @Test @MainActor func onlyTheEditorSaysToCloseIt() {
        let unopened: [LaunchAgentFile.Problem] = [
            .cannotBeEdited, .aLink, .notThere, .notYours, .tooLarge, .unreadable(nil), .changed,
        ]
        for problem in unopened {
            let words = problem.explanationUnopened(label: "org.example.tide", url: nil)
            #expect(!words.contains("Close this"), "no editor is open under the alert: \(words)")
        }
        let inTheEditor = [LaunchAgentFile.Problem.notThere, .changed].map {
            $0.explanation(label: "org.example.tide", url: nil)
        }
        #expect(inTheEditor.allSatisfy { $0.contains("Close this") })
    }

    @Test func whyTheStateIsNotKnownIsShort() {
        let lists = "Peel could not read from launchctl which jobs are loaded or turned off."
        #expect(BackgroundItemDetailView.whyStateIsNotKnown(.jobsNotListed).key == lists)
        #expect(BackgroundItemDetailView.whyStateIsNotKnown(.disabledNotListed).key == lists)
        #expect(BackgroundItemDetailView.whyStateIsNotKnown(.whichFileNotSaid).key == "Another file declares the same job, and macOS did not say which one it loaded.")
        #expect(BackgroundItemDetailView.whyStateIsNotKnown(nil).key == "Peel could not read what macOS answered about this job.")
    }

    @Test func aDaemonRunningFromTheTrashStartsWithTheMacNotAtLogin() {
        #expect(BackgroundItemDetailView.runsFromTheTrashNote(.daemon).key == "Its app is in the Trash, and macOS starts it from there each time the Mac starts up, until you empty the Trash.")
        #expect(BackgroundItemDetailView.runsFromTheTrashNote(.agent).key == "Its app is in the Trash, and macOS starts it from there each time you log in, until you empty the Trash.")
        #expect(BackgroundItemDetailView.removeHelpFromTheTrash(.daemon).key == "Takes it out of launchd now. Its app is in the Trash, so macOS starts it again the next time the Mac starts up, until you empty the Trash.")
        #expect(BackgroundItemDetailView.removeHelpFromTheTrash(.agent).key == "Takes it out of launchd now. Its app is in the Trash, so macOS starts it again at the next login until you empty the Trash.")
    }
}
