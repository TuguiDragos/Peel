@testable import Peel
@testable import PeelCore
import Testing

@MainActor
struct LineForTheShellTests {
    @Test func theLineStaysWhileItIsReadAgain() async throws {
        let earlier = CommandLineTool.ShellLine(file: "~/.zshrc", line: "peel")
        let later = CommandLineTool.ShellLine(file: "~/.config/zsh/.zshrc", line: "peel")
        let (readings, starts) = AsyncStream<Void>.makeStream()
        let (answers, answer) = AsyncStream<CommandLineTool.ShellLine>.makeStream()
        let model = LineForTheShell {
            starts.yield()
            var next = answers.makeAsyncIterator()
            return await next.next()
        }
        answer.yield(earlier)
        await model.refresh()
        #expect(model.line == earlier)

        var started = readings.makeAsyncIterator()
        await started.next()
        let reading = Task { await model.refresh() }
        await started.next()
        #expect(model.line == earlier, "the page lost the line while it was read again")
        answer.yield(later)
        await reading.value

        #expect(model.line == later)
    }
}
