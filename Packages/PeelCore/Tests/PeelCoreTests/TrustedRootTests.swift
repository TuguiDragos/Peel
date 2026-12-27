import Foundation
@testable import PeelCore
import Testing

@Suite struct TrustedRootTests {
    @Test func namesTheRootAToolLeavesTrustedAfterHomebrewRemovesIt() {
        func root(_ name: String, _ kind: HomebrewPackage.Kind, fullName: String? = nil) -> TrustedRoot? {
            TrustedRoot.of(HomebrewPackage(name: name, kind: kind, fullName: fullName))
        }

        #expect(root("caddy", .formula)?.step == .command("caddy untrust"))
        #expect(root("mkcert", .formula)?.step == .command("mkcert -uninstall"))
        #expect(root("puma-dev", .formula, fullName: "puma/puma/puma-dev")?.step == .command("puma-dev -uninstall"))
        #expect(root("mitmproxy", .cask) == TrustedRoot(certificate: "mitmproxy", step: .keychainAccess))
        #expect(root("caddy", .formula, fullName: "example/tap/caddy") == nil)
        #expect(root("mitmproxy", .formula) == nil)
        #expect(root("charles", .cask) == nil, "Homebrew's uninstall deletes Charles's certificate")
        #expect(root("proxyman", .cask) == nil)
    }

    @Test func namesTheRootAnAppLeavesTrustedOncePeelHasMovedIt() {
        func root(_ identifier: String, _ team: String?) -> TrustedRoot? {
            TrustedRoot.of(InstalledApp(
                url: URL(filePath: "/Applications/Example.app"), bundleIdentifier: identifier, name: "Example",
                teamIdentifier: team
            ))
        }

        let burp = TrustedRoot(certificate: "PortSwigger CA", step: .keychainAccess)
        let charles = TrustedRoot(certificate: "Charles Proxy", step: .keychainAccess)
        #expect(root("com.xk72.Charles", "9A5PCU4FSD") == charles)
        #expect(root("com.proxyman.NSProxy", "3X57WP8E8V")?.step == .menu("Certificate > Reset all Proxyman Certificates"))
        #expect(root("com.install4j.6592-1155-2163-3973.70", "N82YM748DZ") == burp)
        #expect(root("com.install4j.7318-9294-3757-1226.70", "N82YM748DZ") == burp)
        #expect(root("com.reqable.macosx", "DXY5A5J7C4") == TrustedRoot(certificate: "Reqable Proxy", step: .keychainAccess))
        #expect(root("com.xk72.Charles", "A1B2C3D4E5") == nil, "its maker did not sign it")
        #expect(root("com.xk72.Charles", nil) == nil)
    }
}
