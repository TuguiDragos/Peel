import Foundation
@testable import PeelCore
import Testing

struct ProductFoldersTests {
    @Test func readsTheFoldersAnIDEAndACodeEditorName() throws {
        let directory = try TemporaryDirectory()
        let ide = try directory.directory("Applications/Example IDE.app")
        try directory.file(
            "Applications/Example IDE.app/Contents/Resources/product-info.json",
            contents: Data(#"{"productVendor": "ExampleVendor", "dataDirectoryName": "ExampleIDE2025.2"}"#.utf8)
        )
        let editor = try directory.directory("Applications/Example Editor.app")
        try directory.file(
            "Applications/Example Editor.app/Contents/Resources/app/product.json",
            contents: Data(#"{"dataFolderName": ".example-editor", "sharedDataFolderName": ".example-editor-shared"}"#.utf8)
        )

        #expect(folders(of: ide) == [
            ProductFolder(
                path: "Library/Application Support/ExampleVendor/ExampleIDE2025.2", proof: nil,
                work: ["scratches", "consoles"]
            ),
            ProductFolder(path: "Library/Caches/ExampleVendor/ExampleIDE2025.2", proof: nil),
            ProductFolder(path: "Library/Logs/ExampleVendor/ExampleIDE2025.2", proof: nil),
        ])
        #expect(folders(of: editor) == [
            ProductFolder(path: ".example-editor", proof: "argv.json"),
            ProductFolder(path: ".example-editor-shared", proof: "sharedStorage"),
        ])
        #expect(folders(of: try directory.directory("Applications/Plain.app")).isEmpty)
    }

    @Test func namesTheFolderACodeEditorKeepsItsDataInAndTheWorkInside() {
        let data = ProductFolder(
            path: "Library/Application Support/Example Editor", proof: "User/globalStorage/storage.json",
            work: [
                "Backups", "User/History", "User/globalStorage/emptyWindowChatSessions",
                "User/globalStorage/transferredChatSessions", "User/workspaceStorage/*/chatSessions",
            ]
        )

        let folders = ProductFolders.vsCodeFolders(in: ["nameShort": "Example Editor", "dataFolderName": ".example-editor"])

        #expect(folders == [ProductFolder(path: ".example-editor", proof: "argv.json"), data])
        #expect(ProductFolders.vsCodeFolders(in: ["nameShort": "Example Editor"]).isEmpty)
        for name in ["", ".", "..", ".hidden", "../Documents", "Example/Editor"] {
            #expect(ProductFolders.vsCodeFolders(in: ["nameShort": name, "dataFolderName": ".x"]).count == 1, "\(name)")
        }
        #expect(ProductFolders.believed(data) == data)
        #expect(ProductFolders.believed(ProductFolder(path: data.path, proof: nil, work: data.work)) == nil)
        #expect(ProductFolders.believed(ProductFolder(path: "Library/Caches/Example Editor", proof: data.proof, work: data.work)) == nil)
        #expect(ProductFolders.believed(ProductFolder(path: "Library/Application Support/..", proof: data.proof, work: data.work)) == nil)
    }

    @Test func believesAFolderAnOlderPeelWroteAndJudgesItWithTodaysWork() {
        let written = ProductFolder(
            path: "Library/Application Support/Example Editor", proof: "User/globalStorage/storage.json",
            work: ["Backups", "User/History"]
        )

        let believed = ProductFolders.believed(written)

        #expect(believed?.work.contains("User/workspaceStorage/*/chatSessions") == true)
    }

    @Test func aCodeEditorsDataHoldsWorkOnlyWhileAChatSessionIsThere() throws {
        let directory = try TemporaryDirectory()
        let data = try directory.directory("Example Editor")
        try directory.directory("Example Editor/User/workspaceStorage/0a1b2c/chatSessions")
        try directory.file("Example Editor/User/workspaceStorage/0a1b2c/state.vscdb")
        let folder = try #require(ProductFolders.vsCodeFolders(in: ["nameShort": "Example Editor", "dataFolderName": ".x"]).last)
        #expect(!folder.holdsWork(at: data))

        try directory.file("Example Editor/User/workspaceStorage/9f8e7d/chatSessions/session.json")
        #expect(folder.holdsWork(at: data))
        let empty = try directory.directory("Empty Editor")
        try directory.file("Empty Editor/User/globalStorage/emptyWindowChatSessions/session.json")
        #expect(folder.holdsWork(at: empty))
    }

    @Test func believesAFolderReadBackOnlyAsTheRulesNameIt() {
        let ide = ProductFolders.jetBrainsFolders(in: ["productVendor": "ExampleVendor", "dataDirectoryName": "ExampleIDE2025.2"])
        let editor = ProductFolders.vsCodeFolders(in: ["dataFolderName": ".example-editor"])

        #expect((ide + editor).allSatisfy { ProductFolders.believed($0) == $0 })
        #expect(ProductFolders.believed(ProductFolder(path: ide[0].path, proof: nil)) == ide[0])
        #expect(ProductFolders.believed(ProductFolder(path: ".example-editor", proof: nil)) == nil)
        #expect(ProductFolders.believed(ProductFolder(path: "Documents", proof: nil)) == nil)
        #expect(ProductFolders.believed(ProductFolder(path: "Library/Caches/ExampleVendor/Chrome", proof: nil)) == nil)
    }

    @Test func believesOnlyTheNamesTheToolsWrite() {
        let ide = { (vendor: String, name: String) in
            ProductFolders.jetBrainsFolders(in: ["productVendor": vendor, "dataDirectoryName": name])
        }
        #expect(ide("ExampleVendor", "Chrome").isEmpty)
        #expect(ide("../ExampleVendor", "ExampleIDE2025.2").isEmpty)
        #expect(ide("ExampleVendor", "../ExampleIDE2025.2").isEmpty)
        #expect(ide(".ExampleVendor", "ExampleIDE2025.2").isEmpty)
        for name in ["example", ".", "..", ".config/example", ""] {
            #expect(ProductFolders.vsCodeFolders(in: ["dataFolderName": name]).isEmpty, "\(name)")
        }
    }

    private func folders(of app: URL) -> [ProductFolder] {
        ProductFolders.of(appAt: app, vsCodeProduct: ProductFolders.vsCodeProduct(of: app))
    }
}
