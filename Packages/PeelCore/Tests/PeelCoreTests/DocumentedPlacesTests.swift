import Foundation
@testable import PeelCore
import Testing

struct DocumentedPlacesTests {
    private struct MakersApp: ~Copyable {
        let directory: TemporaryDirectory
        let app: InstalledApp
        let environment: SearchEnvironment

        init(identifier: String = "com.nomachine.nxdock", name: String = "NoMachine") throws {
            let directory = try TemporaryDirectory()
            self.app = InstalledApp(
                url: try directory.directory("root/Applications/\(name).app"), bundleIdentifier: identifier, name: name
            )
            self.environment = SearchEnvironment(
                homeDirectory: directory.url.appending(path: "home", directoryHint: .isDirectory),
                rootDirectory: directory.url.appending(path: "root", directoryHint: .isDirectory)
            ).knowing(copies: [])
            self.directory = directory
        }

        func rows() async -> [String: Leftover] {
            let plan = await Uninstallation.prepare(app, installedApps: [app], environment: environment)
            return Dictionary(
                plan.scan.leftovers.map { (PathPattern.comparablePath(of: $0.url), $0) },
                uniquingKeysWith: { first, _ in first }
            )
        }

        func path(_ relative: String) -> String {
            PathPattern.comparablePath(of: directory.url.appending(path: relative))
        }
    }

    @Test func aPlaceStaysWhileAnotherProgramOfTheMakerIsRecorded() throws {
        let directory = try TemporaryDirectory()
        let lmStudio = try #require(DocumentedPlaces.of(identifier: "ai.elementlabs.lmstudio").first)
        let left = { (name: String) in
            let home = directory.url.appending(path: name, directoryHint: .isDirectory)
            return lmStudio.isLeftBehind(in: home, tools: .notKnown)
        }
        try directory.file("alone/.lmstudio/models/lmstudio-community/model.gguf")
        try directory.file("llmster/.lmstudio/.internal/llmster-install-location.json")
        try directory.file("bionic/.lmstudio/apps/bionic/.internal/app-install-location.json")

        #expect(left("alone"))
        #expect(!left("llmster"))
        #expect(!left("bionic"))
    }

    @Test func listsNoMachinesConnectionsAndFavoritesAndSelectsNeither() async throws {
        let noMachine = try MakersApp()
        try noMachine.directory.file("home/.nx/config/player.cfg")
        try noMachine.directory.file("home/Documents/NoMachine/Office.nxs")

        let rows = await noMachine.rows()

        for place in ["home/.nx", "home/Documents/NoMachine"] {
            let row = try #require(rows[noMachine.path(place)], "\(place)")
            #expect(row.match.reason == .documentedByItsMaker)
            #expect(row.match.confidence == .certain)
            #expect(row.match.heldBack == .holdsWorkMadeWithTheApp)
            #expect(!row.match.isRecommended)
        }
    }

    @Test func leavesWhatItsMakerDoesntDocumentOrAnotherAppKeeps() async throws {
        let unused = try MakersApp()
        try unused.directory.file("home/.nx/workspace-data/lock")
        let another = try MakersApp(identifier: "org.example.remote")
        try another.directory.file("home/.nx/config/player.cfg")
        try another.directory.file("home/Documents/NoMachine/Office.nxs")

        #expect(await unused.rows()[unused.path("home/.nx")] == nil)
        let rows = await another.rows()
        #expect(rows[another.path("home/.nx")] == nil)
        #expect(rows[another.path("home/Documents/NoMachine")] == nil)
    }

    @Test func holdsBackOllamasFolderForTheModelsInside() async throws {
        let ollama = try MakersApp(identifier: "com.electron.ollama", name: "Ollama")
        try ollama.directory.file("home/.ollama/models/blobs/sha256-1a2b", bytes: 4_096)
        try ollama.directory.file("home/.ollama/history")

        let row = try #require(await ollama.rows()[ollama.path("home/.ollama")])

        #expect(row.match.heldBack == .holdsModels)
        #expect(!row.match.isRecommended)
    }

    @Test func holdsBackTheConversationsOfMstyAndBoltAI() async throws {
        let apps = [
            ("app.msty.app", "Msty", "home/Library/Application Support/Msty", "msty.db"),
            ("MstyStudio", "MstyStudio", "home/Library/Application Support/MstyStudio",
             "data/workspaces/default/msty.cloud.db"),
            ("co.podzim.BoltGPT", "BoltAI", "home/Library/Application Support/co.podzim.BoltGPT", "data"),
            ("co.podzim.boltai-mobile", "BoltAI", "home/Library/Containers/co.podzim.boltai-mobile",
             "Data/Library/Application Support/co.podzim.boltai-mobile/boltai_v2.sqlite"),
        ]
        for (identifier, name, place, inside) in apps {
            let app = try MakersApp(identifier: identifier, name: name)
            try app.directory.file("\(place)/\(inside)")

            let row = try #require(await app.rows()[app.path(place)], "\(place)")

            #expect(row.match.heldBack == .holdsWorkMadeWithTheApp, "\(place)")
            #expect(!row.match.isRecommended, "\(place)")
        }
    }

    @Test(arguments: [
        ("com.google.antigravity", "Antigravity", ".gemini/antigravity"),
        ("com.google.antigravity-ide", "Antigravity IDE", ".gemini/antigravity-ide"),
    ])
    func holdsBackTheConversationsOfAntigravity(identifier: String, name: String, place: String) async throws {
        let app = try MakersApp(identifier: identifier, name: name)
        for file in ["\(place)/brain/1a2b/task.md", ".gemini/config/mcp_config.json"] {
            try app.directory.file("home/\(file)")
        }

        let rows = await app.rows()

        #expect(Set(rows.keys) == [app.path("home/\(place)")])
        let row = try #require(rows.values.first)
        #expect(row.match.heldBack == .holdsWorkMadeWithTheApp && !row.match.isRecommended)
    }

    @Test func holdsBackTheClipboardHistoryAndChatsOfRaycast() async throws {
        let app = try MakersApp(identifier: "com.raycast.macos", name: "Raycast")
        try app.directory.file("home/Library/Application Support/com.raycast.macos/clipboard.db")

        let row = try #require(await app.rows()[app.path("home/Library/Application Support/com.raycast.macos")])

        #expect(row.match.heldBack == .holdsWorkMadeWithTheApp)
        #expect(!row.match.isRecommended)
    }

    @Test func holdsBackTheConversationsOfOtherChatApps() async throws {
        let apps = [
            ("app.5ire.desktop", "5ire", "home/Library/Application Support/5ire", "Database/PG_VERSION"),
            ("com.nabocorp.witsy", "Witsy", "home/Library/Application Support/Witsy",
             "workspaces/00000000-0000-0000-0000-000000000000/history.json"),
            ("com.wefonk.deepchat", "DeepChat", "home/Library/Application Support/DeepChat", "app_db/agent.db"),
            ("ai.chatall", "ChatALL", "home/Library/Application Support/ChatALL",
             "IndexedDB/app_chatall_0.indexeddb.leveldb/CURRENT"),
            ("notfullin.com.macai", "macai", "home/Library/Containers/notfullin.com.macai",
             "Data/Library/Application Support/macaiDataModel.sqlite"),
            ("com.kevinhermawan.Ollamac", "Ollamac", "home/Library/Containers/com.kevinhermawan.Ollamac",
             "Data/Library/Application Support/default.store"),
        ]
        for (identifier, name, place, inside) in apps {
            let app = try MakersApp(identifier: identifier, name: name)
            try app.directory.file("\(place)/\(inside)")

            let row = try #require(await app.rows()[app.path(place)], "\(place)")

            #expect(row.match.heldBack == .holdsWorkMadeWithTheApp, "\(place)")
            #expect(!row.match.isRecommended, "\(place)")
        }
    }

    @Test func listsOsaurusModelsAndChatsAndSelectsNeither() async throws {
        let osaurus = try MakersApp(identifier: "com.dinoki.osaurus", name: "Osaurus")
        try osaurus.directory.file("home/MLXModels/mlx-community/Qwen3-4B-4bit/model.safetensors", bytes: 4_096)
        try osaurus.directory.file("home/.osaurus/chats.sqlite")

        let rows = await osaurus.rows()

        let models = try #require(rows[osaurus.path("home/MLXModels")])
        #expect(models.match.reason == .documentedByItsMaker)
        #expect(models.match.heldBack == .holdsModels)
        let chats = try #require(rows[osaurus.path("home/.osaurus")])
        #expect(chats.match.heldBack == .holdsWorkMadeWithTheApp)
        #expect(!models.match.isRecommended && !chats.match.isRecommended)
    }
}
