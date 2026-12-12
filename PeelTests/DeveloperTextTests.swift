import Foundation
@testable import Peel
@testable import PeelCore
import Testing

struct DeveloperTextTests {
    @Test func titlesTheRowsByWhatTheyAre() {
        let folder = DeveloperEnvironment.Location(
            url: URL(filePath: "/org.example/models"), kind: .models, size: 1, source: "https://example.com"
        )
        var file = DeveloperEnvironment.Location(
            url: URL(filePath: "/org.example/model.gguf"), kind: .models, size: 1, source: "https://example.com"
        )
        file.isAFile = true

        #expect(DeveloperDetailView.rowsTitle(of: [folder]).key == "Folders")
        #expect(DeveloperDetailView.rowsTitle(of: [file]).key == "Files")
        #expect(DeveloperDetailView.rowsTitle(of: [folder, file]).key == "Files and Folders")
    }

    @Test func theNotesAreShort() {
        #expect(DeveloperDetailView.modelsNote("Ollama").key == "To remove one model, use the commands of %@ in Terminal. They delete for good, without the Trash, and Peel never runs them.")
        #expect(DeveloperDetailView.cacheNote("uv").key == "To clean the cache of %@, use its commands in Terminal. They delete for good, without the Trash, and Peel never runs them.")
        #expect(DeveloperDetailView.keptElsewhereNote("~/.ollama/models").key == "Peel leaves out %@. It does not follow a link to a folder kept elsewhere.")
    }
}
