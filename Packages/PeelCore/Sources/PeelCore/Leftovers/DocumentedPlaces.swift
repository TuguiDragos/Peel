import Foundation

/// Places in the home folder an app's maker documents as the app's: ones the search can't tell are (named for neither
/// the app nor its identifier, or inside a folder every account starts with), and ones Orphaned Files lists once the
/// app has gone, where it looks for nothing by name.
enum DocumentedPlaces {
    struct Place: Sendable {
        /// Relative to the home folder.
        let place: String
        /// A file inside that only that app writes, if any.
        let proof: String?
        /// The command of the same tool that uses the place too, such as the `ollama` Homebrew installs.
        let command: String?
        /// The files inside that record other programs of the maker using the place.
        let recordsOfOtherPrograms: [String]

        init(_ place: String, proof: String? = nil, command: String? = nil, recordsOfOtherPrograms: [String] = []) {
            self.place = place
            self.proof = proof
            self.command = command
            self.recordsOfOtherPrograms = recordsOfOtherPrograms
        }

        /// Whether nothing else of the maker's uses the place in `home`: its command isn't installed, as far as `tools`
        /// knows, and no other program is recorded inside.
        func isLeftBehind(in home: URL, tools: InstalledTools) -> Bool {
            if let command {
                guard let formulae = tools.formulae, let commands = tools.commands, !formulae.contains(command),
                      !commands.contains(command) || tools.leads(command, onlyInto: home.appending(path: place))
                else { return false }
            }
            return recordsOfOtherPrograms.allSatisfy { home.appending(path: place).appending(path: $0).isMissing }
        }
    }

    static func of(_ app: InstalledApp) -> [Place] {
        app.bundleIdentifier.map(of(identifier:)) ?? []
    }

    static func of(identifier: String) -> [Place] {
        byApp[identifier] ?? []
    }

    private static let byApp: [String: [Place]] = [
        // NoMachine's "How to move client connection files from one computer to another one": by default, the
        // connections and recordings go in Documents/NoMachine, and the favorites in .nx/config/player.cfg.
        "com.nomachine.nxdock": [Place(".nx", proof: "config/player.cfg"), Place("Documents/NoMachine")],
        // Ollama's `docs/macos.mdx`: `~/.ollama` holds the models and the settings, and uninstalling removes it.
        "com.electron.ollama": [Place(".ollama", command: "ollama")],
        // LM Studio's `findLMStudioHome`: its home is `~/.lmstudio`, which its server without a window and Bionic
        // share, each recording there where it is installed (the `lms` README, "Local app selection").
        "ai.elementlabs.lmstudio": [
            Place(".lmstudio", recordsOfOtherPrograms: [
                ".internal/llmster-install-location.json", "apps/bionic/.internal/app-install-location.json",
            ]),
        ],
        // Osaurus' `docs/STORAGE.md`: it keeps everything in `~/.osaurus`, and `DirectoryPickerService` its models
        // in `~/MLXModels`.
        "com.dinoki.osaurus": [Place(".osaurus"), Place("MLXModels")],
        // Comfy Desktop's `paths.ts` and `settings.ts`: the installations it makes, and what they share.
        "com.todesktop.241012ess7yxs0e": [Place("ComfyUI-Installs"), Place("ComfyUI-Shared")],
        // DiffusionBee's `native_functions.js`, and Mochi Diffusion's `ModelRepository.swift`.
        "com.diffusionbee.diffusionbee": [Place(".diffusionbee")],
        "com.joshua-park.Mochi-Diffusion": [Place("MochiDiffusion")],
        // The `settings.py` of oMLX, the `constants.py` of EXO, and the `paths.rs` of goose, whose commands installed
        // alone use the same folders.
        "app.omlx": [Place(".omlx", command: "omlx")],
        "exolabs.EXO": [Place(".exo", command: "exo")],
        "com.electron.goose": [".config/goose", ".local/share/goose", ".local/state/goose"].map {
            Place($0, command: "goose")
        },
        // Antigravity's "Hooks" and "Settings". The rest of `~/.gemini` is shared with its command and Gemini CLI.
        "com.google.antigravity": [Place(".gemini/antigravity")],
        "com.google.antigravity-ide": [Place(".gemini/antigravity-ide")],
        // T3 Code's `docs/user/updating.md` and `DesktopUserData.ts`: its home, shared with the `t3` command installed
        // alone, then its Electron profiles, those of its first releases included, and its recovery records.
        "com.t3tools.t3code": [Place(".t3", command: "t3", recordsOfOtherPrograms: ["runtime/versions"])] + [
            "t3code-v2", "T3 Code (Alpha)", "t3code", "t3code-backend-recovery",
        ].map { Place("Library/Application Support/\($0)") },
    ]
}
