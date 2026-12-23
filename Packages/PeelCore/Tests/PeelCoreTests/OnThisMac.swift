import Darwin
import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

/// What a test of this Mac's own state needs, so a Mac without it reports the test skipped, never passed.
extension Trait where Self == ConditionTrait {
    static var homebrewOnThisMac: Self {
        .enabled("Homebrew is on this Mac") { Homebrew.executableURL != nil }
    }

    static var homebrewWithItsDefinitions: Self {
        .enabled("Homebrew is on this Mac with its own copy of its definitions") {
            guard Homebrew.executableURL != nil else { return false }
            return await Homebrew.hasLocalDefinitions()
        }
    }

    static var anInstallerPackageOfAnotherMakerIsOnThisMac: Self {
        .enabled("A package not from Apple is installed on this Mac") { await !packagesOfOtherMakers().isEmpty }
    }

    static var anotherAccountRunsAnApp: Self {
        .enabled("Another account or the system runs an app on this Mac") {
            await MainActor.run {
                RunningCopies.current.contains { kill($0.identifier, 0) != 0 && errno == EPERM && $0.bundleURL != nil }
            }
        }
    }
}

/// The installed packages of this Mac that are not from Apple, sorted.
func packagesOfOtherMakers() async -> [String] {
    PackageReceipts.packageList(in: await PackageReceipts.pkgutil(["--pkgs-plist"]))?
        .filter { !$0.hasPrefix("com.apple.") && $0.contains(".") }.sorted() ?? []
}

/// Whether `diskutil` says the volume macOS starts from is sealed, a way apart from the one Peel reads, or nil when it
/// does not say: the seal can be turned off, so a test of it follows the Mac it runs on.
func startupVolumeIsSealed() async -> Bool? {
    guard case .success(let output) = await Subprocess.run("/usr/sbin/diskutil", ["info", "-plist", "/"], timeout: nil),
          let info = try? PropertyListSerialization.propertyList(from: output.standardOutput, format: nil)
            as? [String: Any],
          let sealed = info["Sealed"] as? String
    else { return nil }
    return sealed == "Yes"
}
