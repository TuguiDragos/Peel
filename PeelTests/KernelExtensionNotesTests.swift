import Foundation
@testable import Peel
import Testing

@MainActor
struct KernelExtensionNotesTests {
    @Test func saysOnAppleSiliconHowToSetTheStartupDisksSecurityBack() {
        let restart = String(localized: "Once you have removed this, run `kmutil rebuild` in Terminal, confirm the changes it lists, and allow the rebuild when macOS asks. macOS stops loading it after the Mac restarts.")
        let security = String(localized: "If you set the startup disk’s security to Reduced Security to install it, it stays that way until you choose Full Security again: in the Recovery app, choose Utilities > Startup Security Utility.")

        #expect(restart.contains("`kmutil rebuild`"))
        #expect(KernelExtensionNotes.lines(onAppleSilicon: false) == [restart])
        #expect(KernelExtensionNotes.lines(onAppleSilicon: true) == [restart, security])
    }
}
