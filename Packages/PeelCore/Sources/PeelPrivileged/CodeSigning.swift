import Foundation
import Security

public enum CodeSigning {
    /// The markers Apple puts in the leaf of a Developer ID Application certificate and in the leaf of an
    /// Apple Development certificate. Naming them stops any other certificate issued to the same team, such
    /// as an installer or App Store one, from satisfying a requirement that only names the team.
    private static let developerIDLeaf = "field.1.2.840.113635.100.6.1.13"
    #if DEBUG
    private static let developmentLeaf = "field.1.2.840.113635.100.6.1.12"
    #endif

    /// The team identifier of the running process, or nil for an ad hoc or unsigned build.
    public static let currentTeam: String? = running?.team

    /// The build in the running process's signed Info.plist, or nil when its signature binds none.
    public static let currentBuild: String? = running?.build

    /// Read once, since the code of a process cannot change while it runs.
    private static let running: Signer? = {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        return signer(ofRunning: code)
    }()

    typealias Signer = (identifier: String?, team: String?, build: String?)

    /// What the signature of running code says of it. macOS reads that from the file at the program's path, which can
    /// be another file by now, so nothing is read before macOS answers that the file is the code that runs.
    static func signer(ofRunning code: SecCode) -> Signer? {
        var staticCode: SecStaticCode?
        var information: CFDictionary?
        guard SecCodeCheckValidity(code, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(
                  staticCode, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &information
              ) == errSecSuccess,
              let signing = information as? [String: Any]
        else { return nil }
        let team = signing[kSecCodeInfoTeamIdentifier as String] as? String
        return (
            signing[kSecCodeInfoIdentifier as String] as? String, team.flatMap { isValidTeamIdentifier($0) ? $0 : nil },
            build(of: staticCode)
        )
    }

    /// The marker Apple puts in the Developer ID Certification Authority certificate, one up from the leaf
    /// (TN3127). Naming it as well pins the whole chain a shipped Peel is signed through.
    private static let developerIDAuthority = "field.1.2.840.113635.100.6.2.6"

    /// A requirement matching code with `identifier` signed by `teamIdentifier` through Apple's certificate
    /// chain.
    ///
    /// Outside a Debug build, it accepts only a Developer ID build that is not debuggable. An Apple
    /// Development build carries `get-task-allow`, so any process of the same user can control it, and
    /// accepting one would let that process move files as root through the helper. A Debug build also
    /// accepts the Apple Development certificate, since both sides are then Debug builds.
    public static func requirement(identifier: String, teamIdentifier: String, minimumBuild: String? = nil) -> String {
        requirement(
            identifier: identifier,
            teamIdentifier: teamIdentifier,
            allowingDevelopmentBuilds: isADebugBuild,
            minimumBuild: minimumBuild
        )
    }

    /// Builds either requirement in a Debug build, so a test can check the one a shipped Peel uses. A Release build
    /// holds the strict one alone, so a shipped helper can never be handed the other.
    static func requirement(
        identifier: String,
        teamIdentifier: String,
        allowingDevelopmentBuilds: Bool,
        minimumBuild: String? = nil
    ) -> String {
        let base = "identifier \"\(identifier)\" and anchor apple generic"
            + " and certificate leaf[subject.OU] = \"\(teamIdentifier)\""
            + (minimumBuild.map { " and info[CFBundleVersion] >= \"\($0)\"" } ?? "")
        #if DEBUG
        if allowingDevelopmentBuilds {
            return base + " and (certificate leaf[\(developerIDLeaf)] or certificate leaf[\(developmentLeaf)])"
        }
        #endif
        return base
            + " and certificate 1[\(developerIDAuthority)]"
            + " and certificate leaf[\(developerIDLeaf)]"
            + " and ! entitlement[\"com.apple.security.get-task-allow\"] exists"
    }

    /// `CFBundleVersion` in the Info.plist the signature of `code` binds, which a requirement's `info[...]` reads.
    static func build(of code: SecStaticCode) -> String? {
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &information) == errSecSuccess,
              let plist = (information as? [String: Any])?[kSecCodeInfoPList as String] as? [String: Any]
        else { return nil }
        return plist["CFBundleVersion"] as? String
    }

    static let isADebugBuild: Bool = {
        #if DEBUG
        true
        #else
        false
        #endif
    }()

    public static func isValidTeamIdentifier(_ team: String) -> Bool {
        team.utf8.count == 10 && team.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x5A) }
    }
}
