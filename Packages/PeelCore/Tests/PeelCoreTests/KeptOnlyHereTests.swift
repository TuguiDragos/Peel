import Foundation
@testable import PeelCore
import PeelPrivileged
import Testing

struct KeptOnlyHereTests {
    private let home = "/Users/me"

    /// Timed beside a reading of the same paths on the same thread, so a Mac busy with other work slows both alike.
    @Test func aQuestionCostsAFewReadingsOfItsPathHoweverManyPlacesThereAre() {
        let paths = (0..<5000).map { "\(home)/Library/Application Support/org.example.app\($0)/data" }
        let ratios = (0..<3).map { _ in
            let reading = processorTime {
                for path in paths { _ = PathComponents.of((path as NSString).standardizingPath.lowercased()) }
            }
            let asking = processorTime {
                for path in paths { _ = KeptOnlyHere.reason(for: path, home: home, root: "/") }
            }
            return asking / reading
        }
        #expect(ratios.contains { $0 < 15 }, "\(ratios)")
    }

    @Test func knowsEachPlaceWhatIsInsideAndTheAppsFolderAroundIt() {
        let held: [(String, HoldBack)] = [
            ("Library/Group Containers/2E337YPCZY.airmail", .holdsLocalMail),
            ("Library/Group Containers/UBF8T346G9.Office/Outlook", .holdsLocalMail),
            ("Library/Thunderbird", .holdsLocalMail),
            ("Library/Thunderbird/Profiles/abcd1234.default/Mail/Local Folders/Inbox", .holdsLocalMail),
            ("Library/Application Support/Signal/sql/db.sqlite", .holdsMessageHistory),
            ("Library/Application Support/riot", .holdsMessageHistory),
            ("Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram", .holdsMessageHistory),
            ("Library/Group Containers/group.net.whatsapp.WhatsApp.shared", .holdsMessageHistory),
            ("Library/Group Containers/group.net.whatsapp.WhatsApp.shared/ChatStorage.sqlite", .holdsMessageHistory),
            ("Library/Group Containers/2BUA8C4S2C.com.agilebits", .holdsPasswordsOrCodes),
            ("Library/Group Containers/2BUA8C4S2C.com.agilebits/Library/Application Support/1Password/Backups",
             .holdsPasswordsOrCodes),
            ("Library/Group Containers/group.strongbox.mac.mcguill", .holdsPasswordsOrCodes),
            ("Library/Containers/io.ente.auth.mac", .holdsPasswordsOrCodes),
            ("Library/Application Support/Firefox", .holdsPasswordsOrCodes),
            ("Library/Application Support/Firefox/Profiles/abcd1234.default-release/logins.json", .holdsPasswordsOrCodes),
            ("Library/Application Support/Waterfox", .holdsPasswordsOrCodes),
            ("Library/Application Support/zen/Profiles/pzrcsk7e.Default (release)/logins.json", .holdsPasswordsOrCodes),
            ("Library/Application Support/Floorp/Profiles/y5yiweov.default-default/key4.db", .holdsPasswordsOrCodes),
            ("Library/Application Support/librewolf", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/LibreWolf/Profiles/7pwj3wse.default-default/places.sqlite", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MullvadBrowser", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/TorBrowser-Data", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/TorBrowser-Data/Tor/onion-auth", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Google/Chrome", .holdsPasswordsOrCodes),
            ("Library/Application Support/Google/Chrome/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Google/Chrome Canary", .holdsPasswordsOrCodes),
            ("Library/Application Support/Chromium/Default", .holdsPasswordsOrCodes),
            ("Library/Application Support/BraveSoftware/Brave-Browser/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/BraveSoftware/Brave-Origin-Nightly", .holdsPasswordsOrCodes),
            ("Library/Application Support/com.operasoftware.Opera/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Microsoft Edge", .holdsPasswordsOrCodes),
            ("Library/Application Support/Microsoft Edge/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Microsoft Edge Canary/Default", .holdsPasswordsOrCodes),
            ("Library/Application Support/Vivaldi/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Thorium", .holdsPasswordsOrCodes),
            ("Library/Application Support/Comet/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Yandex", .holdsPasswordsOrCodes),
            ("Library/Application Support/Yandex/YandexBrowser/Default/Ya Passman Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Arc/User Data/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Arc/StorableSidebar.json", .holdsPasswordsOrCodes),
            ("Library/Application Support/Dia", .holdsPasswordsOrCodes),
            ("Library/Application Support/com.duckduckgo.macos.browser", .holdsPasswordsOrCodes),
            ("Library/Application Support/DuckDuckGo", .holdsPasswordsOrCodes),
            ("Library/Containers/com.duckduckgo.macos.browser", .holdsPasswordsOrCodes),
            ("Library/Application Support/Ardia", .holdsPasswordsOrCodes),
            ("Library/Containers/com.sigmaos.sigmaos.macos", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/RetroArch/saves/Example.srm", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/PCSX2/memcards/Mcd001.ps2", .holdsWorkMadeWithTheApp),
            (".config/ppsspp/PSP/SAVEDATA/EXAMPLE00001", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/rpcs3/dev_hdd0/home/00000001/savedata", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Cemu/mlc01/usr/save", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Azahar/sdmc", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Citra/nand", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Lime3DS/states", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Orion/Defaults/favourites.plist", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Orion/profiles", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Herd", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Herd/config/services/mysql/data", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Plex Media Server/Plug-in Support/Databases", .holdsWorkMadeWithTheApp),
            ("Library/Preferences/com.plexapp.plexmediaserver.plist", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Neo4j Desktop/Application/relate-data/dbmss", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/neo4j-desktop/Application/data", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/UniFi/data/db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Jan", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Jan/data/threads/01J0", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Jan/data/assistants/jan", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Jan/data/agent-workspace/memory", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Jan/data/agent-workspace/skills", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Jan/data/agent-workspace/subagents", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/open-webui/data/webui.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Ollama", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Ollama/db.sqlite", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/CherryStudio", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/CherryStudio/Data/cherrystudio.sqlite", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.pais.handy", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.pais.handy/history.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.pais.handy/recordings/handy-1.wav", .holdsWorkMadeWithTheApp),
            (".lmstudio", .holdsWorkMadeWithTheApp),
            (".lmstudio/conversations/1734567890123.conversation.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/anythingllm-desktop", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/anythingllm-desktop/storage/anythingllm.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/anythingllm-desktop/storage/documents/custom-documents", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/anythingllm-desktop/storage/direct-uploads/notes.txt", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/anythingllm-desktop/storage/plugins/agent-skills", .holdsWorkMadeWithTheApp),
            (".osaurus", .holdsWorkMadeWithTheApp),
            (".t3", .holdsWorkMadeWithTheApp), (".t3/projects/tide", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MacWhisper", .holdsWorkMadeWithTheApp),
            (
                "Library/Containers/com.goodsnooze.MacWhisper/Data/Library/Application Support/MacWhisper",
                .holdsWorkMadeWithTheApp
            ),
            ("superwhisper", .holdsWorkMadeWithTheApp), ("superwhisper/recordings", .holdsWorkMadeWithTheApp),
            ("Documents/superwhisper", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.prakashjoshipax.VoiceInk", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.prakashjoshipax.VoiceInk/default.store", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.prakashjoshipax.VoiceInk/Recordings/1a2b.wav", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Buzz", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Claude", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Claude/local-agent-mode-sessions/local_1/outputs/report.docx", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Claude/vm_bundles/data.img", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Claude-3p/local-agent-mode-sessions", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Zed", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Zed/threads/threads.db", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/2BBY89MBSN.dev.warp", .holdsWorkMadeWithTheApp),
            (
                "Library/Group Containers/2BBY89MBSN.dev.warp/Library/Application Support/dev.warp.Warp-Stable",
                .holdsWorkMadeWithTheApp
            ),
            (".cursor/mcp.json", .holdsSignIns),
            ("Library/Application Support/Buzz/Buzz.sqlite", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Msty", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Msty/msty.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MstyStudio", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MstyStudio/data/workspaces/default/msty.cloud.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/co.podzim.BoltGPT", .holdsWorkMadeWithTheApp),
            ("Library/Containers/co.podzim.boltai-mobile", .holdsWorkMadeWithTheApp),
            (
                "Library/Containers/co.podzim.boltai-mobile/Data/Library/Application Support/co.podzim.boltai-mobile/boltai_v2.sqlite",
                .holdsWorkMadeWithTheApp
            ),
            ("Library/Application Support/5ire/Database/PG_VERSION", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/5ire/5ire.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Witsy/workspaces", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Witsy/history.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/DeepChat/app_db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/ChatALL/IndexedDB", .holdsWorkMadeWithTheApp),
            ("Library/Containers/notfullin.com.macai", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.kevinhermawan.Ollamac", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Little Snitch", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/nomic.ai/GPT4All", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/nomic.ai/GPT4All/gpt4all-1234.chat", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Topaz Labs LLC/Topaz Photo", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Topaz Labs LLC/Topaz Photo/Presets/Portrait.tpp", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MacUpdater/Firefox 140.0.app", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Version Tracker", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/AutoBrew", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/AutoBrew/Snapshots/org.example.notes", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/group.com.criminalbird.typeface", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Syncthing", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Syncthing/key.pem", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.Microsoft.Word", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.microsoft.Word/Data/Library/Preferences/AutoRecovery/Report.docx",
             .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.Microsoft.Powerpoint/Data/Library/Preferences/AutoRecovery", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.microsoft.Excel/Data/Library/Application Support/Microsoft", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/OpenEmu/BSNES/Battery Saves/Game.srm", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Dolphin", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Dolphin/GC/USA/Card A", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Dolphin/Wii/title", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Dolphin/StateSaves/GALE01.s01", .holdsWorkMadeWithTheApp),
            (".pgpass", .holdsPasswordsOrCodes),
            (".vault-token", .holdsSignIns),
            (".mc/config.json", .holdsSignIns),
            (".cloudflared/cert.pem", .holdsSignIns),
            (".gitlab-runner/config.toml", .holdsSignIns),
            (".jenkins", .holdsPasswordsOrCodes),
            (".jenkins/secrets/master.key", .holdsPasswordsOrCodes),
            (".n8n/config", .holdsPasswordsOrCodes),
            (".duckdb/stored_secrets/s3.duckdb_secret", .holdsSignIns),
            (".mcp-auth/mcp-remote-0.1.37/1234_tokens.json", .holdsSignIns),
            (".boto", .holdsSignIns),
            (".gemini/oauth_creds.json", .holdsSignIns),
            (".config/configstore/firebase-tools.json", .holdsSignIns),
            ("Library/Application Support/ngrok/ngrok.yml", .holdsSignIns),
            ("Library/Preferences/com.carriez.RustDesk", .holdsPasswordsOrCodes),
            ("Library/Preferences/com.carriez.RustDesk/peers/123456789.toml", .holdsPasswordsOrCodes),
            ("Library/Application Support/com.tinyapp.TablePlus", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.tinyapp.TablePlus/Data/Connections.plist", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.sequel-ace.sequel-ace", .holdsWorkMadeWithTheApp),
            (
                "Library/Containers/com.sequel-ace.sequel-ace/Data/Library/Application Support/Sequel Ace/Data/Favorites.plist",
                .holdsWorkMadeWithTheApp
            ),
            ("Library/Application Support/MongoDB Compass", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MongoDB Compass/Connections/0f6c.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/MongoDB Compass/DataModelDescriptions/1a2b.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.proxyman.NSProxy", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.proxyman.NSProxy/user-data-backups/a.zip", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/BBEdit", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/BBEdit/Notes.bbnotebookd", .holdsWorkMadeWithTheApp),
            ("Library/BBEdit", .holdsWorkMadeWithTheApp),
            ("Library/BBEdit/Auto-Save Recovery/a.bbautosave", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.barebones.bbedit", .holdsWorkMadeWithTheApp),
            (
                "Library/Application Support/Blackmagic Design/DaVinci Resolve/Resolve Disk Database",
                .holdsWorkMadeWithTheApp
            ),
            ("Projects/Resolve Disk Database", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/HUAQ24HBR6.dev.orbstack", .holdsVirtualMachines),
            ("Library/Group Containers/HUAQ24HBR6.dev.orbstack/data/data.img", .holdsVirtualMachines),
            ("Library/Containers/com.docker.docker/Data/vms/0/data/Docker.raw", .holdsVirtualMachines),
            ("Library/Application Support/rancher-desktop/lima/0/diffdisk", .holdsVirtualMachines),
            ("Library/Application Support/rancher-desktop/snapshots/a1b2", .holdsVirtualMachines),
            (
                "Library/Group Containers/4C6364ACXT.com.parallels.desktop.appstore/Shared/Parallels/Windows 11.pvm",
                .holdsVirtualMachines
            ),
            ("Parallels/Windows 11.pvm", .holdsVirtualMachines),
            ("Library/Application Support/CrossOver/Bottles/Steam/drive_c", .holdsVirtualMachines),
            ("Library/Application Support/Tunnelblick/Configurations/work.tblk", .holdsVPNConnections),
            ("Library/Application Support/Viscosity", .holdsVPNConnections),
            ("Library/Application Support/Steam", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Steam/userdata/123/570/remote", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/unity.ExampleGames.Tide", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/unity.Example Games.Tide Pools/save1.dat", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/minecraft", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/minecraft/saves/New World/level.dat", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/minecraft/screenshots/2026-10-25_21.04.12.png", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/PrismLauncher", .holdsWorkMadeWithTheApp),
            (
                "Library/Application Support/PrismLauncher/instances/1.21.4/minecraft/saves/New World/level.dat",
                .holdsWorkMadeWithTheApp
            ),
            ("Library/Application Support/Ryujinx", .holdsWorkMadeWithTheApp),
            (".config/Ryujinx/bis/user/save/0000000000000001/0/main", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Godot", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Godot/app_userdata/Tide Pools/save.dat", .holdsWorkMadeWithTheApp),
            (".config/ExampleValley/Saves", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Session", .holdsMessageHistory),
            ("Library/Containers/com.wearezeta.zclient.mac", .holdsMessageHistory),
            ("Library/Application Support/DeltaChat", .holdsMessageHistory),
            ("Library/Application Support/DeltaChat/accounts/1a2b/dc.db", .holdsMessageHistory),
            ("Library/Containers/chat.delta.desktop.electron", .holdsMessageHistory),
            (".local/share/simplex/simplex_v1_chat.db", .holdsMessageHistory),
            ("Library/Application Support/nheko", .holdsMessageHistory),
            ("Library/Application Support/Signal Beta/sql/db.sqlite", .holdsMessageHistory),
            ("Library/Containers/com.tencent.qq", .holdsMessageHistory),
            ("Library/Containers/com.tencent.xinWeChat", .holdsMessageHistory),
            ("Library/Application Support/Termius/IndexedDB", .holdsPasswordsOrCodes),
            ("Library/Application Support/Pale Moon/Profiles/a.default/key3.db", .holdsPasswordsOrCodes),
            ("Library/Application Support/SeaMonkey", .holdsPasswordsOrCodes),
            ("Library/Application Support/com.operasoftware.OperaGX/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/com.operasoftware.OperaNext", .holdsPasswordsOrCodes),
            ("Library/Application Support/com.operasoftware.OperaDeveloper", .holdsPasswordsOrCodes),
            ("Library/Application Support/Vivaldi Snapshot", .holdsPasswordsOrCodes),
            ("Library/Application Support/BrowserOS/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/OpenVPN Connect", .holdsVPNConnections),
            ("Library/Application Support/io.github.clash-verge-rev.clash-verge-rev", .holdsVPNConnections),
            ("Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/profiles/a.yaml", .holdsVPNConnections),
            ("Library/Application Support/jellyfin/data/jellyfin.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Kodi", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Kodi/userdata/Database/MyVideos131.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.tinyapp.DBngin", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.tinyapp.DBngin/Engines/redis/1A2B/dump.rdb", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/5U8NS4GX82.dayoneapp2", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.omnigroup.OmniFocus4", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.omnigroup.OmniFocus4/Data/Library/Application Support/OmniFocus/Backups", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.omnigroup.OmniFocus3", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.omnigroup.OmniFocus3.MacAppStore", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.omnigroup.OmniFocus2", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.omnigroup.OmniFocus2.MacAppStore", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.ranchero.NetNewsWire-Evergreen", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/info.eurocomp.Timing2/SQLite.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/info.eurocomp.Timing", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/info.eurocomp.Timing-lite", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/info.eurocomp.Timing-setapp", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/activitywatch", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/AFFiNE/workspaces/local", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/anytype", .holdsWorkMadeWithTheApp),
            ("Library/Containers/com.moneymoney-app.retail", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Alfred/Alfred.alfredpreferences", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Keyboard Maestro", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/BetterTouchTool", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/espanso", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/espanso/match/base.yml", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Hazel", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/com.elgato.StreamDeck", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Typinator", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/TextMate", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/TextMate/Bundles/Mine.tmbundle", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Blender/5.3/scripts/presets", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Beekeeper Studio/app.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/beekeeper-studio", .holdsWorkMadeWithTheApp),
            ("Library/Containers/at.eggerapps.Postico", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Sequel Pro/Data/Favorites.plist", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/G69SCX94XU.duck", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/tabby/config.yaml", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/SourceTree", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Postman", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Insomnia", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Duplicati", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Vorta", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/chatbox", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/chatbox/chatbox-data.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/xyz.chatboxapp.app", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/xyz.chatboxapp.app/config.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/xyz.chatboxapp.app/chatbox-databases/chatbox_kb.db", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/xyz.chatboxapp.ce", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/xyz.chatboxapp.ce/chatbox-blobs/session-1", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Google/DriveFS", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Google/DriveFS/lost_and_found/1a2b/report.pdf", .holdsWorkMadeWithTheApp),
            (".nx", .holdsWorkMadeWithTheApp),
            (".nx/config/player.cfg", .holdsWorkMadeWithTheApp),
            ("Documents/NoMachine", .holdsWorkMadeWithTheApp),
            ("Documents/NoMachine/Office.nxs", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/net.imput.helium", .holdsPasswordsOrCodes),
            ("Library/Application Support/net.imput.helium/Default/Login Data", .holdsPasswordsOrCodes),
            ("Library/Application Support/Postgres/var-17", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/JLMPQHK86H.com.culturedcode.ThingsMac", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/9K33E3U3T4.net.shinyfrog.bear", .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/9K33E3U3T4.net.shinyfrog.bear/Application Data/database.sqlite",
             .holdsWorkMadeWithTheApp),
            ("Library/Group Containers/JLMPQHK86H.com.culturedcode.ThingsMac/ThingsData-1A2B3/Things Database.thingsdatabase",
             .holdsWorkMadeWithTheApp),
            ("Library/Application Support/.com.example.notes.backups", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Example/Backups", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/obs-studio", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/obs-studio/basic/scenes/Untitled.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/LibreOffice", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/LibreOffice/4/user/basic/Standard/Module1.xba", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/OpenOffice/4/user/template/Letter.ott", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/iTerm2", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/iTerm2/Scripts/AutoLaunch/hello.py", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/iTerm2/DynamicProfiles/Work.json", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Sublime Text", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Sublime Text/Packages/User/Notes.sublime-snippet", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Sublime Text 3/Packages/User/plugin.py", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Transmission", .holdsTorrents),
            ("Library/Application Support/Transmission/Transfers.plist", .holdsTorrents),
            ("Library/Application Support/qBittorrent", .holdsTorrents),
            ("Library/Application Support/qBittorrent/BT_backup/1a2b.fastresume", .holdsTorrents),
            ("Library/Application Support/qBittorrent/torrents.db", .holdsTorrents),
            ("Library/Application Support/BiglyBT/active/1a2b.dat", .holdsTorrents),
            (".config/deluge", .holdsTorrents), (".config/deluge/state/torrents.fastresume", .holdsTorrents),
            ("Library/Application Support/Motrix/download.session", .holdsTorrents),
            ("Library/Application Support/WebTorrent/Torrents/1a2b.torrent", .holdsTorrents),
            ("Library/Application Support/Eltima Software/Folx3/Folx3Data.storedata", .holdsTorrents),
            ("Library/Application Support/Eltima Software/Folx/TorrentFiles/1a2b.torrent", .holdsTorrents),
            (".docker/config.json", .holdsSignIns), (".docker/contexts/tls/0123/docker/key.pem", .holdsSignIns),
            (".docker/machine/certs/key.pem", .holdsSignIns), (".cargo/credentials", .holdsSignIns),
            (".cargo/credentials.toml", .holdsSignIns), (".pypirc", .holdsSignIns),
            (".gem/credentials", .holdsSignIns), (".local/share/gem/credentials", .holdsSignIns),
            (".composer/auth.json", .holdsSignIns), (".config/gcloud/credentials.db", .holdsSignIns),
            ("Library/Application Support/io.datasette.llm/keys.json", .holdsSignIns),
            ("Library/Application Support/io.datasette.llm/logs.db", .holdsWorkMadeWithTheApp),
            (".azure/msal_token_cache.json", .holdsSignIns), (".terraform.d/credentials.tfrc.json", .holdsSignIns),
            ("Library/Application Support/CrashPlan/backupArchives", .holdsWorkMadeWithTheApp),
        ]
        for (path, reason) in held {
            #expect(KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") == reason, "\(path)")
        }
        let heldOnTheMac: [(String, HoldBack)] = [
            ("Library/Application Support/ZeroTier", .holdsVPNConnections),
            ("Library/Application Support/ZeroTier/One/identity.secret", .holdsVPNConnections),
            ("Library/Application Support/Tunnelblick", .holdsVPNConnections),
            ("Library/Application Support/Tunnelblick/Shared/Office.tblk", .holdsVPNConnections),
            ("Library/Application Support/Tunnelblick/Backup/Deployed/Office.tblk", .holdsVPNConnections),
            ("Library/Application Support/appsolute/MAMP PRO", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Objective Development/Little Snitch", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/Objective Development/Little Snitch/rules.xpl", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/appsolute/MAMP PRO/db/mysql80/shop", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/CrashPlan", .holdsWorkMadeWithTheApp),
            ("Library/Application Support/CrashPlan/backupArchives/671234567890", .holdsWorkMadeWithTheApp),
            ("Applications/MAMP", .holdsWorkMadeWithTheApp),
            ("Applications/MAMP/htdocs/shop/index.php", .holdsWorkMadeWithTheApp),
            ("Applications/XAMPP", .holdsWorkMadeWithTheApp),
            ("Applications/XAMPP/xamppfiles/htdocs", .holdsWorkMadeWithTheApp),
        ]
        for (path, reason) in heldOnTheMac {
            #expect(KeptOnlyHere.reason(for: "/\(path)", home: home, root: "/") == reason, "\(path)")
        }
    }

    @Test func aLinkToAFolderKeptElsewhereHoldsNothingItself() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        try directory.file("Disk/ppsspp/PSP/SAVEDATA/a.bin")
        try directory.directory(".config")
        try FileManager.default.createSymbolicLink(
            at: directory.url.appending(path: ".config/ppsspp"),
            withDestinationURL: directory.url.appending(path: "Disk/ppsspp")
        )
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }

        #expect(reason(".config/ppsspp") == nil)
        #expect(reason(".config/ppsspp/PSP") == .holdsWorkMadeWithTheApp)
    }

    @Test func holdsTheFolderOfAnAnyDeskOnlyWhileItKeepsTheIDThere() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        _ = try directory.file(".anydesk/user.conf")

        #expect(KeptOnlyHere.reason(for: "\(home)/.anydesk", home: home, root: "/") == nil)
        #expect(KeptOnlyHere.reason(for: "\(home)/.anydesk/user.conf", home: home, root: "/") == nil)
        _ = try directory.file(".anydesk/service.conf")
        #expect(KeptOnlyHere.reason(for: "\(home)/.anydesk", home: home, root: "/") == .holdsTheIDOfThisMac)
        #expect(KeptOnlyHere.reason(for: "\(home)/.anydesk/service.conf", home: home, root: "/") == .holdsTheIDOfThisMac)
        #expect(KeptOnlyHere.reason(for: "\(home)/.anydesk/user.conf", home: home, root: "/") == nil)
    }

    @Test func holdsTheContainerOfAnAppGroupWhileDocumentsAreInIt() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let groups = "Library/Group Containers"
        for file in [
            "ABCDE12345.org.example.journal/Data/Documents/Journal.sqlite", "group.org.example.notes/Documents/Notes.db",
            "group.org.example.shown/Documents/.DS_Store", "group.org.example.state/Library/Caches/Documents/a.bin",
        ] { try directory.file("\(groups)/\(file)") }
        let reason = { (path: String) in
            KeptOnlyHere.reason(for: "\(home)/\(groups)/\(path)", home: home, root: "/")
        }

        #expect(reason("ABCDE12345.org.example.journal/") == .holdsWorkMadeWithTheApp)
        #expect(reason("group.org.example.notes") == .holdsWorkMadeWithTheApp)
        for free in ["group.org.example.shown", "group.org.example.state", "group.org.example.gone", ""] {
            #expect(reason(free) == nil, "\(free)")
        }
    }

    @Test func holdsTheFolderOfDashOnlyWhileTheSnippetsAreThere() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let dash = "Library/Application Support/Dash"
        try directory.file("\(dash)/Data/Example.docset/Contents/Info.plist")
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }

        #expect(reason(dash) == nil)
        try directory.file("\(dash)/library.dash")
        #expect(reason(dash) == .holdsWorkMadeWithTheApp)
        #expect(reason("\(dash)/Data") == nil)
    }

    @Test func holdsTheEnvironmentsMadeInJupyterLabAndNotTheOneItInstalls() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        try directory.file("Library/jupyterlab-desktop/jlab_server/conda-meta/history")
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }

        #expect(reason("Library/jupyterlab-desktop") == nil)
        try directory.file("Library/jupyterlab-desktop/envs/maps/pyvenv.cfg")
        #expect(reason("Library/jupyterlab-desktop") == .holdsWorkMadeWithTheApp)
        #expect(reason("Library/jupyterlab-desktop/envs/maps") == .holdsWorkMadeWithTheApp)
        #expect(reason("Library/jupyterlab-desktop/jlab_server") == nil)
    }

    @Test func holdsTheConversationsAndCheckpointsOfGeminiCLI() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".gemini/settings.json")

        #expect(reason(".gemini") == nil)
        _ = try directory.file(".gemini/tmp/peel/chats/session-1.json")
        #expect(reason(".gemini") == .holdsWorkMadeWithTheApp)
        #expect(reason(".gemini/tmp/peel/chats/session-1.json") == .holdsWorkMadeWithTheApp)
        #expect(reason(".gemini/history/peel") == .holdsWorkMadeWithTheApp)
        #expect(reason(".cache/.gemini/tmp/peel/chats") == .holdsWorkMadeWithTheApp)
    }

    @Test func holdsTheConversationsAndSignInsOfQwenCode() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".qwen/settings.json")

        #expect(reason(".qwen") == nil)
        _ = try directory.file(".qwen/projects/-Users-me-peel/chats/session-1.jsonl")
        #expect(reason(".qwen") == .holdsWorkMadeWithTheApp)
        #expect(reason(".qwen/projects/-Users-me-peel/chats/session-1.jsonl") == .holdsWorkMadeWithTheApp)
        #expect(reason(".qwen/tmp/0a1b/checkpoints") == .holdsWorkMadeWithTheApp)
        #expect(reason(".qwen/memory.md") == .holdsWorkMadeWithTheApp)
        #expect(reason(".qwen/oauth_creds.json") == .holdsSignIns)
        #expect(reason(".qwen/mcp-oauth-tokens.json") == .holdsSignIns)
    }

    @Test func holdsTheConversationsAndSignInsOfGrok() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".grok/config.toml")
        _ = try directory.file(".grok/plugins/tool/plugin.toml")

        #expect(reason(".grok") == nil)
        _ = try directory.file(".grok/sessions/Users-me-peel/0193f1a2/session.jsonl")
        #expect(reason(".grok") == .holdsWorkMadeWithTheApp)
        #expect(reason(".grok/sessions/Users-me-peel/0193f1a2/session.jsonl") == .holdsWorkMadeWithTheApp)
        #expect(reason(".grok/memory/MEMORY.md") == .holdsWorkMadeWithTheApp)
        #expect(reason(".grok/memory-v2/topics") == .holdsWorkMadeWithTheApp)
        #expect(reason(".grok/skills/commit/SKILL.md") == .holdsWorkMadeWithTheApp)
        #expect(reason(".grok/auth.json") == .holdsSignIns)
        #expect(reason(".grok/mcp_credentials.json") == .holdsSignIns)
        #expect(reason(".grok/plugins/tool") == nil)
    }

    @Test func holdsTheSessionsSecretsAndMemoryOfGoose() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".config/goose/config.yaml")
        _ = try directory.file(".local/share/goose/models/ggml-small.bin")

        #expect(reason(".config/goose") == nil)
        #expect(reason(".local/share/goose") == nil)
        _ = try directory.file(".local/share/goose/sessions/sessions.db")
        _ = try directory.file(".config/goose/memory/general.txt")
        #expect(reason(".local/share/goose") == .holdsWorkMadeWithTheApp)
        #expect(reason(".config/goose") == .holdsWorkMadeWithTheApp)
        #expect(reason(".config/goose/secrets.yaml") == .holdsSignIns)
    }

    @Test func holdsTheProjectsOfTheJanAgent() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".jan/config.toml")

        #expect(reason(".jan") == nil)
        _ = try directory.file(".jan/projects/app-1a2b/memory/MEMORY.md")
        #expect(reason(".jan") == .holdsWorkMadeWithTheApp)
        #expect(reason(".jan/projects/app-1a2b/agent.toml") == .holdsWorkMadeWithTheApp)
        #expect(reason(".jan/config.toml") == nil)
    }

    @Test func holdsTheSessionsAndKeysOfContinue() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".continue/index/index.sqlite")
        _ = try directory.file(".continue/index/globalContext.json")

        #expect(reason(".continue") == nil)
        _ = try directory.file(".continue/sessions/sessions.json")
        #expect(reason(".continue") == .holdsWorkMadeWithTheApp)
        #expect(reason(".continue/sessions/sessions.json") == .holdsWorkMadeWithTheApp)
        for item in [".env", "config.yaml", "config.json"] {
            #expect(reason(".continue/\(item)") == .holdsSignIns)
        }
        #expect(reason(".continue/index") == nil)
    }

    @Test func holdsTheImagesHistoryAndImportedModelsOfDiffusionBee() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".diffusionbee/downloaded_assets/sd-v1-5/model.tdict")

        #expect(reason(".diffusionbee") == nil)
        _ = try directory.file(".diffusionbee/app_data_2.json")
        #expect(reason(".diffusionbee") == .holdsWorkMadeWithTheApp)
        for item in ["images/1.png", "inp_images/0.42.png", "imported_models/m.tdict", "custom_models/m.tdict", "data.json"] {
            #expect(reason(".diffusionbee/\(item)") == .holdsWorkMadeWithTheApp)
        }
        #expect(reason(".diffusionbee/downloaded_assets") == nil)
        #expect(reason(".diffusionbee/downloads") == nil)
    }

    @Test func holdsWhatAPersonMadeWithComfyDesktopMochiDiffusionAndEXOAndNotTheModelsBesideIt() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        let folders = ["ComfyUI-Shared", "MochiDiffusion", ".exo"]
        for folder in folders { _ = try directory.file("\(folder)/models/sd/model.safetensors") }
        #expect(folders.allSatisfy { reason($0) == nil })

        for made in [
            "ComfyUI-Shared/input/1.png", "ComfyUI-Shared/output/1.png", "ComfyUI-Shared/benchmarks/run.json",
            "MochiDiffusion/images/1.png", ".exo/custom_model_cards/mine.toml",
        ] {
            _ = try directory.file(made)
            #expect(reason(made) == .holdsWorkMadeWithTheApp, "\(made)")
        }

        #expect((folders + ["ComfyUI-Installs"]).allSatisfy { reason($0) == .holdsWorkMadeWithTheApp })
        #expect(folders.allSatisfy { reason("\($0)/models") == nil })
    }

    @Test func holdsTheDataAndSecretsOfLocalAI() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file(".localai/launcher.json")
        _ = try directory.file(".localai/models/qwen3-8b.gguf")

        #expect(reason(".localai") == nil)
        _ = try directory.file(".localai/data/chats/1.json")
        #expect(reason(".localai") == .holdsWorkMadeWithTheApp)
        #expect(reason(".localai/data/chats/1.json") == .holdsWorkMadeWithTheApp)
        #expect(reason(".localai/secrets.json") == .holdsSignIns)
        #expect(reason(".localai/models") == nil)
    }

    @Test func holdsTheProfilesOfPritunl() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (path: String) in KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") }
        _ = try directory.file("Library/Application Support/pritunl/pritunl.log")

        #expect(reason("Library/Application Support/pritunl") == nil)
        _ = try directory.file("Library/Application Support/pritunl/profiles/0123.ovpn")
        #expect(reason("Library/Application Support/pritunl") == .holdsVPNConnections)
        #expect(reason("Library/Application Support/pritunl/profiles/0123.ovpn") == .holdsVPNConnections)
        #expect(reason("Library/Application Support/pritunl/pritunl.log") == nil)
    }

    @Test func holdsTheFolderOfAToolOnlyWhileItHoldsASignIn() throws {
        let directory = try TemporaryDirectory()
        let home = directory.url.path(percentEncoded: false)
        let reason = { (folder: String) in KeptOnlyHere.reason(for: "\(home)/\(folder)", home: home, root: "/") }
        let folders = [".docker", ".cargo", ".cursor"]
        _ = try directory.file(".docker/cli-plugins/docker-compose")
        _ = try directory.file(".cargo/bin/cargo")
        _ = try directory.file(".cursor/extensions/extensions.json")

        #expect(folders.map(reason) == [nil, nil, nil])
        _ = try directory.file(".docker/contexts/tls/0123/docker/key.pem")
        _ = try directory.file(".cargo/credentials")
        _ = try directory.file(".cursor/mcp.json")
        #expect(folders.map(reason) == [.holdsSignIns, .holdsSignIns, .holdsSignIns])
        #expect(reason(".docker/machine/certs/key.pem") == .holdsSignIns)
    }

    @Test func leavesWhatSitsBesideOrAroundThem() {
        let free = [
            "Library/Application Support/unity.tide", "Library/Application Support/unityhub/downloads",
            "Library/Preferences/unity.ExampleGames.Tide.plist", "Library/Caches/unity.ExampleGames.Tide",
            "Library/Application Support", "Library/Group Containers", "Library", "Library/Caches/Signal",
            ".duckdb/extensions", ".gitlab-runner/builds", ".mc/certs", ".gemini/settings.json",
            ".config/configstore/update-notifier-npm.json", "Library/Application Support/ngrok/logs",
            "Library/Preferences/com.carriez.RustDesk.plist", "Library/Application Support/MongoDB Compass/Cache",
            "Library/Containers/com.sequel-ace.sequel-ace/Data/Library/Caches",
            "Library/BBEdit/Document State.plist",
            "Library/Containers/com.docker.docker/Data/log", "Library/Application Support/rancher-desktop/rd-engine",
            "Library/Application Support/Dolphin/Cache", "Library/Application Support/Dolphin/Logs",
            "Library/Containers/com.microsoft.Word/Data/Library/Caches",
            "Library/Containers/com.microsoft.Excel/Data/Library/Preferences",
            "Library/Application Support/AutoBrew/Logs",
            "Library/Application Support/nomic.ai", "Library/Application Support/Topaz Labs LLC",
            "Library/Application Support/Topaz Labs LLC/Topaz Photo/models",
            "Library/Application Support/Herd/Log/mail", "Library/Application Support/Herd/bin",
            "Library/Application Support/Jan/data/llamacpp/models", "Library/Application Support/Jan/data/logs",
            "Library/Application Support/Jan/data/agent-workspace/sessions", "Library/Application Support/open-webui/logs",
            "Library/Application Support/com.pais.handy/models", "Library/Application Support/CherryStudio/Toolchain",
            ".lmstudio/models", "Library/Application Support/anythingllm-desktop/storage/models",
            "Library/Application Support/anythingllm-desktop/storage/logs",
            "Library/Application Support/com.prakashjoshipax.VoiceInk/WhisperModels",
            "Library/Containers/com.goodsnooze.MacWhisper/Data/Library/Caches",
            "Library/Application Support/5ire/Embedding/Models", "Library/Application Support/Witsy/Cache",
            "Library/Application Support/DeepChat/Cache", "Library/Application Support/ChatALL/GPUCache",
            "Library/Caches/Msty", "Library/Logs/Msty", "Library/Logs/MstyStudio",
            "Library/Application Support/MstyStudio/GPUCache",
            "Library/Containers/co.podzim.boltai-mobile/Data/Library/Caches",
            "Library/Application Support/Neo4j Desktop/Cache", "Library/Application Support/neo4j-desktop/logs",
            "Library/Application Support/Claude/Cache", "Library/Application Support/Zed/node",
            ".cursor/extensions", "Library/Group Containers/2BBY89MBSN.dev.warp/Library/Caches",
            "Library/Application Support/Microsoft Edge/NativeMessagingHosts/org.example.host.json",
            "Library/Application Support/Microsoft Edge Beta/NativeMessagingHosts/org.example.host.json",
            "Library/Application Support/Microsoft", "Library/Application Support/Microsoft/EdgeUpdater",
            "Library/Application Support/Yandex/YandexDisk", "Library/Application Support/Vivaldi/NativeMessagingHosts",
            "Library/Thunderbird/Crash Reports",
            "Library/Application Support/espanso/config", "Library/Application Support/Kodi/addons",
            "Library/Application Support/tabby/plugins", "Library/Application Support/com.tinyapp.DBngin/Operations",
            "Library/Application Support/SeaMonkey/Crash Reports",
            "Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/logs",
            "Library/Application Support/TextMate/Managed", "Library/Application Support/beekeeper-studio/Cache",
            "Library/Containers/com.omnigroup.OmniFocus4/Data/Library",
            "Library/Containers/com.ranchero.NetNewsWire-Evergreen/Data/Library/Preferences",
            "Library/Containers/at.eggerapps.Postico/Data/Library/Caches",
            "Library/Group Containers/G69SCX94XU.duck/Library/Caches", "Library/Application Support/DeltaChat/logs",
            "Library/Group Containers/group.strongbox.mac.mcguill/Library/Caches",
            "Library/Application Support/Tunnelblick/Logs", "Library/Logs/Viscosity",
            "Library/Group Containers/group.net.whatsapp.family", "Library/Group Containers/2BUA8C4S2C.com.1password",
            "Library/Application Support/Steam Link", "Library/Caches/Postgres", "Library/Application Support/Backupify",
            "Library/Application Support/obs-studio/logs",
            ".docker/contexts", ".cargo/registry", ".config", ".local/share", ".terraform.d/plugins",
            "Library/Application Support/qBittorrent/logs", "Library/Caches/qBittorrent", ".config/deluge/plugins",
            "Library/Application Support/Motrix/dht.dat", "Library/Application Support/WebTorrent/Posters",
            "Library/Caches/LibreOffice", "Library/Application Support/LibreOffice Beta",
            "Library/Application Support/iTerm2/version.txt", "Library/Caches/com.googlecode.iterm2",
            "Library/Application Support/Eltima Software", "Library/Application Support/Eltima Software/Elmedia Player",
            "Library/Caches/Sublime Text", "Library/Application Support/Sublime Merge",
            "Library/Application Support/minecraft/versions", "Library/Application Support/Minecraft Launcher",
            "Library/Application Support/PrismLauncher/assets", "Library/Application Support/PrismLauncher/cache",
            "Library/Application Support/Godot/export_templates", "Library/Application Support/Example/Autosaves",
            "Library/Application Support/Google/DriveFS/1a2b/content_cache",
            "Library/Application Support/net.imput.helium/GrShaderCache", "Library/Caches/net.imput.helium",
            ".nx/temp/D-1001-ABCD", "Documents/Notes",
            "Library/Application Support/Google/Chrome/NativeMessagingHosts/org.example.host.json",
            "Library/Application Support/Chromium/NativeMessagingHosts/org.example.host.json",
            "Library/Application Support/Mozilla/NativeMessagingHosts/org.example.host.json",
            "Library/Caches/Firefox/Profiles/abcd1234.default-release", "Library/Application Support/Google",
            "Library/Caches/Waterfox/Profiles/b1p8ayxl.default-release", "Library/Caches/zen", "Library/Caches/Floorp",
            "Library/Caches/librewolf", "Library/Caches/MullvadBrowser", "Library/Application Support/Tor Browser",
            "Library/Application Support/Google/GoogleUpdater", "Library/Application Support/BraveSoftware",
            "Library/Containers/com.culturedcode.ThingsMac", "Library/Caches/com.culturedcode.ThingsMac",
        ]
        for path in free {
            #expect(KeptOnlyHere.reason(for: "\(home)/\(path)", home: home, root: "/") == nil, "\(path)")
        }
        let freeOnTheMac = [
            "Library/Application Support/Objective Development",
            "Library/Application Support/appsolute/MAMP PRO/templates", "Library/Application Support/appsolute",
            "Library/Application Support/ZeroTier/Other", "Library/Application Support/Tunnelblick/Logs",
            "Library/Application Support/Tunnelblick/Users/me", "Library/Application Support/Signal",
            "Library/Application Support/CrashPlan/log", "Applications/MAMP/MAMP.app", "Applications/MAMP PRO.app",
        ]
        for path in freeOnTheMac {
            #expect(KeptOnlyHere.reason(for: "/\(path)", home: home, root: "/") == nil, "\(path)")
        }
        #expect(KeptOnlyHere.reason(for: "/Users/someone/Library/Application Support/Signal", home: home, root: "/") == nil)
        #expect(KeptOnlyHere.reason(for: "\(home)/Library/Application Support/ZeroTier", home: home, root: "/") == nil)
    }
}
