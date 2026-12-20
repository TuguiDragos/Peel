import Darwin
import Foundation
@testable import PeelCore
import Testing

struct FullDiskAccessTests {
    @Test func tellsAFolderClosedByItsPermissionsFromOneMacOSKeepsPrivate() throws {
        let directory = try TemporaryDirectory()
        let closed = try directory.directory("Closed")
        let path = closed.path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }

        #expect(FullDiskAccess.whyUnlistable(closed) == .permissions)
        #expect(FullDiskAccess.whyUnlistable(directory.url) == nil)
        #expect(FullDiskAccess.canList(closed) == .unknown)
        #expect(FullDiskAccess.Refusal(error: EPERM) == .privacy)
    }

    /// macOS 27.3 no longer supports the address of macOS 12 and earlier.
    @Test func opensTheAddressTheSDKGivesForTheFullDiskAccessPane() throws {
        let sdk = try #require(DocumentationTests.sdk())
        let header = try String(contentsOfFile: "\(sdk)/usr/include/EndpointSecurity/ESClient.h", encoding: .utf8)
        let line = try #require(header.split(separator: "\n").first { $0.contains("(macOS 13 and later)") })
        let address = try #require(line.firstMatch(of: /`([^`]+Privacy_AllFiles)`/)?.output.1)

        #expect(FullDiskAccess.settingsURL.absoluteString == address)
    }
}
