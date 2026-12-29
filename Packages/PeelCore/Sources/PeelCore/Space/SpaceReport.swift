import CryptoKit
public import Foundation
internal import PeelPrivileged

/// An area of the disk that can take up a lot of room, such as simulators or virtual machines. Most areas are
/// read-only here: their own app or tool is the right place to remove them. Peel never adds them up into a
/// "junk" total.
public struct SpaceItem: Sendable, Hashable, Identifiable {
    public enum Handling: Sendable, Hashable {
        /// Only the app or tool that owns it should remove it. The app's words for the area say how.
        case readOnly
        /// Peel can move the files and folders inside it to the Trash (see `SpaceRemoval`).
        case trash
    }

    public enum Category: String, Sendable, Hashable, CaseIterable {
        case development
        case virtualMachines
        case media
        case cloud
        case library
    }

    public let id: String
    public let category: Category
    public let urls: [URL]
    /// What its folders take: the least it can be when one of them ran out of time or couldn't be read all through.
    /// Unknown is not the same as empty.
    public let size: SizeTotal
    public let handling: Handling
    /// Why nothing in this area is recommended, whatever each item holds.
    public var heldBack: HoldBack?
    /// True when what macOS keeps in its folders for its own services is neither measured nor offered: there they run
    /// as other accounts, whose open files Peel cannot see, or keep caches not even Full Disk Access can read.
    public var leavesMacOSsOwn = false
    /// A child something wrote to in the last few minutes is held back (`HoldBack.stillInUse`).
    public var holdsBackRecentWrites = false
    /// The folders of `urls` where macOS files reports into folders of its own, so only their files are offered.
    public var onlyFilesIn: [URL] = []
    /// True when the area offers no folder, only files: those in its folders and in the folders directly inside them,
    /// since a program expects to find the folder it writes in.
    public var keepsItsFolders = false
    /// The commands that free an area Peel leaves alone, as its tool's documentation gives them. Peel shows them to
    /// copy and never runs them: they delete for good.
    public var commands: [String] = []
    /// What the commands delete, when that is more than the area holds. In English, for `peel`; the app has its words.
    public var commandsDelete: String?
    /// True when the apps that make and clear this area are all gone from this Mac, so its words can't send the
    /// person to them.
    public var managingAppIsMissing = false
    /// True when no app or tool looks after the area, or the ones that do are gone from this Mac, so the person
    /// removes what it holds in Finder, as its page says how.
    public var isRemovedByHand = false
    /// True for an area another page of Peel frees, as the iCloud Drive page does its own.
    public var isFreedByPeel = false
    /// The apps that use everything in the area while they are open (`Definition.usedWhileOpenBy`).
    public var usedWhileOpenBy: [String] = []
    /// What each place takes, for an area whose places are the items of one folder.
    public var placeSizes: [URL: SizeTotal] = [:]
    /// A fact about some of its places, which the app puts into words.
    public var placeNotes: [URL: PlaceNote] = [:]
    /// True when a folder of the area did not answer within `FileSize.budget`, so nothing says how big it is.
    public var ranOutOfTime = false
    public var unread: [URL] = []
    public var late: [URL] = []
    public var needsFullDiskAccess = false
    public var staysClosedWithFullDiskAccess = false

    public enum Unmeasured: Sendable, Hashable {
        case needsFullDiskAccess
        case staysClosedWithFullDiskAccess
        case ranOutOfTime
        /// macOS could not read a folder of the area for another reason, such as a disk that stopped answering.
        case couldNotBeRead
    }

    /// Why nothing of the area's size is known, when that is so. Time comes first: Full Disk Access would not have
    /// measured a folder that did not answer.
    public var whyUnknown: Unmeasured? {
        guard size.reading == .unknown else { return nil }
        if ranOutOfTime { return .ranOutOfTime }
        if needsFullDiskAccess { return .needsFullDiskAccess }
        return staysClosedWithFullDiskAccess ? .staysClosedWithFullDiskAccess : .couldNotBeRead
    }

    public enum PlaceNote: Sendable, Hashable {
        /// A folder in Homebrew's `var` that no installed formula names in its own file.
        case namedByNoInstalledFormula
        /// A year of TeX Live other than the one in use.
        case notTheTeXLiveInUse
        /// A version of the .NET SDK with a newer one beside it.
        case aNewerSDKIsInstalled
    }

    public var isReadOnly: Bool {
        if case .readOnly = handling { true } else { false }
    }

    /// The folders an area has in each of many containers, which every Mac has hundreds of, so they are counted.
    public struct ContainerFolders: Sendable, Hashable {
        public let parent: URL
        public let folders: [String]
        public let containers: Int
        public let areGroups: Bool
    }

    public var inContainers: [ContainerFolders] = []
    /// What `inContainers` leaves of `urls`, worked out once, since the area's page asks each time it is drawn.
    var placesNotCounted: [URL]?

    /// The folders of `urls` that are named one by one.
    public var listedPlaces: [URL] { placesNotCounted ?? urls }
}

/// The local snapshots of one disk Space shows: copies of the disk kept on the disk itself. Peel explains them but
/// never removes one, because deleting a snapshot cannot be undone.
public struct DiskSnapshots: Sendable, Hashable {
    /// The volume they are listed for (`DiskSpace.snapshotVolume`).
    public let volume: String
    /// Nil when `diskutil` did not say.
    public let snapshots: [LocalSnapshot]?

    public init(volume: String, snapshots: [LocalSnapshot]?) {
        self.volume = volume
        self.snapshots = snapshots
    }
}

public struct SpaceReport: Sendable {
    public let items: [SpaceItem]
    public let needsFullDiskAccess: Bool
    /// The places of areas that are links, or that Peel reaches only through one, which Peel does not follow.
    public var keptElsewhere: [LinkedPlace] = []
    /// What each area measured whole takes, those too small to list and those not there included.
    public var sizes: [String: SpaceGrowth.Size] = [:]

    public var staysClosedWithFullDiskAccess: Bool {
        items.contains(where: \.staysClosedWithFullDiskAccess)
    }

    public func items(in category: SpaceItem.Category) -> [SpaceItem] {
        items.filter { $0.category == category }
    }
}

public enum SpaceInventory {
    struct Command: Sendable, ExpressibleByStringLiteral {
        enum Need: Sendable {
            case simctl
            case simctlRuntimeOption(String)
        }

        let line: String
        var need: Need?

        init(stringLiteral line: String) {
            self.line = line
        }

        init(_ line: String, needs need: Need) {
            self.line = line
            self.need = need
        }

        func isKnown(simctlRuntimeHelp help: String?) -> Bool {
            switch need {
            case nil: true
            case .simctl: help != nil
            case .simctlRuntimeOption(let option):
                help?.split { !($0.isLetter || $0.isNumber || $0 == "-") }.contains { $0 == option } ?? false
            }
        }
    }

    /// The apps that make and clear an area, as the area's words in the app name them, and why what the area keeps
    /// in the home folder is only offered for review when one of them is uninstalled.
    struct ManagingApps: Sendable {
        let identifiers: [String]
        let leftBehind: HoldBack
        /// Whether the area is cleared by hand in Finder once none of them is on this Mac, rather than with one
        /// installed again.
        var isRemovedByHandOnceGone = true

        func includes(_ identifier: String?) -> Bool {
            guard let identifier = identifier?.lowercased() else { return false }
            return identifiers.contains { $0.lowercased() == identifier }
        }

        /// Whether one of them is on this Mac, wherever it is, outside a Trash.
        var oneIsOnThisMac: Bool {
            identifiers.contains { !AppInspector.applicationURLs(forBundleIdentifier: $0).isEmpty }
        }
    }

    struct Definition: Sendable {
        let id: String
        let category: SpaceItem.Category
        let paths: [String]
        let handling: SpaceItem.Handling
        /// The folders inside every app's container (`Library/Containers/<identifier>`) that belong to this area too.
        var containerFolders: [String] = []
        /// The folder inside every group container not Apple's own (`Library/Group Containers/<group>`) that belongs
        /// to this area too.
        var groupContainerFolder: String?
        /// True for the folder macOS gives the account for caches (`confstr`'s `_CS_DARWIN_USER_CACHE_DIR`), which
        /// is never in `paths` since macOS chooses where it is.
        var isTheUserCacheFolder = false
        var heldBack: HoldBack?
        var leavesMacOSsOwn = false
        var holdsBackRecentWrites = false
        var onlyFilesIn: [String] = []
        var keepsItsFolders = false
        var commands: [Command] = []
        var commandsDelete: String?
        var managedBy: ManagingApps?
        /// The apps that use everything in the area while they are open, so nothing in it moves until they quit.
        var usedWhileOpenBy: [String] = []
        /// True for an area no app or tool looks after, which the person clears in Finder.
        var isRemovedByHand = false
        var isFreedByPeel = false
        /// The places of an area that lists the items of folders it finds again at each scan.
        var places: (@Sendable (_ home: URL, _ root: URL) -> [URL])?
        /// The notes on such an area's places.
        var placeNotes: (@Sendable (_ places: [URL]) -> [URL: SpaceItem.PlaceNote])?

        /// Each of `paths` on this Mac: one that starts with `/` is under `root`, the rest are in `home`.
        func urls(home: URL, root: URL, userCache: URL?) -> [URL] {
            if let places { return places(home, root) }
            return paths.map { path in
                path.hasPrefix("/")
                    ? root.appending(path: String(path.dropFirst()), directoryHint: .isDirectory)
                    : home.appending(path: path, directoryHint: .isDirectory)
            } + (isTheUserCacheFolder ? [userCache].compactMap(\.self) : [])
        }

        /// Each of `paths` in the home folder: those outside it belong to every account on the Mac.
        func placesInTheHome(_ home: URL) -> [URL] {
            paths.filter { !$0.hasPrefix("/") }.map { home.appending(path: $0, directoryHint: .isDirectory) }
        }

        /// True when the area's size is what it offers, child by child, rather than its places measured whole: one
        /// place may sit inside another of its own, which would count twice.
        var measuresWhatItOffers: Bool { leavesMacOSsOwn || !onlyFilesIn.isEmpty || keepsItsFolders }

        func onlyFilesIn(home: URL, root: URL) -> [URL] {
            onlyFilesIn.map { path in
                path.hasPrefix("/")
                    ? root.appending(path: String(path.dropFirst()), directoryHint: .isDirectory)
                    : home.appending(path: path, directoryHint: .isDirectory)
            }
        }
    }

    static func virtualMachinePlaces(home: URL, root: URL) -> [URL] {
        definitions.filter { $0.category == .virtualMachines }
            .flatMap { $0.urls(home: home, root: root, userCache: nil) }
    }

    /// The identifier of every area. Public so the app can check that it has words for each one: the words
    /// live in the app, because this package has no string catalog.
    public static var definitionIdentifiers: [String] { definitions.map(\.id) }

    /// The identifier of every area its apps manage, which the app gives words for when those apps are gone.
    public static var managedAreaIdentifiers: [String] { definitions.filter { $0.managedBy != nil }.map(\.id) }

    /// The places of the sound library GarageBand, Logic Pro, and MainStage share, under `root`.
    static func soundLibraryPlaces(root: URL) -> [URL] {
        definitions.first { $0.id == "sound-library" }?.urls(home: root, root: root, userCache: nil) ?? []
    }

    static let definitions: [Definition] = [
        // CoreSimulator's daemon, simdiskimaged, keeps runtime images in both stores its sandbox lets it write to, the
        // second for runtimes mounted as cryptexes. Their mounted volumes are elsewhere and would count twice.
        Definition(
            id: "simulators",
            category: .development,
            paths: [
                "Library/Developer/CoreSimulator/Devices", "/Library/Developer/CoreSimulator/Images",
                "/Library/Developer/CoreSimulator/Cryptex/Images",
            ],
            handling: .readOnly,
            commands: [
                Command("xcrun simctl runtime delete --outdated", needs: .simctlRuntimeOption("--outdated")),
                Command("xcrun simctl delete unavailable", needs: .simctl),
            ],
            // Apple's "Managing your simulated and physical devices in Device Hub": simulators are made and removed in
            // Xcode, whose first launch installs CoreSimulator, which keeps them in the home folder.
            managedBy: ManagingApps(
                identifiers: ["com.apple.dt.Xcode"], leftBehind: .holdsSimulators, isRemovedByHandOnceGone: false
            )
        ),
        Definition(
            id: "android-sdk",
            category: .development,
            paths: ["Library/Android/sdk/system-images", ".android/avd"],
            handling: .readOnly
        ),
        // rustup's RUSTUP_HOME is `~/.rustup` and keeps each toolchain in `toolchains` (rustup's `config.rs`).
        Definition(
            id: "rust-toolchains",
            category: .development,
            paths: [".rustup/toolchains"],
            handling: .readOnly,
            commands: ["rustup toolchain list", "rustup toolchain uninstall <name>"]
        ),
        // nvm keeps each Node.js in `${NVM_DIR}/versions/node`, `~/.nvm` by default (`nvm.sh` at v0.42.0, line 1353).
        Definition(
            id: "nvm-node-versions",
            category: .development,
            paths: [".nvm/versions/node"],
            handling: .readOnly,
            commands: ["nvm ls", "nvm uninstall <version>"]
        ),
        // pyenv keeps each Python in `$(pyenv root)/versions`, `~/.pyenv` by default (its README at v2.9.0, line 479).
        Definition(
            id: "pyenv-python-versions",
            category: .development,
            paths: [".pyenv/versions"],
            handling: .readOnly,
            commands: ["pyenv versions", "pyenv uninstall <version>"]
        ),
        // uv keeps the Pythons it installs in `python` of its data folder (`docs/reference/storage.md` at 0.13.15).
        Definition(
            id: "uv-python-versions",
            category: .development,
            paths: [".local/share/uv/python"],
            handling: .readOnly,
            commands: ["uv python list --only-installed", "uv python uninstall <version>"]
        ),
        // Claude Code keeps the transcript of each session in `~/.claude/projects` and deletes old ones itself, after
        // `cleanupPeriodDays` (code.claude.com/docs/en/settings-reference); no command here deletes a conversation.
        Definition(
            id: "claude-code-conversations",
            category: .development,
            paths: [".claude/projects"],
            handling: .readOnly,
            commands: []
        ),
        // Android's "Install and configure the NDK": every version in the SDK's `ndk` folder; `sdkmanager` removes one.
        Definition(
            id: "android-ndk",
            category: .development,
            paths: ["Library/Android/sdk/ndk"],
            handling: .readOnly,
            commands: [#"~/Library/Android/sdk/cmdline-tools/latest/bin/sdkmanager --uninstall "ndk;<version>""#]
        ),
        Definition(
            id: "unity-assets",
            category: .development,
            paths: ["Library/Unity/Asset Store-5.x"],
            handling: .readOnly
        ),
        Definition(
            id: "docker",
            category: .virtualMachines,
            paths: ["Library/Containers/com.docker.docker/Data/vms"],
            handling: .readOnly,
            commands: ["docker system prune"],
            managedBy: ManagingApps(identifiers: ["com.docker.docker"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "orbstack",
            category: .virtualMachines,
            paths: ["Library/Group Containers/HUAQ24HBR6.dev.orbstack/data"],
            handling: .readOnly,
            commands: ["orb delete <name>", "docker image prune -a"],
            managedBy: ManagingApps(identifiers: ["dev.kdrag0n.MacVirt"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "colima",
            category: .virtualMachines,
            paths: [".colima"],
            handling: .readOnly,
            // Without --data, colima delete keeps the images and volumes on the disk.
            commands: ["colima delete --data"]
        ),
        Definition(
            id: "utm",
            category: .virtualMachines,
            paths: ["Library/Containers/com.utmapp.UTM/Data/Documents"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["com.utmapp.UTM"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "parallels",
            category: .virtualMachines,
            paths: ["Parallels"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["com.parallels.desktop.console"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "vmware",
            category: .virtualMachines,
            paths: ["Virtual Machines.localized"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["com.vmware.fusion"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "podman",
            category: .virtualMachines,
            paths: [".local/share/containers/podman/machine"],
            handling: .readOnly,
            commands: ["podman machine rm <name>"]
        ),
        Definition(
            id: "lima",
            category: .virtualMachines,
            paths: [".lima"],
            handling: .readOnly,
            commands: ["limactl delete <name>"]
        ),
        Definition(
            id: "minikube",
            category: .virtualMachines,
            paths: [".minikube/machines", ".minikube/cache/images"],
            handling: .readOnly,
            commands: ["minikube delete --all --purge"],
            // `purgeMinikubeDirectory` in `cmd/minikube/cmd/delete.go` at 516f3ed7, which asks nothing first.
            commandsDelete: "every cluster and the whole .minikube folder, its settings included"
        ),
        Definition(
            id: "virtualbox",
            category: .virtualMachines,
            paths: ["VirtualBox VMs"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["org.virtualbox.app.VirtualBox"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "vagrant",
            category: .virtualMachines,
            paths: [".vagrant.d/boxes"],
            handling: .readOnly,
            commands: ["vagrant box remove <name>", "vagrant box prune"]
        ),
        // VirtualBuddy's library (`VBSettings.defaultVirtualBuddyLibraryURL` at 682bc47f): the machines, and in
        // `_Downloads` the system images they were installed from, which deleting a machine leaves.
        Definition(
            id: "virtualbuddy",
            category: .virtualMachines,
            paths: ["Library/Application Support/VirtualBuddy"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["codes.rambo.VirtualBuddy"], leftBehind: .holdsVirtualMachines)
        ),
        // CodeWeavers' "Change Where CrossOver Stores Bottles" and "Advanced CrossOver Mac Configuration": an account's
        // bottles, and the published bottles every account shares.
        Definition(
            id: "crossover",
            category: .virtualMachines,
            paths: ["Library/Application Support/CrossOver/Bottles", "/Library/Application Support/CrossOver/Bottles"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["com.codeweavers.CrossOver"], leftBehind: .holdsVirtualMachines)
        ),
        // Whisky's `BottleData.defaultBottleDir` at fd5480a7, in a folder named like the app's container.
        Definition(
            id: "whisky",
            category: .virtualMachines,
            paths: ["Library/Containers/com.isaacmarovitz.Whisky/Bottles"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["com.isaacmarovitz.Whisky"], leftBehind: .holdsVirtualMachines)
        ),
        // Wine's default prefix, which its FAQ says to delete like any other folder to remove its Windows apps.
        Definition(
            id: "wine",
            category: .virtualMachines,
            paths: [".wine"],
            handling: .readOnly,
            isRemovedByHand: true
        ),
        // Tart's machines (`VMStorageLocal` at bcc8084a). The images it caches are on the Developer page.
        Definition(
            id: "tart",
            category: .virtualMachines,
            paths: [".tart/vms"],
            handling: .readOnly,
            commands: ["tart delete <name>"]
        ),
        // Lume keeps each machine in a folder of its own here, beside the images it caches (`Home.swift` at 964e3f62).
        Definition(
            id: "lume",
            category: .virtualMachines,
            paths: [".lume"],
            handling: .readOnly,
            commands: ["lume delete <name>", "lume prune"]
        ),
        // Veertu's "Modifying the Global Configuration": templates, their state, and on Apple silicon the system images
        // Anka downloaded, which `anka delete --cache` removes with other temporary files.
        Definition(
            id: "anka",
            category: .virtualMachines,
            paths: [
                "Library/Application Support/Veertu/Anka/vm_lib", "Library/Application Support/Veertu/Anka/state_lib",
                "Library/Application Support/Veertu/Anka/img_lib",
            ],
            handling: .readOnly,
            commands: ["anka delete <name>", "anka delete --cache"]
        ),
        // Rancher Desktop's virtual machine (`paths_darwin.go` at 736b7194), with every image, container, and volume.
        Definition(
            id: "rancher-desktop",
            category: .virtualMachines,
            paths: ["Library/Application Support/rancher-desktop/lima"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["io.rancherdesktop.app"], leftBehind: .holdsVirtualMachines)
        ),
        // Where Apple's container tool keeps everything (`ApplicationRoot.defaultPath` at af7c4391). `container volume
        // prune` is not given: after `container prune` it deletes the volumes of every stopped container, unasked.
        Definition(
            id: "apple-container",
            category: .virtualMachines,
            paths: ["Library/Application Support/com.apple.container"],
            handling: .readOnly,
            commands: [
                "container system df", "container prune", "container image prune --all", "container volume list",
                "container volume delete <name>",
            ]
        ),
        // Genymotion keeps each virtual device in a folder of its own here, by its page on where a device's logs are.
        Definition(
            id: "genymotion",
            category: .virtualMachines,
            paths: [".Genymobile/Genymotion/deployed"],
            handling: .readOnly,
            managedBy: ManagingApps(identifiers: ["com.genymobile.genymotion"], leftBehind: .holdsVirtualMachines)
        ),
        Definition(
            id: "podcasts",
            category: .media,
            paths: ["Library/Group Containers/243LU875E5.groups.com.apple.podcasts"],
            handling: .readOnly
        ),
        Definition(
            id: "tv",
            category: .media,
            paths: ["Movies/TV"],
            handling: .readOnly
        ),
        Definition(
            id: "messages",
            category: .media,
            paths: ["Library/Messages/Attachments"],
            handling: .readOnly
        ),
        Definition(
            id: "wallpapers",
            category: .media,
            paths: [
                "Library/Application Support/com.apple.wallpaper/aerials/videos",
                "/Library/Application Support/com.apple.idleassetsd/Customer",
            ],
            handling: .readOnly
        ),
        Definition(
            id: "cloudstorage",
            category: .cloud,
            paths: ["Library/CloudStorage"],
            handling: .readOnly
        ),
        // iCloud Drive keeps Desktop and Documents in the home behind a link a walk doesn't follow, and each app keeps
        // a folder beside its own, so the area reads them all, as the iCloud Drive page does.
        Definition(
            id: "icloud",
            category: .cloud,
            paths: [],
            handling: .readOnly,
            isFreedByPeel: true,
            places: { home, _ in
                [home.appending(path: "Library/Mobile Documents", directoryHint: .isDirectory)]
                    + CloudStorage.foldersKeptInTheHome(home: home)
            }
        ),
        // macOS's analytics helper can't make the account's crash reports folder again once it is gone, so only the
        // reports in it are offered.
        Definition(
            id: "logs",
            category: .library,
            paths: ["Library/Logs", "Library/Logs/DiagnosticReports"],
            handling: .trash,
            containerFolders: ["Data/Library/Logs"],
            groupContainerFolder: "Library/Logs",
            onlyFilesIn: ["Library/Logs/DiagnosticReports"]
        ),
        Definition(
            id: "caches",
            category: .library,
            paths: ["Library/Caches"],
            handling: .trash,
            holdsBackRecentWrites: true
        ),
        // macOS empties this folder only in a safe boot (`man confstr`). Apps' helpers keep caches in it, and so do
        // macOS's own services, some of them where not even Full Disk Access reaches.
        Definition(
            id: "user-caches",
            category: .library,
            paths: [],
            handling: .trash,
            isTheUserCacheFolder: true,
            leavesMacOSsOwn: true,
            holdsBackRecentWrites: true
        ),
        Definition(
            id: "container-caches",
            category: .library,
            paths: [],
            handling: .trash,
            containerFolders: ["Data/Library/Caches", "Data/tmp"],
            groupContainerFolder: "Library/Caches",
            holdsBackRecentWrites: true
        ),
        // Sandboxed, Mail writes only the second folder. The first is what an older Mail left in the Library itself.
        Definition(
            id: "mail-downloads",
            category: .library,
            paths: ["Library/Mail Downloads", "Library/Containers/com.apple.mail/Data/Library/Mail Downloads"],
            handling: .trash,
            heldBack: .openedFromMail
        ),
        // Blizzard's support names this folder as the Battle.net cache, whose removal does not affect game data
        // (us.support.blizzard.com/en/article/34721). It belongs to every account on the Mac.
        Definition(
            id: "battlenet-cache",
            category: .library,
            paths: ["/Users/Shared/Blizzard/Battle.net"],
            handling: .trash,
            heldBack: .sharedWithEveryone
        ),
        // Services that run as root write here, and Peel can't see what they hold open, so what one wrote in the last
        // minutes stays, and a log's folder, which launchd never makes again, is never offered whole.
        Definition(
            id: "system-caches",
            category: .library,
            paths: ["/Library/Caches"],
            handling: .trash,
            leavesMacOSsOwn: true,
            holdsBackRecentWrites: true
        ),
        // macOS's storage extension for GarageBand names these folders as the sound library GarageBand, Logic Pro,
        // and MainStage share, which they download again when asked, and removes them only while GarageBand is closed.
        Definition(
            id: "sound-library",
            category: .media,
            paths: [
                "/Library/Application Support/GarageBand/Instrument Library",
                "/Library/Application Support/GarageBand/Learn to Play/Basic Lessons",
                "/Library/Application Support/Logic/Alchemy Samples",
                "/Library/Application Support/Logic/Channel Strip Settings",
                "/Library/Application Support/Logic/EXS Factory Samples",
                "/Library/Application Support/Logic/Plug-In Settings",
                "/Library/Application Support/Logic/Sampler Instruments",
                "/Library/Application Support/Logic/Ultrabeat Samples",
                "/Library/Audio/Apple Loops/Apple",
                "/Library/Audio/Impulse Responses/Apple",
            ],
            handling: .trash,
            heldBack: .soundLibrary,
            usedWhileOpenBy: ["com.apple.garageband10", "com.apple.logic10", "com.apple.mainstage3"]
        ),
        Definition(
            id: "system-logs",
            category: .library,
            paths: ["/Library/Logs", "/Library/Logs/DiagnosticReports"],
            handling: .trash,
            leavesMacOSsOwn: true,
            holdsBackRecentWrites: true,
            onlyFilesIn: ["/Library/Logs/DiagnosticReports"],
            keepsItsFolders: true
        ),
        // Homebrew's services write their logs in its `var/log`, some in a folder of their own, such as nginx's.
        // `brew services start` makes such a folder, and launchd makes a missing log file again but never a folder
        // (`man launchd.plist`), so only the files go. A log a running service holds open frees nothing when moved.
        Definition(
            id: "homebrew-logs",
            category: .development,
            paths: ["/opt/homebrew/var/log"],
            handling: .trash,
            holdsBackRecentWrites: true,
            keepsItsFolders: true
        ),
        Definition(
            id: "homebrew-data",
            category: .development,
            paths: [],
            handling: .readOnly,
            isRemovedByHand: true,
            places: { home, root in HomebrewData.prefixes(home: home, root: root).flatMap(HomebrewData.folders(in:)) },
            placeNotes: HomebrewData.notes(on:)
        ),
        Definition(
            id: "tex-live",
            category: .development,
            paths: [],
            handling: .readOnly,
            isRemovedByHand: true,
            places: { _, root in TeXLive.years(root: root) },
            placeNotes: TeXLive.notes(on:)
        ),
        Definition(
            id: "dotnet-sdks",
            category: .development,
            paths: [],
            handling: .readOnly,
            isRemovedByHand: true,
            places: DotNetSDKs.versions(home:root:),
            placeNotes: DotNetSDKs.notes(on:)
        ),
    ]

    /// What measuring an area found: its size, and whether a folder in it ran out of time, which says nothing of how
    /// big it is, while one macOS refused says only that the area is at least what was seen.
    struct Measured {
        let size: SizeTotal
        let ranOutOfTime: Bool
        /// What each measured place took.
        var parts: [URL: SizeTotal] = [:]
        var unread: [URL] = []
        var late: [URL] = []

        /// Listed whatever its size when a folder ran out of time, since it may be the biggest one, or when nothing
        /// in it could be read, so the person learns Peel couldn't look; otherwise by what was seen.
        func isShown(over minimumSize: Int64) -> Bool {
            ranOutOfTime || !size.isComplete && size.known == 0 || size.known >= minimumSize
        }

        /// What ran out of time first, then the biggest of what was seen.
        func comesBefore(_ other: Measured) -> Bool {
            ranOutOfTime != other.ranOutOfTime ? ranOutOfTime : size.known > other.size.known
        }
    }

    /// The areas in the order the page lists them. Areas of one size go by their identifier, so they keep one order
    /// whichever measurement ended first.
    static func inOrder(
        _ areas: [(definition: Definition, urls: [URL], measured: Measured)]
    ) -> [(definition: Definition, urls: [URL], measured: Measured)] {
        areas.sorted { lhs, rhs in
            lhs.measured.comesBefore(rhs.measured)
                || !rhs.measured.comesBefore(lhs.measured) && lhs.definition.id < rhs.definition.id
        }
    }

    /// The total size of `urls` less what is excluded inside them, a few at a time, since one that doesn't answer would
    /// delay the rest by its whole budget. A folder read only in part counts what was seen; one that ran out of time (a
    /// file provider can stall a read for minutes), or holds an excluded place that did, is unknown, and so is one
    /// holding an excluded place macOS refused, though no time ran out.
    private static func size(
        of urls: [URL],
        leaving exclusions: Exclusions,
        measure: @escaping LeftoverScanner.Measure
    ) async -> Measured {
        let unknown = SizeTotal(known: 0, isComplete: false)
        let measured = await urls.concurrentMap(width: LeftoverScanner.concurrentMeasurements) { url -> Measured in
            guard !Task.isCancelled, let contents = await measure(url) else {
                return Measured(size: unknown, ranOutOfTime: true)
            }
            var known = contents.size
            for place in exclusions.places(inside: url) where !place.isMissing {
                guard let excluded = await measure(place) else { return Measured(size: unknown, ranOutOfTime: true) }
                guard !excluded.couldNotBeRead else { return Measured(size: unknown, ranOutOfTime: false) }
                known -= excluded.size
            }
            return Measured(
                size: SizeTotal(known: max(0, known), isComplete: !contents.couldNotBeRead), ranOutOfTime: false
            )
        }
        // A stopped scan starts nothing more, so it answers for fewer places than it was given.
        let isWhole = measured.count == urls.count
        return Measured(
            size: SizeTotal(combining: measured.map(\.size) + (isWhole ? [] : [unknown])),
            ranOutOfTime: !isWhole || measured.contains(where: \.ranOutOfTime),
            parts: Dictionary(zip(urls, measured.map(\.size)), uniquingKeysWith: { first, _ in first }),
            unread: zip(urls, measured).filter { !$1.size.isComplete && !$1.ranOutOfTime }.map(\.0),
            late: zip(urls, measured).filter(\.1.ranOutOfTime).map(\.0)
        )
    }

    /// The folders Space empties. Each stays itself, since Space moves what is inside, never the folder.
    static func emptiedFolders(in environment: SearchEnvironment) -> [URL] {
        definitions.filter { $0.handling == .trash }.flatMap {
            $0.urls(
                home: environment.homeDirectory, root: environment.rootDirectory,
                userCache: environment.userCacheDirectory
            )
        }
    }

    /// Every app's container, listed rather than matched with `glob`, which stops at 128 paths.
    static func appContainers(in home: URL) -> [URL] {
        folders(in: home.appending(path: "Library/Containers", directoryHint: .isDirectory))
    }

    /// Every group container but Apple's own, which hold what macOS keeps for its apps and are never emptied.
    static func groupContainers(in home: URL) -> [URL] {
        folders(in: home.appending(path: "Library/Group Containers", directoryHint: .isDirectory))
            .filter { !ProtectedData.isApplesName($0.lastPathComponent) }
    }

    /// What an area can offer in its `folders`: every child that is not one of the folders themselves, nothing named
    /// for macOS in an area that leaves macOS's own out, and the files of each child folder in place of the folder
    /// where macOS files its reports into folders and in an area that keeps its folders.
    private static func offered(
        in folders: [URL], of definition: Definition, home: URL, root: URL, exclusions: Exclusions
    ) async -> [URL] {
        let paths = Set(folders.map(PathPattern.comparablePath))
        let filesOnly = Set(definition.onlyFilesIn(home: home, root: root).map(PathPattern.comparablePath))
        var offered: [URL] = []
        for folder in folders {
            // A folder that can't be listed is measured whole, so its size reads as unknown, never as nothing.
            guard let names = try? FolderEntries.names(at: folder.path(percentEncoded: false)) else {
                offered.append(folder)
                continue
            }
            let kept = names.filter {
                !ProtectedData.isLeftByFinder($0) && !(definition.leavesMacOSsOwn && isMacOSsOwn($0))
            }
            let silent = await SlowRead.silentEntries(among: kept, in: folder)
            let children = kept.filter { name in
                let child = folder.appending(path: name)
                return !paths.contains(PathPattern.comparablePath(of: child))
                    && !(silent.contains(name) ? exclusions.excludesByName(child) : exclusions.excludes(child))
            }.map { folder.appending(path: $0) }
            guard definition.keepsItsFolders || filesOnly.contains(PathPattern.comparablePath(of: folder)) else {
                offered += children
                continue
            }
            offered += children.flatMap { child -> [URL] in
                let path = child.path(percentEncoded: false)
                guard !silent.contains(child.lastPathComponent), child.isRealFolder,
                      let inside = try? FolderEntries.names(at: path)
                else { return [child] }
                return inside.filter { !ProtectedData.isLeftByFinder($0) }
                    .map { child.appending(path: $0) }.filter { !$0.isRealFolder && !exclusions.excludes($0) }
            }
        }
        return offered
    }

    /// Whether macOS keeps `name` for its own services in a folder every account shares.
    static func isMacOSsOwn(_ name: String) -> Bool {
        ProtectedData.isApplesName(name) || SystemFolders.keeps(name, in: .caches)
            || SystemFolders.keeps(name, in: .logs)
    }

    private static func folders(in parent: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: parent.path(percentEncoded: false))) ?? []
        return names.sorted().map { parent.appending(path: $0, directoryHint: .isDirectory) }.filter(\.isRealFolder)
    }

    /// Anything smaller than this is noise in a report about space.
    public static let minimumSize: Int64 = 50 * 1_000_000

    /// What is excluded is left out: an area that is excluded is not listed, and what is excluded inside one is
    /// not counted in its size.
    @concurrent
    public static func scan(
        in environment: SearchEnvironment = .current,
        minimumSize: Int64 = SpaceInventory.minimumSize,
        keeping: Set<String> = [],
        exclusions: Exclusions = .none
    ) async -> SpaceReport {
        await scan(
            home: environment.homeDirectory,
            root: environment.rootDirectory,
            userCache: environment.userCacheDirectory,
            minimumSize: minimumSize,
            keeping: keeping,
            exclusions: exclusions,
            measure: LeftoverScanner.walk
        )
    }

    /// `root` is where the paths outside the home folder start, so a test can point it at a folder of its own.
    @concurrent
    static func scan(
        home: URL,
        root: URL = URL(filePath: "/", directoryHint: .isDirectory),
        userCache: URL? = nil,
        minimumSize: Int64,
        keeping: Set<String> = [],
        exclusions: Exclusions = .none,
        measure: @escaping LeftoverScanner.Measure,
        simctlRuntimeHelp: @escaping @Sendable () async -> String? = { await Simctl.runtimeHelp() }
    ) async -> SpaceReport {
        let containers = appContainers(in: home)
        let groups = groupContainers(in: home)
        var found: [(definition: Definition, places: Places)] = []
        for definition in definitions {
            found.append((definition, await places(
                of: definition, home: home, root: root, userCache: userCache, exclusions: exclusions,
                containers: containers, groups: groups
            )))
        }
        var seen: Set<String> = []
        let keptElsewhere = found.flatMap(\.places.behindALink).filter {
            seen.insert(PathPattern.comparablePath(of: $0)).inserted
        }
        let wanted = found.filter { !$0.places.toRead.isEmpty }.map { ($0.definition, $0.places.toRead) }
        let asksSimctl = wanted.contains { definition, _ in definition.commands.contains { $0.need != nil } }
        async let simctlHelp = asksSimctl ? simctlRuntimeHelp() : nil

        // Four areas are measured at a time. One after another, the wait would be the sum of them all, and a
        // folder that never answers would delay every area after it by its whole budget. Four leaves room for
        // the rest of the app.
        var measured: [(definition: Definition, urls: [URL], measured: Measured)] = []
        await withTaskGroup(of: (Definition, [URL], Measured).self) { group in
            var pending = wanted.makeIterator()
            func addNext() -> Bool {
                guard !Task.isCancelled, let (definition, urls) = pending.next() else { return false }
                group.addTask {
                    let measured = definition.measuresWhatItOffers
                        ? await offered(in: urls, of: definition, home: home, root: root, exclusions: exclusions) : urls
                    return (definition, urls, await size(of: measured, leaving: exclusions, measure: measure))
                }
                return true
            }
            for _ in 0..<4 where addNext() {}
            while let area = await group.next() {
                _ = addNext()
                measured.append(area)
            }
        }
        var sizes: [String: SpaceGrowth.Size] = [:]
        for (definition, places) in found where places.areAllKnown && !places.areExcluded {
            let size = places.toRead.isEmpty
                ? SizeTotal(known: 0, isComplete: places.behindALink.isEmpty)
                : measured.first { $0.definition.id == definition.id }?.measured.size
            guard let size, size.isComplete else { continue }
            sizes[definition.id] = .init(bytes: size.known, rule: rule(of: definition, exclusions: exclusions))
        }
        let help = await simctlHelp
        // An area in `keeping`, open on its page, stays listed whatever its size, so a move doesn't close its page.
        let shown = inOrder(
            measured.filter { keeping.contains($0.definition.id) || $0.measured.isShown(over: minimumSize) }
        )
        lazy var mayBeMissing = FullDiskAccess.mayBeMissing()
        let items = shown.map { definition, urls, measured in
            var item = item(
                definition, urls: urls, size: measured.size, home: home, root: root, simctlRuntimeHelp: help
            )
            if definition.places != nil {
                item.placeSizes = measured.parts
                item.placeNotes = definition.placeNotes?(urls) ?? [:]
            }
            item.ranOutOfTime = measured.ranOutOfTime
            item.unread = measured.unread
            item.late = measured.late
            if !measured.size.isComplete, urls.contains(where: { FullDiskAccess.whyUnlistable($0) == .privacy }) {
                item.needsFullDiskAccess = mayBeMissing
                item.staysClosedWithFullDiskAccess = !mayBeMissing
            }
            return item
        }

        return SpaceReport(
            items: items,
            needsFullDiskAccess: items.contains(where: \.needsFullDiskAccess),
            keptElsewhere: keptElsewhere.map { LinkedPlace($0, home: home) },
            sizes: sizes
        )
    }

    /// What the size of an area counts: its folders, and what the exclusions leave out of them.
    private static func rule(of definition: Definition, exclusions: Exclusions) -> String {
        let counted = definition.paths + ["containers"] + definition.containerFolders
            + ["groups", definition.groupContainerFolder ?? "", "files"] + definition.onlyFilesIn
            + ["\(definition.isTheUserCacheFolder) \(definition.leavesMacOSsOwn) \(definition.keepsItsFolders)"]
            + ["excluded"] + exclusions.paths.map { $0.path(percentEncoded: false) }.sorted()
            + exclusions.bundleIdentifiers.sorted()
        return String(SHA256.hash(data: Data(counted.joined(separator: "\n").utf8)).hexadecimal.prefix(16))
    }

    private typealias Places = (toRead: [URL], behindALink: [URL], areExcluded: Bool, areAllKnown: Bool)

    private static func places(
        of definition: Definition, home: URL, root: URL, userCache: URL?, exclusions: Exclusions, containers: [URL],
        groups: [URL]
    ) async -> Places {
        let named = definition.urls(home: home, root: root, userCache: userCache)
        let linked = await LinkedPlace.places(among: named, home: home)
        let onTheWay = named.filter { !$0.isBehindALink(in: home) }
        let here = onTheWay.filter { FileManager.default.fileExists(atPath: PathPattern.comparablePath(of: $0)) }
        let inContainers = definition.containerFolders.flatMap { folder in
            containers.map { $0.appending(path: folder, directoryHint: .isDirectory) }.filter(\.isRealFolder)
        } + (definition.groupContainerFolder.map { folder in
            groups.map { $0.appending(path: folder, directoryHint: .isDirectory) }.filter(\.isRealFolder)
        } ?? [])
        let toRead = (here + inContainers).filter { !exclusions.excludes($0) }
        let behindALink = linked.filter { !exclusions.excludesByName($0) }
        let isAnywhere = !(here + inContainers + linked).isEmpty
        let areAllKnown = onTheWay.allSatisfy { here.contains($0) || $0.isMissing }
        return (toRead, behindALink, isAnywhere && toRead.isEmpty && behindALink.isEmpty, areAllKnown)
    }

    public enum Named: Sendable {
        case area(SpaceItem, keptElsewhere: [LinkedPlace])
        case unknown
        case notOnThisMac
        case excluded
        case keptElsewhere([LinkedPlace])
    }

    @concurrent
    public static func area(
        named name: String, in environment: SearchEnvironment = .current, exclusions: Exclusions = .none
    ) async -> Named {
        guard let definition = definitions.first(where: { $0.id.caseInsensitiveCompare(name) == .orderedSame }) else {
            return .unknown
        }
        let home = environment.homeDirectory
        let root = environment.rootDirectory
        let places = await places(
            of: definition, home: home, root: root, userCache: environment.userCacheDirectory, exclusions: exclusions,
            containers: definition.containerFolders.isEmpty ? [] : appContainers(in: home),
            groups: definition.groupContainerFolder == nil ? [] : groupContainers(in: home)
        )
        let keptElsewhere = places.behindALink.map { LinkedPlace($0, home: home) }
        guard !places.toRead.isEmpty else {
            if !keptElsewhere.isEmpty { return .keptElsewhere(keptElsewhere) }
            return places.areExcluded ? .excluded : .notOnThisMac
        }
        let help = definition.commands.contains { $0.need != nil } ? await Simctl.runtimeHelp() : nil
        var item = item(
            definition, urls: places.toRead, size: SizeTotal(known: 0, isComplete: false), home: home, root: root,
            simctlRuntimeHelp: help
        )
        item.placeNotes = definition.placeNotes?(places.toRead) ?? [:]
        return .area(item, keptElsewhere: keptElsewhere)
    }

    public struct PlaceSizes: Sendable {
        public let sizes: [URL: SizeTotal]
        public let unread: [URL]
        public let late: [URL]
        public let needsFullDiskAccess: Bool
    }

    @concurrent
    public static func sizes(of area: SpaceItem, exclusions: Exclusions = .none) async -> PlaceSizes {
        let measured = await size(of: area.urls, leaving: exclusions, measure: LeftoverScanner.walk)
        return PlaceSizes(
            sizes: measured.parts, unread: measured.unread, late: measured.late,
            needsFullDiskAccess: FullDiskAccess.wouldOpen(anyOf: measured.unread)
        )
    }

    static func item(
        _ definition: Definition,
        urls: [URL],
        size: SizeTotal,
        home: URL,
        root: URL,
        simctlRuntimeHelp help: String?
    ) -> SpaceItem {
        let counted: [SpaceItem.ContainerFolders] = [
            ("Library/Containers", definition.containerFolders, false),
            ("Library/Group Containers", definition.groupContainerFolder.map { [$0] } ?? [], true),
        ].compactMap { path, folders, areGroups in
            let parent = home.appending(path: path, directoryHint: .isDirectory)
            let containers = Set(urls.compactMap { container(of: $0, in: parent) })
            guard !folders.isEmpty, !containers.isEmpty else { return nil }
            return SpaceItem.ContainerFolders(
                parent: parent, folders: folders.map { URL(filePath: $0).lastPathComponent },
                containers: containers.count, areGroups: areGroups
            )
        }
        let managingAppIsMissing = definition.managedBy.map { !$0.oneIsOnThisMac } ?? false
        let isRemovedByHand = definition.isRemovedByHand
            || managingAppIsMissing && definition.managedBy?.isRemovedByHandOnceGone == true
        return SpaceItem(
            id: definition.id,
            category: definition.category,
            urls: urls,
            size: size,
            handling: definition.handling,
            heldBack: definition.heldBack,
            leavesMacOSsOwn: definition.leavesMacOSsOwn,
            holdsBackRecentWrites: definition.holdsBackRecentWrites,
            onlyFilesIn: definition.onlyFilesIn(home: home, root: root),
            keepsItsFolders: definition.keepsItsFolders,
            commands: isRemovedByHand
                ? [] : definition.commands.filter { $0.isKnown(simctlRuntimeHelp: help) }.map(\.line),
            commandsDelete: definition.commandsDelete,
            managingAppIsMissing: managingAppIsMissing,
            isRemovedByHand: isRemovedByHand,
            isFreedByPeel: definition.isFreedByPeel,
            usedWhileOpenBy: definition.usedWhileOpenBy,
            inContainers: counted,
            placesNotCounted: counted.isEmpty ? nil : urls.filter { url in
                !counted.contains { container(of: url, in: $0.parent) != nil }
            }
        )
    }

    /// The name of the folder directly in `parent` that holds `url`.
    static func container(of url: URL, in parent: URL) -> String? {
        let path = PathComponents.of(PathPattern.comparablePath(of: url))
        let folder = PathComponents.of(PathPattern.comparablePath(of: parent))
        return path.count > folder.count && path.starts(with: folder) ? path[folder.count] : nil
    }
}
