import Foundation
import Testing

struct StandInBrewTests {
    /// Tests that are stopped leave their files behind, so a `brew` that waited for those alone would run for good.
    @Test(.untilItIsAHang) func aBrewThatWaitsEndsOnceWhatAskedItIsGone() async throws {
        let brew = try StandInBrew(info: #"waitWhile "$0""#, update: #"waitFor "$0.never""#)
        defer { brew.goAway() }
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", #""$0" info & "$0" update &"#, brew.url.path(percentEncoded: false)]
        // Each `brew` holds the pipe open until it ends.
        let output = Pipe()
        shell.standardOutput = output
        try shell.run()

        for try await _ in output.fileHandleForReading.bytes {}

        #expect(try Set(brew.asked()) == ["info", "update"])
    }
}
