import Foundation
import Testing

struct PrivateDatabaseTests {
    /// What macOS records about privacy is not API, and from macOS 27 apps can't read it.
    @Test func noCodeReadsThePrivacyDatabase() throws {
        #expect(try sources(naming: ["com.apple.TCC"]) == [])
    }

    /// The guide says so where it answers what macOS warns of: the frameworks that open them, and the files a browser
    /// keeps its history in.
    @Test func noCodeReadsPhotosOrWhatWasBrowsed() throws {
        let frameworks = ["import Photos", "PHPhotoLibrary", "import WebKit", "WKWebView"]
        let histories = ["History.db", "places.sqlite", "Default/History", "*/History"]
        #expect(try sources(naming: frameworks + histories) == [])
    }

    private func sources(naming names: [String]) throws -> [String] {
        try LineLengthTests.swiftFiles().filter { file in
            guard !file.path(percentEncoded: false).contains("Tests/") else { return false }
            let code = try String(contentsOf: file, encoding: .utf8)
            return names.contains { code.contains($0) }
        }.map(\.lastPathComponent)
    }
}
