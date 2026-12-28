import Foundation
import Testing

struct SceneTests {
    @Test func everyWindowOfPeelStaysOutOfFullScreen() throws {
        let windows = try scenes(#"Window\(|WindowGroup|Settings \{|DocumentGroup|UtilityWindow"#)
        #expect(windows.count == 3)
        for window in windows {
            #expect(window.contains(".windowFullScreenBehavior(.disabled)"), "\(window.prefix(60))")
        }
    }

    @Test func nothingInAWindowAnswersWhilePeelRemovesItself() throws {
        let windows = try scenes(#"Window\(|WindowGroup|MenuBarExtra\(|Settings \{|DocumentGroup|UtilityWindow"#)
        #expect(windows.count == 4)
        for window in windows {
            #expect(window.contains("()\n                .disabled(selfUninstall.isRunning)\n"), "\(window.prefix(60))")
        }
    }

    /// The text of each scene of Peel that opens with `kind`, up to the next.
    private func scenes(_ kind: String) throws -> [Substring] {
        let app = try String(
            contentsOf: LineLengthTests.repository.appending(path: "Peel/PeelApp.swift"), encoding: .utf8
        )
        let body = try #require(app.range(of: "var body: some Scene {")).upperBound
        let starts = app[body...].matches(of: try Regex("\n        (\(kind))")).map(\.range.lowerBound)
        return starts.indices.map { app[starts[$0]..<($0 + 1 < starts.count ? starts[$0 + 1] : app.endIndex)] }
    }
}
