import Foundation
import Testing

struct TemporaryDirectoryTests {
    @Test func onlyTemporaryDirectoryNamesTheTemporaryFolder() throws {
        let this = URL(filePath: #filePath)
        let folder = this.deletingLastPathComponent()
        let walk = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var found: Set<String> = []
        for case let file as URL in walk where file.pathExtension == "swift" && file != this {
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated()
            where ["temporaryDirectory", "NSTemporaryDirectory", "mkdtemp"].contains(where: { line.contains($0) }) {
                found.insert("\(file.lastPathComponent):\(index + 1)")
            }
        }
        // Finding TemporaryDirectory.swift shows the walk read the folder and the search finds what it looks for.
        let elsewhere = found.filter { !$0.hasPrefix("TemporaryDirectory.swift:") }
        #expect(found.count > elsewhere.count && elsewhere.isEmpty, "\(elsewhere.sorted().joined(separator: "\n"))")
    }

    @Test func aTestKeepsItsFolderUntilItEnds() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
        let walk = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var letGoAtOnce: [String] = []
        for case let file as URL in walk where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8)
                .split(separator: "\n", omittingEmptySubsequences: false)
            for (index, line) in lines.enumerated()
            where line.contains("try TemporaryDirectory()") && !line.contains("= try TemporaryDirectory()") {
                letGoAtOnce.append("\(file.lastPathComponent):\(index + 1)")
            }
        }
        #expect(letGoAtOnce.isEmpty, "Give the folder a name: \(letGoAtOnce)")
    }

    @Test func onlyTemporaryDirectoryMakesAFinderAlias() throws {
        let this = URL(filePath: #filePath)
        let folder = this.deletingLastPathComponent()
        let walk = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var found: Set<String> = []
        for case let file as URL in walk where file.pathExtension == "swift" && file != this {
            if try String(contentsOf: file, encoding: .utf8).contains("suitableForBookmarkFile") {
                found.insert(file.lastPathComponent)
            }
        }
        #expect(found == ["TemporaryDirectory.swift"], "\(found.sorted())")
    }
}
