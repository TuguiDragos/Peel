import Foundation
internal import PeelPrivileged

/// Where apps keep what may exist only on this Mac: local mail, message history, password vaults and sign-in codes,
/// VPN connections, what the person made with an app, such as saved games, databases, and the app's own backups, and
/// the sign-ins to services that tools save when the person logs in. A folder at or inside one, or the app's folder
/// that holds one, is shown and never selected for the person, who can still select it.
enum KeptOnlyHere {
    static let places: [(folder: String, inside: String?, reason: HoldBack)] = [
        // Airmail's help, "Backup and restore Airmail for macOS".
        ("Library/Group Containers/2E337YPCZY.airmail", nil, .holdsLocalMail),
        // Microsoft's "Uninstall Office for Mac": Outlook's data goes with these three folders.
        ("Library/Group Containers/UBF8T346G9.Office", nil, .holdsLocalMail),
        ("Library/Group Containers/UBF8T346G9.ms", nil, .holdsLocalMail),
        ("Library/Group Containers/UBF8T346G9.OfficeOsfWebHost", nil, .holdsLocalMail),
        // Canary's "How and where does Canary store encryption keys": Manual mode keys stay on the device.
        ("Library/Containers/io.canarymail.mac", nil, .holdsLocalMail),
        // Mozilla's "Profiles: where Thunderbird stores user data".
        ("Library/Thunderbird", "Profiles", .holdsLocalMail),
        // Signal Desktop's `user_config.main.ts` and `Server.node.ts`.
        ("Library/Application Support/Signal", nil, .holdsMessageHistory),
        // Element Desktop's `electron-main.ts`, which keeps using `Riot` where it is the only one.
        ("Library/Application Support/Element", nil, .holdsMessageHistory),
        ("Library/Application Support/Riot", nil, .holdsMessageHistory),
        // Threema 2.0's folder, from its cask; Threema's "Data security of Threema for desktop".
        ("Library/Application Support/ThreemaDesktop", nil, .holdsMessageHistory),
        // TelegramSwift's `ApiEnvironment.group`; Telegram's FAQ: secret chats are device-specific.
        ("Library/Group Containers/6N38VWS5BX.ru.keepcoder.Telegram", nil, .holdsMessageHistory),
        // WhatsApp's "How to restore your chat history": chats on WhatsApp on Mac can't be backed up or restored
        // there, and aren't on its servers. The app's entitlements name this group, where it keeps them.
        ("Library/Group Containers/group.net.whatsapp.WhatsApp.shared", nil, .holdsMessageHistory),
        // Session's FAQ: an account brings back only the messages of the last 14 days.
        ("Library/Application Support/Session", nil, .holdsMessageHistory),
        // Wire's "Why did I lose my conversation history on desktop?" and Delta Chat's `application-constants.ts`:
        // both keep their data in the `userData` of Electron, which is in Application Support (`app.getPath`).
        ("Library/Containers/com.wearezeta.zclient.mac", "Data/Library/Application Support", .holdsMessageHistory),
        ("Library/Application Support/DeltaChat", "accounts", .holdsMessageHistory),
        ("Library/Containers/chat.delta.desktop.electron", "Data/Library/Application Support", .holdsMessageHistory),
        // SimpleX's `Platform.desktop.kt` and nheko's `Cache.cpp`. Signal Beta's, QQ's, and WeChat's from their casks.
        (".local/share/simplex", nil, .holdsMessageHistory),
        ("Library/Application Support/nheko", nil, .holdsMessageHistory),
        ("Library/Application Support/Signal Beta", nil, .holdsMessageHistory),
        ("Library/Containers/com.tencent.qq", nil, .holdsMessageHistory),
        ("Library/Containers/com.tencent.xinWeChat", nil, .holdsMessageHistory),
        // 1Password's "Migrate your existing 1Password data from standalone vaults" and "1Password backups":
        // 1Password 7 and earlier kept standalone vaults and daily backups in this group, which 1Password 8 claims too.
        ("Library/Group Containers/2BUA8C4S2C.com.agilebits", nil, .holdsPasswordsOrCodes),
        // Strongbox's "Where are Strongbox local backups stored on my Mac".
        ("Library/Group Containers/group.strongbox.mac.mcguill", "backups", .holdsPasswordsOrCodes),
        // Ente's "Offline mode": the codes are stored only on that device.
        ("Library/Containers/io.ente.auth.mac", nil, .holdsPasswordsOrCodes),
        // Proton Authenticator's entitlements; Apple: the app's primary group container holds its store.
        ("Library/Group Containers/group.me.proton.authenticator", nil, .holdsPasswordsOrCodes),
        // Termius' "Glossary": its Local Vault, with SSH keys and passwords, is only on this device and not backed up.
        ("Library/Application Support/Termius", nil, .holdsPasswordsOrCodes),
        // Mozilla's "Profiles - Where Firefox stores your bookmarks, passwords and other user data": each profile keeps
        // the saved passwords in `key4.db` and `logins.json`, and Firefox can be uninstalled without losing them.
        ("Library/Application Support/Firefox", "Profiles", .holdsPasswordsOrCodes),
        // Browsers built on Firefox keep the same profiles and save passwords as it does: Waterfox's
        // `moz.configure` and Zen's `moz-configure.patch` name the folder (`MOZ_APP_PROFILE`), Zen's "Managing
        // Firefox Profiles" says `logins.json` holds the saved passwords, and Floorp keeps them under its own name.
        ("Library/Application Support/Waterfox", "Profiles", .holdsPasswordsOrCodes),
        ("Library/Application Support/zen", "Profiles", .holdsPasswordsOrCodes),
        ("Library/Application Support/Floorp", "Profiles", .holdsPasswordsOrCodes),
        // LibreWolf, Mullvad Browser and Tor Browser save no passwords unless the person turns it on, but keep the
        // bookmarks, and Tor Browser the keys added for onion services, which nothing syncs: LibreWolf's FAQ, Mullvad's
        // "Install Mullvad Browser" and Tor Browser's manual, "Uninstalling", name the folders.
        ("Library/Application Support/librewolf", "Profiles", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/MullvadBrowser", "Profiles", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/TorBrowser-Data", nil, .holdsWorkMadeWithTheApp),
        // Chromium's `docs/user_data_dir.md` and `password_manager_constants.cc`: each browser's folder holds its
        // profiles, most often `Default`, and a profile keeps the saved passwords in `Login Data`. Brave's folders are
        // named by its `build/config.gni` and `BRANDING`. Opera's desktop blog names its folder, which before Opera 102
        // was the profile itself.
        ("Library/Application Support/Google/Chrome", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Google/Chrome Beta", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Google/Chrome Dev", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Google/Chrome Canary", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Chromium", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Browser", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Browser-Beta", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Browser-Dev", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Browser-Nightly", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Origin", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Origin-Beta", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BraveSoftware/Brave-Origin-Nightly", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/com.operasoftware.Opera", nil, .holdsPasswordsOrCodes),
        // Microsoft's "Native messaging" names Edge's folder for each channel and Vivaldi's team names Vivaldi's;
        // Thorium's, Comet's, Arc's, Dia's, DuckDuckGo's, Ardia's and SigmaOS's come from their casks. Yandex Browser's
        // help, "Profile for settings and data storing", keeps the profiles and their site logins in `YandexBrowser`.
        ("Library/Application Support/Microsoft Edge", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Microsoft Edge Beta", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Microsoft Edge Dev", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Microsoft Edge Canary", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Vivaldi", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Thorium", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Comet", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/Yandex", "YandexBrowser", .holdsPasswordsOrCodes),
        ("Library/Application Support/Arc", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/Dia", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/com.duckduckgo.macos.browser", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/DuckDuckGo", nil, .holdsPasswordsOrCodes),
        ("Library/Containers/com.duckduckgo.macos.browser", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/Ardia", nil, .holdsPasswordsOrCodes),
        ("Library/Containers/com.sigmaos.sigmaos.macos", nil, .holdsWorkMadeWithTheApp),
        // Helium's macOS patch `change-product-dir-name.patch` names its folder.
        ("Library/Application Support/net.imput.helium", "Default", .holdsPasswordsOrCodes),
        // More browsers built on Firefox or Chromium, and other channels of Opera and Vivaldi, from their casks.
        ("Library/Application Support/Pale Moon", "Profiles", .holdsPasswordsOrCodes),
        ("Library/Application Support/SeaMonkey", "Profiles", .holdsPasswordsOrCodes),
        ("Library/Application Support/com.operasoftware.OperaGX", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/com.operasoftware.OperaNext", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/com.operasoftware.OperaDeveloper", nil, .holdsPasswordsOrCodes),
        ("Library/Application Support/Vivaldi Snapshot", "Default", .holdsPasswordsOrCodes),
        ("Library/Application Support/BrowserOS", "Default", .holdsPasswordsOrCodes),
        // Kagi's "Technical Information" for Orion: its profiles and bookmarks are in its folder.
        ("Library/Application Support/Orion", nil, .holdsWorkMadeWithTheApp),
        // Tunnelblick's "File Locations" and "Uninstalling Tunnelblick".
        ("Library/Application Support/Tunnelblick", "Configurations", .holdsVPNConnections),
        // SparkLabs' "Uninstalling Viscosity (Mac)": connection data.
        ("Library/Application Support/Viscosity", nil, .holdsVPNConnections),
        // OpenVPN Connect's "Manage OpenVPN Connect from the Command Line": an imported profile keeps its passwords.
        // Clash Verge Rev's `dirs.rs`: its profiles, with their servers.
        ("Library/Application Support/OpenVPN Connect", nil, .holdsVPNConnections),
        ("Library/Application Support/io.github.clash-verge-rev.clash-verge-rev", "profiles", .holdsVPNConnections),
        // CrashPlan's "Uninstall the CrashPlan app", for a copy installed for one account: backups another computer
        // sent here.
        ("Library/Application Support/CrashPlan", "backupArchives", .holdsWorkMadeWithTheApp),
        // Steam Support's "Steam Cloud": cloud files are kept here by default, and with Steam Cloud off a game's saves
        // are kept only here.
        ("Library/Application Support/Steam", "userdata", .holdsWorkMadeWithTheApp),
        // OpenEmu's "User Guide: Transfer Save Files": each core's in-game saves are in its folder.
        ("Library/Application Support/OpenEmu", nil, .holdsWorkMadeWithTheApp),
        // Dolphin's `Source/Core/Common/CommonPaths.h`: memory cards in `GC`, the Wii's storage in `Wii`, and the save
        // states.
        ("Library/Application Support/Dolphin", "GC", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Dolphin", "Wii", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Dolphin", "StateSaves", .holdsWorkMadeWithTheApp),
        // Mojang's "Manually Uninstall Minecraft: Java Edition": the saved worlds and screenshots are in this folder,
        // and Minecraft support can't recover deleted files.
        ("Library/Application Support/minecraft", "saves", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/minecraft", "screenshots", .holdsWorkMadeWithTheApp),
        // Prism Launcher's "Data Locations" and `MinecraftInstance.cpp`: each instance keeps its worlds in `saves`.
        ("Library/Application Support/PrismLauncher", "instances", .holdsWorkMadeWithTheApp),
        // Emulators keep saves nothing else holds in their folder: RetroArch's, PCSX2's and PPSSPP's from their casks,
        // RPCS3's from `fs::get_config_dir()`, Cemu's from `CemuApp.cpp`, Azahar's and Citra's from `common_paths.h`.
        ("Library/Application Support/RetroArch", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/PCSX2", nil, .holdsWorkMadeWithTheApp),
        (".config/ppsspp", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/rpcs3", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Cemu", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Azahar", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Citra", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Lime3DS", nil, .holdsWorkMadeWithTheApp),
        // Ryujinx's `AppDataManager.cs`: its saves too, in `~/.config` before .NET 8.
        ("Library/Application Support/Ryujinx", nil, .holdsWorkMadeWithTheApp),
        (".config/Ryujinx", nil, .holdsWorkMadeWithTheApp),
        // Godot's "File paths in Godot projects": what a game made with it saves, unless the game names a folder.
        ("Library/Application Support/Godot", "app_userdata", .holdsWorkMadeWithTheApp),
        // Chatbox's "Data Storage": the conversations stay on this device, and its team can't recover them. Its
        // repository's `docs/technical/storage-map.md` and its cask name the folder it uses by default on a Mac.
        ("Library/Application Support/chatbox", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/xyz.chatboxapp.app", nil, .holdsWorkMadeWithTheApp),
        // A build of Chatbox from its source takes the name in its `package.json`.
        ("Library/Application Support/xyz.chatboxapp.ce", nil, .holdsWorkMadeWithTheApp),
        // Google's "Fix problems in Drive for desktop": a file it couldn't upload is copied to `lost_and_found`.
        ("Library/Application Support/Google/DriveFS", "lost_and_found", .holdsWorkMadeWithTheApp),
        // Postgres.app's "Installing Postgres.app": its default data directory is `Postgres/var-XX`, and deleting the
        // data directories is an optional step of uninstalling it.
        ("Library/Application Support/Postgres", nil, .holdsWorkMadeWithTheApp),
        // Laravel Herd's "Uninstalling Herd": the Herd Pro services' databases are in `config/services`, to back up
        // before the folder goes.
        ("Library/Application Support/Herd", "config/services", .holdsWorkMadeWithTheApp),
        // Plex's "Where is the Plex Media Server data directory located?" and "Backing up Plex Media Server data": what
        // was watched, the metadata, and the settings in its preferences file.
        ("Library/Application Support/Plex Media Server", nil, .holdsWorkMadeWithTheApp),
        ("Library/Preferences/com.plexapp.plexmediaserver.plist", nil, .holdsWorkMadeWithTheApp),
        // Neo4j Desktop's "Re-installation of Desktop" for 1.x and "Installation" for 2.x: each version keeps its
        // databases in `Application`, to back up before removing it.
        ("Library/Application Support/Neo4j Desktop", "Application", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/neo4j-desktop", "Application", .holdsWorkMadeWithTheApp),
        // UniFi's "How to Uninstall the Self-Hosted UniFi Network Server": a backup first, then this folder.
        ("Library/Application Support/UniFi", nil, .holdsWorkMadeWithTheApp),
        // Jellyfin Server's README, and Kodi's folder from its cask: the library, what was watched, and the accounts.
        ("Library/Application Support/jellyfin", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Kodi", "userdata", .holdsWorkMadeWithTheApp),
        // DBngin's folder from its cask: the data of the database servers it runs, in `Engines`.
        ("Library/Application Support/com.tinyapp.DBngin", "Engines", .holdsWorkMadeWithTheApp),
        // Jan's "Data Folder": threads, assistants, memories, skills and subagents live there permanently.
        ("Library/Application Support/Jan", "data/threads", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Jan", "data/assistants", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Jan", "data/agent-workspace/memory", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Jan", "data/agent-workspace/skills", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Jan", "data/agent-workspace/subagents", .holdsWorkMadeWithTheApp),
        // Open WebUI's desktop app runs Open WebUI with its data, the chats among them, in `data`
        // (`src/main/utils/index.ts`).
        ("Library/Application Support/open-webui", "data", .holdsWorkMadeWithTheApp),
        // Anthropic's "Set up Cowork (local mode) for a HIPAA-ready organization" and "Data storage": the Claude app
        // keeps the Cowork and Chat conversations, their files and memory, and the disk their home folders are on.
        ("Library/Application Support/Claude", "local-agent-mode-sessions", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Claude", "vm_bundles", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Claude-3p", "local-agent-mode-sessions", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Claude-3p", "vm_bundles", .holdsWorkMadeWithTheApp),
        // Zed's `crates/agent/src/db.rs`: the agent's threads, in `threads/threads.db`.
        ("Library/Application Support/Zed", "threads", .holdsWorkMadeWithTheApp),
        // Warp's "File locations" and "Cloud conversations": the database there holds what stays on this Mac alone.
        (
            "Library/Group Containers/2BBY89MBSN.dev.warp", "Library/Application Support/dev.warp.Warp-Stable",
            .holdsWorkMadeWithTheApp
        ),
        // The Ollama app keeps its chats in `db.sqlite` (`internal/onboarding/app_state.go`, `app/store/schema.sql`).
        ("Library/Application Support/Ollama", "db.sqlite", .holdsWorkMadeWithTheApp),
        // Cherry Studio keeps its messages in `Data/cherrystudio.sqlite` (`src/main/core/paths/pathRegistry.ts`).
        ("Library/Application Support/CherryStudio", "Data", .holdsWorkMadeWithTheApp),
        // Handy keeps what it heard and wrote in `recordings` and `history.db` (`src-tauri/src/managers/history.rs`).
        ("Library/Application Support/com.pais.handy", "history.db", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/com.pais.handy", "recordings", .holdsWorkMadeWithTheApp),
        // LM Studio's "Conversations folder filesystem path".
        (".lmstudio", "conversations", .holdsWorkMadeWithTheApp),
        // AnythingLLM's "Where is my data stored?": its database, the documents and files given to it, and the
        // agent skills made for it.
        ("Library/Application Support/anythingllm-desktop", "storage/anythingllm.db", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/anythingllm-desktop", "storage/documents", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/anythingllm-desktop", "storage/direct-uploads", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/anythingllm-desktop", "storage/plugins", .holdsWorkMadeWithTheApp),
        // Osaurus' `docs/STORAGE.md`: chats, memory, and attachments.
        (".osaurus", nil, .holdsWorkMadeWithTheApp),
        // Antigravity's "Permissions" and "Hooks": the transcripts, artifacts, and knowledge of its app and its editor.
        (".gemini/antigravity", nil, .holdsWorkMadeWithTheApp),
        (".gemini/antigravity-ide", nil, .holdsWorkMadeWithTheApp),
        // T3 Code's `docs/user`: its conversations, in `userdata`, and the projects, worktrees, and workflows in it.
        (".t3", nil, .holdsWorkMadeWithTheApp),
        // ComfyUI's "Themes and Custom CSS": the `user` folder of each installation holds its workflows and settings.
        ("ComfyUI-Installs", nil, .holdsWorkMadeWithTheApp),
        // MacWhisper's "Local Files & Data Locations": its database of transcripts and the media beside it, and the
        // same in the container of its App Store edition.
        ("Library/Application Support/MacWhisper", nil, .holdsWorkMadeWithTheApp),
        (
            "Library/Containers/com.goodsnooze.MacWhisper",
            "Data/Library/Application Support/MacWhisper",
            .holdsWorkMadeWithTheApp
        ),
        // superwhisper's documentation: its history, recordings, and modes, in `~/superwhisper` or, for an older copy,
        // `~/Documents/superwhisper`.
        ("superwhisper", nil, .holdsWorkMadeWithTheApp),
        ("Documents/superwhisper", nil, .holdsWorkMadeWithTheApp),
        // VoiceInk's `VoiceInk.swift` and `TranscriptionAutoCleanupService.swift`: its transcripts, kept on this Mac
        // alone, and its recordings.
        ("Library/Application Support/com.prakashjoshipax.VoiceInk", "default.store", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/com.prakashjoshipax.VoiceInk", "Recordings", .holdsWorkMadeWithTheApp),
        // Buzz's `buzz/db/db.py`: its transcriptions.
        ("Library/Application Support/Buzz", "Buzz.sqlite", .holdsWorkMadeWithTheApp),
        // Raycast's manual, "Cloud Sync": the clipboard history always stays on the Mac, and the notes and AI chats too
        // while Cloud Sync is off.
        ("Library/Application Support/com.raycast.macos", nil, .holdsWorkMadeWithTheApp),
        // Msty's "Share Msty Data Between Devices using Workspaces": the conversations, in `msty.db`.
        ("Library/Application Support/Msty", nil, .holdsWorkMadeWithTheApp),
        // Msty Studio's "Privacy FAQ": the chat history stays on the device, in its workspaces.
        ("Library/Application Support/MstyStudio", "data/workspaces", .holdsWorkMadeWithTheApp),
        // BoltAI's "Locations" (version 1) and "Back up and restore local BoltAI data" (version 3).
        ("Library/Application Support/co.podzim.BoltGPT", nil, .holdsWorkMadeWithTheApp),
        (
            "Library/Containers/co.podzim.boltai-mobile",
            "Data/Library/Application Support/co.podzim.boltai-mobile",
            .holdsWorkMadeWithTheApp
        ),
        // 5ire's `src/main/main.ts`: the chats, in `Database`, before that in `5ire.db`.
        ("Library/Application Support/5ire", "Database", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/5ire", "5ire.db", .holdsWorkMadeWithTheApp),
        // Witsy's `src/main/history.ts`: the chats, in `workspaces`, before that in `history.json`.
        ("Library/Application Support/Witsy", "workspaces", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Witsy", "history.json", .holdsWorkMadeWithTheApp),
        // DeepChat's `src/main/app/databaseInitializer.ts`: the chats, in `app_db`.
        ("Library/Application Support/DeepChat", "app_db", .holdsWorkMadeWithTheApp),
        // ChatALL's "Privacy": the chat history stays on this computer, in `IndexedDB`.
        ("Library/Application Support/ChatALL", "IndexedDB", .holdsWorkMadeWithTheApp),
        // macai's `macaiApp.swift` and Ollamac's `OllamacApp.swift`: the chats, in their containers.
        ("Library/Containers/notfullin.com.macai", nil, .holdsWorkMadeWithTheApp),
        ("Library/Containers/com.kevinhermawan.Ollamac", nil, .holdsWorkMadeWithTheApp),
        // Objective Development's "How can I uninstall Little Snitch 4?": the person's rules and settings are here and
        // in `Objective Development/Little Snitch` in the Library every account shares.
        ("Library/Application Support/Little Snitch", nil, .holdsWorkMadeWithTheApp),
        // GPT4All's "Settings" names its folder, and its 2.4.1 release notes keep saved chats beside the models there.
        ("Library/Application Support/nomic.ai/GPT4All", nil, .holdsWorkMadeWithTheApp),
        // Topaz Photo's "Presets": the presets the person made, which can be shared.
        ("Library/Application Support/Topaz Labs LLC/Topaz Photo", "Presets", .holdsWorkMadeWithTheApp),
        // Copies of other apps an updater keeps: MacUpdater's FAQ, Version Tracker's "Uninstalling Version Tracker",
        // and AutoBrew's README, "Creating an App Snapshot".
        ("Library/Application Support/MacUpdater", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Version Tracker", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/AutoBrew", "Snapshots", .holdsWorkMadeWithTheApp),
        // Typeface's site: the tags that organize the person's fonts can be lost, unless exported. Its group from its
        // cask.
        ("Library/Group Containers/group.com.criminalbird.typeface", nil, .holdsWorkMadeWithTheApp),
        // Syncthing's "Syncthing Configuration": the folders it shares and the device's private key, the basis of its
        // device ID.
        ("Library/Application Support/Syncthing", nil, .holdsWorkMadeWithTheApp),
        // Microsoft's "Recover files in Office for Mac": the work AutoRecover kept and was never saved.
        ("Library/Containers/com.Microsoft.Word", "Data/Library/Preferences/AutoRecovery", .holdsWorkMadeWithTheApp),
        ("Library/Containers/com.Microsoft.Powerpoint", "Data/Library/Preferences/AutoRecovery", .holdsWorkMadeWithTheApp),
        ("Library/Containers/com.microsoft.Excel", "Data/Library/Application Support/Microsoft", .holdsWorkMadeWithTheApp),
        // Cultured Code's "Completely Uninstalling Things": deleting this group container deletes the to-dos.
        ("Library/Group Containers/JLMPQHK86H.com.culturedcode.ThingsMac", nil, .holdsWorkMadeWithTheApp),
        // Bear's "Where are Bear's notes located" and "Bear Pro Sync Troubleshooting": the notes' database, which
        // syncs only with Bear Pro.
        ("Library/Group Containers/9K33E3U3T4.net.shinyfrog.bear", "Application Data", .holdsWorkMadeWithTheApp),
        // Day One's "Uninstalling and Reinstalling Day One for macOS": the backups of the journals.
        ("Library/Group Containers/5U8NS4GX82.dayoneapp2", nil, .holdsWorkMadeWithTheApp),
        // OmniFocus' "Reverting to an OmniFocus for Mac database backup": its database and the backups beside it.
        (
            "Library/Containers/com.omnigroup.OmniFocus4", "Data/Library/Application Support/OmniFocus",
            .holdsWorkMadeWithTheApp
        ),
        (
            "Library/Containers/com.omnigroup.OmniFocus3", "Data/Library/Application Support/OmniFocus",
            .holdsWorkMadeWithTheApp
        ),
        (
            "Library/Containers/com.omnigroup.OmniFocus3.MacAppStore", "Data/Library/Application Support/OmniFocus",
            .holdsWorkMadeWithTheApp
        ),
        (
            "Library/Containers/com.omnigroup.OmniFocus2", "Data/Library/Application Support/OmniFocus",
            .holdsWorkMadeWithTheApp
        ),
        (
            "Library/Containers/com.omnigroup.OmniFocus2.MacAppStore", "Data/Library/Application Support/OmniFocus",
            .holdsWorkMadeWithTheApp
        ),
        // NetNewsWire's `Technotes/Accounts.markdown`: the feeds of the On My Mac account, which sync nowhere.
        (
            "Library/Containers/com.ranchero.NetNewsWire-Evergreen", "Data/Library/Application Support/NetNewsWire",
            .holdsWorkMadeWithTheApp
        ),
        // Timing's "Frequently Asked Questions" and ActivityWatch's "Directories": what they recorded.
        ("Library/Application Support/info.eurocomp.Timing2", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/info.eurocomp.Timing", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/info.eurocomp.Timing-lite", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/info.eurocomp.Timing-setapp", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/activitywatch", nil, .holdsWorkMadeWithTheApp),
        // AFFiNE's `workspace/meta.ts` and Anytype's "Local-only": the workspaces that sync nowhere.
        ("Library/Application Support/AFFiNE", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/anytype", nil, .holdsWorkMadeWithTheApp),
        // MoneyMoney's accounts and transactions, in the folder its "Web Banking API" names.
        (
            "Library/Containers/com.moneymoney-app.retail", "Data/Library/Application Support/MoneyMoney",
            .holdsWorkMadeWithTheApp
        ),
        // The workflows, macros, and gestures a person made: Alfred's "Disabling Sync Folder", Keyboard Maestro's
        // "Frequently Asked Questions", and BetterTouchTool's "Restoring Automatic Backups".
        ("Library/Application Support/Alfred", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Keyboard Maestro", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/BetterTouchTool", nil, .holdsWorkMadeWithTheApp),
        // The snippets, rules, and profiles: Espanso's "Configuration Basics" and Hazel's "Restoring Hazel from
        // backups". Stream Deck's and Typinator's folders come from their casks.
        ("Library/Application Support/espanso", "match", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Hazel", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/com.elgato.StreamDeck", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Typinator", nil, .holdsWorkMadeWithTheApp),
        // OBS Studio keeps its profiles and scene collections in `obs-studio/basic` in its configuration folder
        // (`frontend/OBSApp.cpp`), and nowhere else.
        ("Library/Application Support/obs-studio", "basic", .holdsWorkMadeWithTheApp),
        // iTerm2's "Dynamic Profiles" and "Running a Script": the profiles and the scripts the person wrote.
        ("Library/Application Support/iTerm2", "Scripts", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/iTerm2", "DynamicProfiles", .holdsWorkMadeWithTheApp),
        // Sublime Text's "Reverting to a Freshly Installed State" and "Packages": its data folder keeps the person's
        // settings and the packages they made in `Packages`, which can't be installed again.
        ("Library/Application Support/Sublime Text", "Packages", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Sublime Text 3", "Packages", .holdsWorkMadeWithTheApp),
        // The TextMate manual's "Bundles" and the Blender manual's "Blender's Directory Layout": the bundles, presets,
        // startup file, and add-ons a person made or installed.
        ("Library/Application Support/TextMate", "Bundles", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Blender", nil, .holdsWorkMadeWithTheApp),
        // LibreOffice's and Apache OpenOffice's user profile (`UserInstallation`, `<name>/4` on a Mac). LibreOffice
        // Help's "Paths": the person's templates, AutoText, AutoCorrect texts, dictionaries, and documents' backups.
        ("Library/Application Support/LibreOffice", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/OpenOffice", nil, .holdsWorkMadeWithTheApp),
        // Torrent clients keep each torrent and its progress apart from the download, and forget every transfer without
        // them. Transmission's "Configuration Files": `torrents`, `resume`, and the Mac app's `Transfers.plist`.
        ("Library/Application Support/Transmission", nil, .holdsTorrents),
        // qBittorrent's `SessionImpl`: `BT_backup`, or `torrents.db`, in its data folder.
        ("Library/Application Support/qBittorrent", "BT_backup", .holdsTorrents),
        ("Library/Application Support/qBittorrent", "torrents.db", .holdsTorrents),
        // BiglyBT's `DownloadManagerStateImpl`: `active` in its user folder.
        ("Library/Application Support/BiglyBT", "active", .holdsTorrents),
        // Deluge's `TorrentManager`: `state` in its configuration folder, which is XDG's on a Mac.
        (".config/deluge", "state", .holdsTorrents),
        // Motrix's `getSessionPath`: aria2's session, read again at every start.
        ("Library/Application Support/Motrix", "download.session", .holdsTorrents),
        // WebTorrent's `TORRENT_PATH`.
        ("Library/Application Support/WebTorrent", "Torrents", .holdsTorrents),
        // Folx's own code: its list of downloads in `Folx3`, and before it `Folx` with `TorrentFiles`.
        ("Library/Application Support/Eltima Software/Folx3", nil, .holdsTorrents),
        ("Library/Application Support/Eltima Software/Folx", nil, .holdsTorrents),
        // The `.pypirc` specification (packaging.python.org): `$HOME/.pypirc`, with passwords and API tokens in it.
        (".pypirc", nil, .holdsSignIns),
        // Google Cloud CLI's "Authorize the gcloud CLI": its credential files live in its configuration directory.
        (".config/gcloud", nil, .holdsSignIns),
        // Azure CLI's "MSAL-based Azure CLI": its token cache is kept as plain files on macOS, in `~/.azure`.
        (".azure", nil, .holdsSignIns),
        // PostgreSQL's "The Password File": passwords for its connections.
        (".pgpass", nil, .holdsPasswordsOrCodes),
        // Vault's token helpers: the default one keeps the token in `~/.vault-token`.
        (".vault-token", nil, .holdsSignIns),
        // Cloudflare's "Useful terms": the tunnels' credentials files and the `cert.pem` of `cloudflared login`.
        (".cloudflared", nil, .holdsSignIns),
        // Jenkins' home is `~/.jenkins` unless one is named (`WebAppMain`), and "Backing up" keeps the credentials in
        // `secrets`.
        (".jenkins", "secrets", .holdsPasswordsOrCodes),
        // n8n's "Set a custom encryption key": the key its saved credentials are encrypted with.
        (".n8n", nil, .holdsPasswordsOrCodes),
        // mcp-remote's README: all its credential information.
        (".mcp-auth", nil, .holdsSignIns),
        // gsutil's boto configuration file and its `[Credentials]`.
        (".boto", nil, .holdsSignIns),
        // NoMachine's "How to move client connection files from one computer to another one": by default, the
        // connections and recordings go in Documents/NoMachine, and the favorites in .nx/config/player.cfg.
        (".nx", "config/player.cfg", .holdsWorkMadeWithTheApp),
        ("Documents/NoMachine", nil, .holdsWorkMadeWithTheApp),
        // RustDesk's `config.rs`: this Mac's permanent password and keys, and the passwords saved for other computers.
        ("Library/Preferences/com.carriez.RustDesk", nil, .holdsPasswordsOrCodes),
        // TablePlus' "Connections" page: saved connections stay on this Mac unless a synced folder is chosen. Its
        // folder from its cask.
        ("Library/Application Support/com.tinyapp.TablePlus", nil, .holdsWorkMadeWithTheApp),
        // Beekeeper Studio's "Data Storage Location", Postico's folder from its cask, and Sequel Pro's from Sequel
        // Ace's "Migrating from Sequel Pro".
        ("Library/Application Support/Beekeeper Studio", "app.db", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/beekeeper-studio", "app.db", .holdsWorkMadeWithTheApp),
        (
            "Library/Containers/at.eggerapps.Postico", "Data/Library/Application Support/Postico",
            .holdsWorkMadeWithTheApp
        ),
        ("Library/Application Support/Sequel Pro", "Data/Favorites.plist", .holdsWorkMadeWithTheApp),
        // Cyberduck's "Bookmarks", Tabby's `app/lib/config.ts`, and Sourcetree's "How to Wipe SourceTree Preferences".
        (
            "Library/Group Containers/G69SCX94XU.duck", "Library/Application Support/duck/Bookmarks",
            .holdsWorkMadeWithTheApp
        ),
        ("Library/Application Support/tabby", "config.yaml", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/SourceTree", nil, .holdsWorkMadeWithTheApp),
        // Postman's "Build and send requests offline using the lightweight Postman API Client" and Insomnia's
        // "Collected data": without an account, everything a person makes stays here.
        ("Library/Application Support/Postman", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Insomnia", nil, .holdsWorkMadeWithTheApp),
        // Duplicati's "The server database" and Vorta's `config.py`: the backups each was set up to make.
        ("Library/Application Support/Duplicati", nil, .holdsWorkMadeWithTheApp),
        ("Library/Application Support/Vorta", nil, .holdsWorkMadeWithTheApp),
        // Sequel Ace's "Migrating from Sequel Pro": its favorites, the saved connections.
        (
            "Library/Containers/com.sequel-ace.sequel-ace",
            "Data/Library/Application Support/Sequel Ace/Data/Favorites.plist",
            .holdsWorkMadeWithTheApp
        ),
        // MongoDB Compass' `connection-storage` and `compass-data-modeling`: saved connections and data models.
        ("Library/Application Support/MongoDB Compass", "Connections", .holdsWorkMadeWithTheApp),
        ("Library/Application Support/MongoDB Compass", "DataModelDescriptions", .holdsWorkMadeWithTheApp),
        // Proxyman's "Lost data after updating Proxyman app?": its debugging rules, settings, and their backups.
        ("Library/Application Support/com.proxyman.NSProxy", nil, .holdsWorkMadeWithTheApp),
        // BBEdit's User Manual: its notes, Scratchpad, and worksheet in its application support folder, and the
        // unsaved documents in `Auto-Save Recovery` in its settings folder, in its container or in `~/Library/BBEdit`.
        ("Library/Application Support/BBEdit", nil, .holdsWorkMadeWithTheApp),
        ("Library/BBEdit", "Auto-Save Recovery", .holdsWorkMadeWithTheApp),
        ("Library/Containers/com.barebones.bbedit", nil, .holdsWorkMadeWithTheApp),
        // OrbStack's FAQ: the data of its containers, images, volumes, and machines.
        ("Library/Group Containers/HUAQ24HBR6.dev.orbstack", "data", .holdsVirtualMachines),
        // Docker's FAQ for Mac: its containers and images in one disk image, `Data/vms/0/data/Docker.raw`.
        ("Library/Containers/com.docker.docker", "Data/vms", .holdsVirtualMachines),
        // Rancher Desktop's `paths_darwin.go`: its virtual machine in `lima`, and its snapshots.
        ("Library/Application Support/rancher-desktop", "lima", .holdsVirtualMachines),
        ("Library/Application Support/rancher-desktop", "snapshots", .holdsVirtualMachines),
        // Parallels' KB 117333: where the App Store edition keeps its virtual machines.
        (
            "Library/Group Containers/4C6364ACXT.com.parallels.desktop.appstore",
            "Shared/Parallels",
            .holdsVirtualMachines
        ),
    ]

    /// The same, for what every account on the Mac shares.
    static let localPlaces: [(folder: String, inside: String?, reason: HoldBack)] = [
        // ZeroTier's "How to clear or reset your ZeroTier address": the node's identity is in this working folder,
        // and a new one has to be authorized again on every network.
        ("Library/Application Support/ZeroTier", "One", .holdsVPNConnections),
        // Tunnelblick's "File Locations": shared configurations, and the backups of the configurations deployed
        // inside the app.
        ("Library/Application Support/Tunnelblick", "Shared", .holdsVPNConnections),
        ("Library/Application Support/Tunnelblick", "Backup", .holdsVPNConnections),
        // Little Snitch's rules and settings, from the same page as its folder in the home.
        ("Library/Application Support/Objective Development/Little Snitch", nil, .holdsWorkMadeWithTheApp),
        // MAMP PRO's "Uninstall MAMP PRO": uninstalling it removes the databases kept here.
        ("Library/Application Support/appsolute/MAMP PRO", "db", .holdsWorkMadeWithTheApp),
        // CrashPlan's "Uninstall the CrashPlan app": this folder may hold backups another computer sent here.
        ("Library/Application Support/CrashPlan", "backupArchives", .holdsWorkMadeWithTheApp),
        // MAMP's "First Steps" and "Upgrade MAMP": the sites are in `htdocs`, and the databases in its folder too.
        ("Applications/MAMP", "htdocs", .holdsWorkMadeWithTheApp),
        // XAMPP's "FAQs for OS X users": its backup is of `htdocs` and the databases, all in its folder.
        ("Applications/XAMPP", "xamppfiles/htdocs", .holdsWorkMadeWithTheApp),
    ]

    /// Places in the home that hold what may exist only on this Mac while one item of theirs is there: the folder is
    /// held then, and of what is in it, only that item.
    static let placesWhileTheyHold: [(folder: String, inside: String, reason: HoldBack)] = [
        // Dash's "Syncing Snippets": the person's snippets, unless another place is chosen for them. The rest of the
        // folder is documentation it downloads.
        ("Library/Application Support/Dash", "library.dash", .holdsWorkMadeWithTheApp),
        // JupyterLab Desktop's "Python environment management": the environments made there, not the one it installs.
        ("Library/jupyterlab-desktop", "envs", .holdsWorkMadeWithTheApp),
        // AnyDesk's "Back up AnyDesk ID and Settings": service.conf keeps the ID and alias, in ~/.anydesk for an
        // AnyDesk that is not installed, and in /etc/anydesk for an installed one.
        (".anydesk", "service.conf", .holdsTheIDOfThisMac),
        // Docker's `docker login`: with no credential store, the credentials go in `.docker/config.json`.
        (".docker", "config.json", .holdsSignIns),
        // A context's TLS keys (docker/cli `cli/context/store/store.go`) and Docker Machine's certificates and keys
        // (docker/machine `commands/mcndirs/utils.go`).
        (".docker", "contexts/tls", .holdsSignIns),
        (".docker", "machine", .holdsSignIns),
        // Grok Build's "MCP" (formerly Cursor): `~/.cursor/mcp.json` holds the servers' keys in `env`.
        (".cursor", "mcp.json", .holdsSignIns),
        // Cargo's `cargo login`: the token is saved in `$CARGO_HOME/credentials.toml`, and `CARGO_HOME` is `.cargo`.
        // Cargo still reads `credentials` without the extension (`load_credentials` in cargo-util-config).
        (".cargo", "credentials.toml", .holdsSignIns),
        (".cargo", "credentials", .holdsSignIns),
        // RubyGems' `gem push`: the API key in `~/.gem/credentials` or `~/.local/share/gem/credentials`.
        (".gem", "credentials", .holdsSignIns),
        (".local/share/gem", "credentials", .holdsSignIns),
        // Composer's "Authentication for private packages": the global `auth.json` in `COMPOSER_HOME`, which its
        // command-line reference puts at `~/.composer` on macOS.
        (".composer", "auth.json", .holdsSignIns),
        // Terraform's `terraform login`: the token goes in plain text to `~/.terraform.d/credentials.tfrc.json`.
        (".terraform.d", "credentials.tfrc.json", .holdsSignIns),
        // MinIO Client's configuration file, with each alias's access and secret keys.
        (".mc", "config.json", .holdsSignIns),
        // GitLab Runner's "Commands": its configuration file when it runs as a person.
        (".gitlab-runner", "config.toml", .holdsSignIns),
        // DuckDB's "Secrets Manager": its persistent secrets.
        (".duckdb", "stored_secrets", .holdsSignIns),
        // Gemini CLI's `storage.ts`: its sign-in, then each project's conversations in `tmp` and the Git repository its
        // checkpoints go back to in `history`, kept in `.cache/.gemini` under macOS's sandbox.
        (".gemini", "oauth_creds.json", .holdsSignIns),
        (".gemini", "tmp", .holdsWorkMadeWithTheApp),
        (".gemini", "history", .holdsWorkMadeWithTheApp),
        (".cache/.gemini", "tmp", .holdsWorkMadeWithTheApp),
        (".cache/.gemini", "history", .holdsWorkMadeWithTheApp),
        // Qwen Code's `storage.ts`: its sign-ins, each project's conversations in `projects`, the checkpoints in `tmp`,
        // and the memory it keeps.
        (".qwen", "oauth_creds.json", .holdsSignIns),
        (".qwen", "mcp-oauth-tokens.json", .holdsSignIns),
        (".qwen", "projects", .holdsWorkMadeWithTheApp),
        (".qwen", "tmp", .holdsWorkMadeWithTheApp),
        (".qwen", "memory.md", .holdsWorkMadeWithTheApp),
        // Grok's guide, "Configuration" and "Authentication": its sign-ins, then the conversations in `sessions`, its
        // memory, and the skills a person writes.
        (".grok", "auth.json", .holdsSignIns),
        (".grok", "mcp_credentials.json", .holdsSignIns),
        (".grok", "sessions", .holdsWorkMadeWithTheApp),
        (".grok", "memory", .holdsWorkMadeWithTheApp),
        (".grok", "memory-v2", .holdsWorkMadeWithTheApp),
        (".grok", "skills", .holdsWorkMadeWithTheApp),
        // goose's `session_manager.rs` and `config/base.rs`: its sessions in its data folder, then the secrets it keeps
        // when Keychain is not used, and the memory in its configuration folder.
        (".local/share/goose", "sessions", .holdsWorkMadeWithTheApp),
        (".config/goose", "secrets.yaml", .holdsSignIns),
        (".config/goose", "memory", .holdsWorkMadeWithTheApp),
        // LocalAI's launcher (`paths.ts`) and server (`run.go`): the secrets of the launcher, then the chats, files,
        // collections, and jobs the server keeps in `data`.
        (".localai", "secrets.json", .holdsSignIns),
        (".localai", "data", .holdsWorkMadeWithTheApp),
        // DiffusionBee's `native_functions.js` and `App.vue`: the images it made and was given, the models the person
        // imported, and the history, with the names its earlier versions used.
        (".diffusionbee", "images", .holdsWorkMadeWithTheApp),
        (".diffusionbee", "inp_images", .holdsWorkMadeWithTheApp),
        (".diffusionbee", "imported_models", .holdsWorkMadeWithTheApp),
        (".diffusionbee", "custom_models", .holdsWorkMadeWithTheApp),
        (".diffusionbee", "app_data_2.json", .holdsWorkMadeWithTheApp),
        (".diffusionbee", "data.json", .holdsWorkMadeWithTheApp),
        // Comfy Desktop's `settings.ts` and `paths.ts`: the pictures given to it and made, and the saved tests.
        ("ComfyUI-Shared", "input", .holdsWorkMadeWithTheApp),
        ("ComfyUI-Shared", "output", .holdsWorkMadeWithTheApp),
        ("ComfyUI-Shared", "benchmarks", .holdsWorkMadeWithTheApp),
        // Mochi Diffusion's `ImageRepository.swift`: the pictures it made. EXO's `constants.py`: the models a person
        // described for it.
        ("MochiDiffusion", "images", .holdsWorkMadeWithTheApp),
        (".exo", "custom_model_cards", .holdsWorkMadeWithTheApp),
        // Continue's `paths.ts` and "FAQs": the secrets in `.env`, the keys its configuration can hold, and the chat
        // sessions.
        (".continue", ".env", .holdsSignIns),
        (".continue", "config.yaml", .holdsSignIns),
        (".continue", "config.json", .holdsSignIns),
        (".continue", "sessions", .holdsWorkMadeWithTheApp),
        // Jan's `project.rs`: each project of its agent keeps its memory, skills, subagents, and threads in
        // `~/.jan/projects`.
        (".jan", "projects", .holdsWorkMadeWithTheApp),
        // Firebase CLI's `auth.ts` keeps its tokens in its Configstore, named after the package.
        (".config/configstore", "firebase-tools.json", .holdsSignIns),
        // ngrok's "Agent Configuration File": its `authtoken` is a setting there.
        ("Library/Application Support/ngrok", "ngrok.yml", .holdsSignIns),
        // Pritunl's "Debugging Client": each profile's configuration, the keys of its VPN connection among them.
        ("Library/Application Support/pritunl", "profiles", .holdsVPNConnections),
        // The `llm` command keeps its API keys in `keys.json` and logs every prompt and response in `logs.db`
        // (`llm/__init__.py`, "Logging to SQLite").
        ("Library/Application Support/io.datasette.llm", "keys.json", .holdsSignIns),
        ("Library/Application Support/io.datasette.llm", "logs.db", .holdsWorkMadeWithTheApp),
    ]

    /// None for a link: once it moves, what it leads to stays where it is.
    static func reason(for path: String, home: String, root: String) -> HoldBack? {
        let item = PathComponents.of((path as NSString).standardizingPath.lowercased())
        let name = item.last ?? ""
        let held: HoldBack? = if let placed = reason(forThePlaceOf: item, home: home, root: root) {
            placed
        } else if namesAVirtualMachine(name) {
            .holdsVirtualMachines
        } else if namesWorkMadeWithAnApp(name) || namesAFolderOfWork(lowercased: name)
            || names(of: item, past: home)?.dropLast() == ["library", "group containers"] && holdsDocuments(path) {
            .holdsWorkMadeWithTheApp
        } else {
            nil
        }
        return held != nil && URL(filePath: path).isSymbolicLink ? nil : held
    }

    private static func holdsDocuments(_ group: String) -> Bool {
        ["Documents", "Data/Documents"].contains { folder in
            let names = try? FileManager.default.contentsOfDirectory(
                atPath: (group as NSString).appendingPathComponent(folder)
            )
            return names?.contains { !ProtectedData.isLeftByFinder($0) } == true
        }
    }

    /// The same, for where `item` is alone, whatever its name: its names in lowercase, from the root.
    static func reason(forThePlaceOf item: [String], home: String, root: String) -> HoldBack? {
        if let rest = names(of: item, past: home) {
            if let held = heldWhileItHolds(Array(rest), home: home) { return held }
            if isAUnityGames(Array(rest)) { return .holdsWorkMadeWithTheApp }
        }
        for (base, places) in [(home, placesByFolder), (root, localPlacesByFolder)] {
            guard let rest = names(of: item, past: base) else { continue }
            // An item at or inside several places takes the one listed first.
            let held = (1...rest.count).flatMap { depth in
                (places[Array(rest.prefix(depth))] ?? []).filter {
                    depth == rest.count || rest.dropFirst(depth).starts(with: $0.inside)
                }
            }
            if let first = held.min(by: { $0.order < $1.order }) { return first.reason }
        }
        return nil
    }

    /// The names of `item` past `base`, or nil when it isn't inside `base`.
    private static func names(of item: [String], past base: String) -> ArraySlice<String>? {
        let base = PathComponents.of((base as NSString).standardizingPath.lowercased())
        guard item.starts(with: base), item.count > base.count else { return nil }
        return item.dropFirst(base.count)
    }

    /// Unity's `Application.persistentDataPath`, where a game made with it keeps its saves.
    private static func isAUnityGames(_ rest: [String]) -> Bool {
        guard rest.count >= 3, rest.starts(with: ["library", "application support"]) else { return false }
        return rest[2].hasPrefix("unity.") && Identifier.componentCount(of: rest[2]) >= 3
    }

    /// The reason of a place among `placesWhileTheyHold` for `rest`, a path in the home: for the folder itself only
    /// while its item is there, read with `lstat`, and for its item and what is under it.
    private static func heldWhileItHolds(_ rest: [String], home: String) -> HoldBack? {
        let held = (1...rest.count).flatMap { depth in
            (placesWhileTheyHoldByFolder[Array(rest.prefix(depth))] ?? []).filter { place in
                depth < rest.count
                    ? rest.dropFirst(depth).starts(with: place.inside)
                    : !URL(filePath: home).appending(path: place.path).isMissing
            }
        }
        return held.min(by: { $0.order < $1.order })?.reason
    }

    private struct Place {
        let inside: [String]
        /// The place as the list writes it, from the home, to look for it on the disk.
        let path: String
        let reason: HoldBack
        let order: Int
    }

    private static let placesByFolder = byFolder(places)
    private static let localPlacesByFolder = byFolder(localPlaces)
    private static let placesWhileTheyHoldByFolder = byFolder(
        placesWhileTheyHold.map { (folder: $0.folder, inside: $0.inside as String?, reason: $0.reason) }
    )

    private static func byFolder(_ list: [(folder: String, inside: String?, reason: HoldBack)]) -> [[String]: [Place]] {
        var index: [[String]: [Place]] = [:]
        for (order, (folder, inside, reason)) in list.enumerated() {
            let place = Place(
                inside: PathComponents.of((inside ?? "").lowercased()),
                path: (folder as NSString).appendingPathComponent(inside ?? ""), reason: reason, order: order
            )
            index[PathComponents.of(folder.lowercased()), default: []].append(place)
        }
        return index
    }

    /// Why an app's folder in Application Scripts is held back: the app can only read it, so whatever the walk found
    /// in it the person put there for the app to run. Nil for an empty one, as macOS makes it, and for one that holds
    /// only the `.DS_Store` Finder writes once it has shown the folder.
    static func reason(forScriptsIn kind: SearchLocation.Kind, contents: FolderContents?) -> HoldBack? {
        kind == .applicationScripts && contents?.holdsSomething == true ? .holdsScripts : nil
    }

    static func reason(seenIn contents: FolderContents) -> HoldBack? {
        if contents.holdsVirtualMachines { return .holdsVirtualMachines }
        return contents.holdsWorkMadeWithAnApp ? .holdsWorkMadeWithTheApp : nil
    }

    /// Whether a name is a virtual machine's or a Windows bottle's, as each maker gives it: VirtualBuddy's,
    /// Parallels', VMware Fusion's, UTM's, and Viable's packages, the `drive_c` Wine makes in every prefix, which
    /// CrossOver and Whisky call bottles, and the `86box.cfg` of an 86Box machine.
    static func namesAVirtualMachine(_ name: String) -> Bool {
        // A name that can't end like one is passed over before it is copied.
        guard let last = name.utf8.last, lastLetters.contains(last | 0x20) else { return false }
        return namesAVirtualMachine(lowercased: name.lowercased())
    }

    static func namesAVirtualMachine(lowercased name: String) -> Bool {
        name == "drive_c" || name == "86box.cfg"
            || virtualMachinePackages.contains { name.hasSuffix($0) && name.count > $0.count }
    }

    private static let virtualMachinePackages = [".vbvm", ".pvm", ".vmwarevm", ".utm", ".vimi"]
    private static let lastLetters: Set<UInt8> = [
        UInt8(ascii: "m"), UInt8(ascii: "i"), UInt8(ascii: "c"), UInt8(ascii: "g"),
    ]

    static func isAVirtualDisk(_ url: URL) -> Bool {
        virtualDisks.contains(url.pathExtension.lowercased())
    }

    /// VirtualBox's manual, "Disk Image Files (VDI, VMDK, VHD, HDD)", and for the rest QEMU's "Disk Images".
    private static let virtualDisks: Set<String> = ["vdi", "vmdk", "vhd", "hdd", "vhdx", "qcow", "qcow2", "qed"]

    /// Whether a folder of this name holds what the person made, however deep it is: a game's saves, as Factorio,
    /// Unreal Engine, and DuckStation name them, a JetBrains IDE's scratch files, or documents not saved yet.
    static func namesAFolderOfWork(lowercased name: String) -> Bool {
        foldersOfWork.contains(name)
    }

    private static let foldersOfWork: Set<String> = [
        "saves", "savegames", "savestates", "memcards", "scratches", "consoles", "autosave information",
    ]

    /// Whether an app gives this name to the person's work or its copies, whichever app it is: backups, and
    /// `Resolve Disk Database`, where DaVinci Resolve's Reference Manual keeps local project libraries by default.
    static func namesWorkMadeWithAnApp(_ name: String) -> Bool {
        let words = name.lowercased().split { !$0.isLetter }
        return words.contains("backup") || words.contains("backups") || words == ["resolve", "disk", "database"]
    }
}
