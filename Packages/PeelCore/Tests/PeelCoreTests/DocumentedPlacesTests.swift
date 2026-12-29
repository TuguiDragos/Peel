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

    @Test func listsEveryFolderT3CodeKeepsAndHoldsBackTheOneWithItsConversations() async throws {
        let app = try MakersApp(identifier: "com.t3tools.t3code", name: "T3 Code (Beta)")
        let support = "home/Library/Application Support"
        let profiles = ["t3code-v2", "T3 Code (Alpha)", "t3code-backend-recovery"].map { "\(support)/\($0)" }
        for file in profiles.map({ "\($0)/Local State" }) + ["home/.t3/userdata/statev2.sqlite", "home/.t3x/notes"] {
            try app.directory.file(file)
        }

        let rows = await app.rows()

        #expect(rows.count == profiles.count + 1)
        #expect(rows[app.path("home/.t3")]?.match.heldBack == .holdsWorkMadeWithTheApp)
        for profile in profiles { #expect(rows[app.path(profile)]?.match.isRecommended == true, "\(profile)") }
    }

    /// The app keeps its command in its home, linked from `~/.local/bin`. The command installed alone is a file there,
    /// which runs the versions it downloads into the same home.
    @Test func theHomeOfT3CodeIsLeftBehindOnceNoOtherT3UsesIt() throws {
        let directory = try TemporaryDirectory()
        let home = try directory.directory("home/.local/bin").deletingLastPathComponent().deletingLastPathComponent()
        let environment = SearchEnvironment(homeDirectory: home, rootDirectory: try directory.directory("root"))
        let place = try #require(DocumentedPlaces.of(identifier: "com.t3tools.t3code").first)
        let isLeftBehind = {
            let commands = CommandLineTools.read(environment: environment, cellar: nil)
            return place.isLeftBehind(
                in: home,
                tools: InstalledTools(formulae: [], commands: commands?.names, commandPlaces: commands?.places)
            )
        }
        #expect(place.place == ".t3" && isLeftBehind() && !place.isLeftBehind(in: home, tools: .notKnown))

        let script = try directory.file("home/.t3/bin/t3", contents: Data("#!/bin/sh\n".utf8))
        chmod(script.path(percentEncoded: false), 0o755)
        let command = home.appending(path: ".local/bin/t3")
        try FileManager.default.createSymbolicLink(at: command, withDestinationURL: script)
        #expect(CommandLineTools.read(environment: environment, cellar: nil)?.names == ["t3"] && isLeftBehind())

        let versions = try directory.directory("home/.t3/runtime/versions")
        #expect(!isLeftBehind())

        try FileManager.default.removeItem(at: versions)
        try FileManager.default.removeItem(at: command)
        try FileManager.default.copyItem(at: script, to: command)
        #expect(!isLeftBehind())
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

    @Test func listsTheInstallationsAndTheSharedFolderOfComfyDesktopAndSelectsNeither() async throws {
        let comfy = try MakersApp(identifier: "com.todesktop.241012ess7yxs0e", name: "Comfy Desktop")
        try comfy.directory.file("home/ComfyUI-Installs/Main/ComfyUI/user/default/workflows/Portrait.json")
        try comfy.directory.file("home/ComfyUI-Shared/output/Portrait.png")

        let rows = await comfy.rows()

        for place in ["home/ComfyUI-Installs", "home/ComfyUI-Shared"] {
            let row = try #require(rows[comfy.path(place)], "\(place)")
            #expect(row.match.reason == .documentedByItsMaker)
            #expect(row.match.heldBack == .holdsWorkMadeWithTheApp && !row.match.isRecommended)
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
