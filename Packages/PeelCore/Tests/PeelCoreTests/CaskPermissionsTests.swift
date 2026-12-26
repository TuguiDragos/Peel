import Foundation
@testable import PeelCore
import Testing

/// Which casks Homebrew upgrades and uninstalls with `sudo`, as `HOMEBREW_NO_SUDO=1` shows on Homebrew 7.0.22.
struct CaskPermissionsTests {
    /// `[upgrade, uninstall]` for a cask with `artifacts`, as `brew info --json=v2` writes them.
    private func needs(_ artifacts: String, checkingTheDisk: Bool = false) throws -> [Bool] {
        let json = """
            {"formulae": [], "casks": [{"token": "tide", "installed": "1.0", "version": "2.0", "artifacts": \(artifacts)}]}
            """
        let parsed = try #require(Homebrew.parseInstalled(Data(json.utf8))?.first)
        let cask = checkingTheDisk ? parsed.checkingWhatItInstalled() : parsed
        return [cask.upgradeNeedsAnAdministrator, cask.uninstallNeedsAnAdministrator]
    }

    @Test func readsTheStepsThatRunWithSudo() throws {
        let steps = { (stanza: String, step: String) in #"[{"\#(stanza)": [{"steps": [\#(step)]}]}]"# }
        let certificate = #"{"name": "Tide", "type": "delete_keychain_certificate"}"#
        let daemon = #"{"name": "coreaudiod", "sudo": true, "type": "terminate_process"}"#
        let givenToRoot = #"{"paths": [{"path": "/Library/Tide"}], "user": "root", "type": "set_ownership"}"#
        let takenBack = #"{"paths": [{"base": "appdir", "path": "Tide.app"}], "type": "set_ownership"}"#
        let link = #"{"source": {"path": "/a"}, "target": {"path": "/b"}, "sudo": true, "uninstall": true, "type": "symlink"}"#

        #expect(try needs(#"[{"keyboard_layout": ["Tide.bundle"]}]"#) == [true, true])
        #expect(try needs(steps("uninstall_postflight_steps", daemon)) == [true, true])
        #expect(try needs(steps("uninstall_preflight_steps", daemon)) == [true, true])
        #expect(try needs(steps("postflight_steps", daemon)) == [true, false])
        #expect(try needs(steps("preflight_steps", givenToRoot)) == [true, false])
        #expect(try needs(steps("postflight_steps", link)) == [true, true], "an uninstall takes its link away")
        #expect(try needs(steps("uninstall_postflight_steps", certificate)) == [false, true], "an upgrade leaves it")
        #expect(try needs(steps("uninstall_preflight_steps", takenBack)) == [false, false], "only an app of another account")
        #expect(try needs(steps("postflight_steps", #"{"command": {"path": "tide"}, "type": "run"}"#)) == [false, false])
    }

    /// Homebrew empties a folder and fills it again, so an upgrade writes in the folder itself. It replaces anything
    /// else, and removes everything, in the folder around it.
    @Test(.permissionsHold) func asksTheDiskWhetherThisAccountMayWriteWhereTheCaskDoes() throws {
        let directory = try TemporaryDirectory()
        let artifact = { (path: String) in
            let target = directory.url.appending(path: path).path(percentEncoded: false)
            return #"[{"artifact": ["part", {"target": "\#(target)"}], "target": "\#(target)"}]"#
        }
        try directory.directory("Closed/Folder")
        try directory.file("Closed/file.json")
        try directory.directory("Open/Closed.app")
        try directory.directory("Open/Folder")
        for closed in ["Closed", "Open/Closed.app"] { try directory.setPermissions(0o555, of: closed) }
        defer { for closed in ["Closed", "Open/Closed.app"] { try? directory.setPermissions(0o755, of: closed) } }

        #expect(try needs(artifact("Closed/Folder"), checkingTheDisk: true) == [false, true])
        #expect(try needs(artifact("Closed/file.json"), checkingTheDisk: true) == [true, true])
        #expect(try needs(artifact("Closed/New/Folder"), checkingTheDisk: true) == [true, false])
        #expect(try needs(artifact("Open/Closed.app"), checkingTheDisk: true) == [true, true])
        #expect(try needs(artifact("Open/Folder"), checkingTheDisk: true) == [false, false])
        #expect(try needs(artifact("Open/New/Folder"), checkingTheDisk: true) == [false, false])
    }

    /// As the steps of OrbStack are written: links its app may have put in a folder only root writes in.
    @Test(.permissionsHold) func asksTheDiskWhetherAStepHasALinkToTakeAway() throws {
        let directory = try TemporaryDirectory()
        let links = try directory.directory("Closed")
        let steps = """
            [{"uninstall_postflight_steps": [{"steps": [
              {"paths": [{"path": "\(links.path(percentEncoded: false))/{tide,moon}"}], "sudo": "if_needed",
               "symlink_target_contains": "/Tide.app/Contents/MacOS/", "type": "remove"}]}]}]
            """
        let link = { (name: String, target: String) in
            try FileManager.default.createSymbolicLink(
                atPath: links.appending(path: name).path(percentEncoded: false), withDestinationPath: target
            )
        }
        func needsOnceClosed() throws -> [Bool] {
            try directory.setPermissions(0o555, of: "Closed")
            defer { try? directory.setPermissions(0o755, of: "Closed") }
            return try needs(steps, checkingTheDisk: true)
        }

        #expect(try needsOnceClosed() == [false, false])
        try link("moon", "/Applications/Moon.app/Contents/MacOS/moon")
        try link("other", "/Applications/Tide.app/Contents/MacOS/other")
        #expect(try needsOnceClosed() == [false, false])
        try link("tide", "/Applications/Tide.app/Contents/MacOS/tide")
        #expect(try needsOnceClosed() == [true, true])
        #expect(try needs(steps, checkingTheDisk: true) == [false, false])
    }
}
