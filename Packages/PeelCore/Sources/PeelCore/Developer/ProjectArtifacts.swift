public import Foundation
internal import PeelPrivileged

/// A folder a build or a package manager leaves inside a project. It counts only when the project file behind it
/// sits beside it (`package.json` for `node_modules`), so a `build` folder no tool made is left alone.
public struct ProjectArtifact: Sendable, Hashable, Identifiable {
    public let url: URL
    public let project: URL
    public let name: String
    /// Nil for a folder known only by the cache directory tag its tool wrote, which does not say which tool it was.
    public let tool: String?
    /// Nil when it was not measured, which is not the same as empty.
    public let size: Int64?
    /// The latest change in the project's own files, its artifacts left out.
    public let lastActivity: Date?
    public var lastActivityIsCertain = true
    /// False when the read of the project's last change didn't end within its budget, which says nothing of its size.
    public var lastActivityWasReadInTime = true
    /// A name that says nothing on its own, like `build` or `target`: shown, never selected for the user.
    public let hasGenericName: Bool
    /// Installed packages, which a build does not make again on its own: shown, never selected for the user.
    public let isEnvironment: Bool
    public var heldBack: HoldBack?
    /// The folder above the chosen folder its walk began in, so a link on the way since the scan stops the move.
    public var foundBelow: URL? = nil

    public var id: URL { url }

    public var isRecentlyActive: Bool {
        guard let lastActivity else { return false }
        return lastActivity > Date.now.addingTimeInterval(-ProjectArtifacts.recentlyActive)
    }

    public enum Kept: Sendable, Equatable {
        case heldBack(HoldBack)
        case installedPackages
        case genericName
        case changedRecently
        case lastChangeNotKnown
        case lastChangeNotReadInTime
    }

    /// Why Peel doesn't suggest it, or nil when it does. What time doesn't change comes first, so a folder that will
    /// never be suggested on its own doesn't read as one that only has to wait.
    public var keptBecause: Kept? {
        if let heldBack { return .heldBack(heldBack) }
        if isEnvironment { return .installedPackages }
        if hasGenericName { return .genericName }
        if isRecentlyActive { return .changedRecently }
        if !lastActivityWasReadInTime { return .lastChangeNotReadInTime }
        if !lastActivityIsCertain { return .lastChangeNotKnown }
        return nil
    }

    public var isRecommended: Bool { keptBecause == nil }
}

extension ProjectArtifact: FoundByAScan {
    public var scanIdentity: ScanIdentity? { nil }
}

extension Collection where Element == ProjectArtifact {
    public var selectableRows: SelectableRows<URL> {
        SelectableRows(
            rows: map(\.url), selectable: filter { $0.heldBack?.cannotBeMoved != true }.map(\.url),
            recommended: filter(\.isRecommended).map(\.url)
        )
    }
}

public enum ProjectArtifacts {
    /// A project changed within this time is in use, so none of its artifacts are selected for the user.
    public static let recentlyActive: TimeInterval = 7 * 24 * 60 * 60

    /// When a project's own files last changed, as far as its artifacts' walks could tell.
    public enum LastChange: Sendable, Equatable {
        /// Seen within `recentlyActive`, which is true however much of the project was read.
        case recently
        case at(Date)
        /// The project was too large to read whole, so the newest date seen is only a sample's.
        case notKnown
        /// The read didn't end in time, as on a slow disk.
        case notReadInTime
        case none
    }

    public static func lastChange(of artifacts: [ProjectArtifact]) -> LastChange {
        if artifacts.contains(where: \.isRecentlyActive) { return .recently }
        if artifacts.contains(where: { !$0.lastActivityWasReadInTime }) { return .notReadInTime }
        if artifacts.contains(where: { !$0.lastActivityIsCertain }) { return .notKnown }
        return artifacts.compactMap(\.lastActivity).max().map { .at($0) } ?? .none
    }

    public struct BackupMarks: Sendable, Equatable {
        /// What turning the Time Machine switch on leaves out of backups: never a folder with a generic name, since the
        /// mark travels with the folder, even into a copy of it (`man tmutil`), never an environment, which holds what
        /// no build makes again (`.terraform` keeps the chosen workspace and the backend's settings), and never one
        /// held back, whose hold back says a build does not make all of it again.
        public let markable: [URL]
        /// The folders carrying a mark that is Peel's to take away when the switch goes off: one it could have put, so
        /// the switch can put it back, or one it says it put.
        public let marked: [URL]
        /// The folders whose own mark is another's: on what Peel never marks a mark is its tool's, as Cargo marks
        /// `target` and Poetry each environment, or the person's. The switch neither shows it nor takes it away.
        public let markedByOthers: [URL]
        /// True when the disk the artifacts are on keeps no extended attributes of its own (`getattrlist(2)`,
        /// VOL_CAP_INT_EXTENDED_ATTR), so macOS would write each mark in a `._` file beside its folder: Peel adds none
        /// there, and takes away one already there.
        public let keepsNoMarks: Bool
        private let shown: [URL]
        private let excluded: Set<URL>

        /// `excludedFromAbove`: what Time Machine leaves out through a folder above or a rule of its own, not Peel's.
        public init(
            _ artifacts: [ProjectArtifact], excluded: Set<URL>, excludedFromAbove: Set<URL>, markedByPeel: Set<URL> = []
        ) {
            let considered = artifacts.filter { !$0.hasGenericName && !$0.isEnvironment && $0.heldBack == nil }
                .map(\.url)
            let markedItself = { (artifact: ProjectArtifact) in
                excluded.contains(artifact.url) && !excludedFromAbove.contains(artifact.url)
            }
            keepsNoMarks = artifacts.first.flatMap {
                VolumeInterfaces(of: $0.url.path(percentEncoded: false))?.says(VOL_CAP_INT_EXTENDED_ATTR)
            } == false
            markable = keepsNoMarks ? [] : considered.filter { !excludedFromAbove.contains($0) }
            let isPeels = { (url: URL) in considered.contains(url) || markedByPeel.contains(url) }
            marked = artifacts.filter { markedItself($0) && isPeels($0.url) }.map(\.url)
            markedByOthers = artifacts.filter { markedItself($0) && !isPeels($0.url) }.map(\.url)
            shown = considered + marked.filter { !considered.contains($0) }
            self.excluded = excluded
        }

        /// On while everything the switch is about is left out of backups, what Peel marked before included.
        public var isOn: Bool { !shown.isEmpty && shown.allSatisfy(excluded.contains) }
        public var canChange: Bool { !markable.isEmpty || !marked.isEmpty }

        public func folders(turning isOn: Bool) -> [URL] { isOn ? markable : marked }
    }

    struct Definition: Sendable {
        let name: String
        /// A leading `*` matches any name with that ending, as in `*.xcodeproj`, and a path names a file inside a
        /// folder beside the artifact, as in `ProjectSettings/ProjectVersion.txt`.
        let markers: [String]
        let tool: String
        let isGeneric: Bool
        var isEnvironment = false
        /// Where the tool documents the folder: a page, or what Xcode itself prints.
        let source: String
        /// What the folder holds that only its tool writes, for a kind no project file stands beside.
        var proof: Proof?
        /// Why a folder of this kind is never suggested, whatever the scan saw inside: what it keeps besides its build.
        var heldBack: HoldBack?
        var isFoundOnlyByItsTag = false
        /// Known whatever its name with no file of its tool beside it, so read from its own listing.
        var isKnownByItself: Bool { name == "*" && markers.isEmpty && !isFoundOnlyByItsTag }
        /// The tool clones its dependencies inside and clones them again, so a repository there is not the person's.
        var remakesItsClones = false

        /// Names ending in `*` are prefixes, and a path such as `tmp/cache` names a folder inside another.
        func candidates(among names: Set<String>, in folder: URL) -> [String] {
            let parts = PathComponents.of(name)
            guard let first = parts.first, let last = parts.last else { return [] }
            guard last.hasSuffix("*") else { return names.contains(first) ? [name] : [] }
            let above = parts.dropLast().joined(separator: "/")
            guard above.isEmpty || names.contains(first) else { return [] }
            let entries = above.isEmpty
                ? Array(names) : ProjectArtifacts.contents(of: folder.appending(path: above))?.map(\.lastPathComponent)
            let prefix = last.dropLast()
            return (entries ?? []).filter { $0.hasPrefix(prefix) && $0.count > prefix.count }
                .map { above.isEmpty ? $0 : "\(above)/\($0)" }.sorted()
        }

        /// Whether a file of the tool stands in `folder`, or the kind needs none.
        func hasMarker(besides names: Set<String>, in folder: URL) -> Bool {
            markers.isEmpty || markers.contains { marker in
                if marker.hasPrefix("*") {
                    let suffix = marker.dropFirst()
                    return names.contains { $0.hasSuffix(suffix) && $0.count > suffix.count }
                }
                guard let first = PathComponents.of(marker).first, names.contains(first) else { return false }
                return first == marker || Proof.holds(marker).holds(at: folder)
            }
        }
    }

    enum Proof: Sendable {
        static let venv = Proof.holds("pyvenv.cfg")
        static let conda = Proof.holds("conda-meta/history")

        /// A file the tool always writes inside, as `venv` writes `pyvenv.cfg`.
        case holds(String)
        /// That file, inside or in a folder directly inside: tox and Nox tag the folder that holds their environments.
        case holdsAtOrOneLevelDown(String)
        /// Nothing but files with this ending, as Python writes only compiled `.pyc` files into `__pycache__`.
        case holdsOnlyFilesEnding(String)
        /// Nothing but entries with these names, `including` among them.
        case holdsOnly(Set<String>, including: String)
        /// Only folders named by a lowercase hexadecimal digest of this length, as Ruby Sass names its cache's.
        case holdsOnlyFoldersNamedByDigest(characters: Int)
        /// A file whose name begins and ends so, as Serverless Components names a deployment's state
        /// `Template.<name>.json`.
        case holdsAFileNamed(prefix: String, suffix: String)

        /// Whether a folder whose entries are `names` can hold this, so a proof that needs a name is read only once the
        /// name is there.
        func mayHold(among names: Set<String>) -> Bool {
            guard case .holds(let name) = self else { return true }
            return PathComponents.of(name).first.map(names.contains) ?? false
        }

        func holds(at url: URL) -> Bool {
            switch self {
            case .holds(let name):
                var info = stat()
                let path = url.appending(path: name).path(percentEncoded: false)
                return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
            case .holdsAtOrOneLevelDown(let name):
                let inside = ProjectArtifacts.contents(of: url)?.filter(ProjectArtifacts.isRealFolder) ?? []
                return ([url] + inside).contains { Proof.holds(name).holds(at: $0) }
            case .holdsOnly(let names, let including):
                let path = url.path(percentEncoded: false)
                let entries = Set((try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [])
                return entries.contains(including) && entries.isSubset(of: names)
            case .holdsOnlyFilesEnding(let ending):
                let entries = (try? FileManager.default.contentsOfDirectory(
                    at: url, includingPropertiesForKeys: [.isRegularFileKey]
                )) ?? []
                return !entries.isEmpty && entries.allSatisfy { entry in
                    entry.lastPathComponent.hasSuffix(ending)
                        && (try? entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                }
            case .holdsOnlyFoldersNamedByDigest(let characters):
                let entries = ProjectArtifacts.contents(of: url) ?? []
                return !entries.isEmpty && entries.allSatisfy { entry in
                    let name = entry.lastPathComponent.utf8
                    return name.count == characters && name.allSatisfy { "0123456789abcdef".utf8.contains($0) }
                        && ProjectArtifacts.isRealFolder(entry)
                }
            case .holdsAFileNamed(let prefix, let suffix):
                return (ProjectArtifacts.contents(of: url) ?? []).contains { entry in
                    let name = entry.lastPathComponent
                    return name.count > prefix.count + suffix.count && name.hasPrefix(prefix) && name.hasSuffix(suffix)
                        && (try? entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                }
            }
        }
    }

    private static let gradleFiles = ["build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts"]
    private static let pythonProjectFiles = ["pyproject.toml", "requirements.txt", "Pipfile", "setup.py"]
    private static let nextConfigFiles = ["next.config.js", "next.config.mjs", "next.config.ts", "next.config.mts"]
    private static let samProjectFiles = ["template.yaml", "template.yml", "samconfig.toml"]
    private static let nuxtConfigFiles = ["nuxt.config.ts", "nuxt.config.js", "nuxt.config.mjs"]
    private static let astroConfigFiles = ["mjs", "js", "cjs", "ts", "mts", "cts"].map { "astro.config." + $0 }
    private static let expoConfigFiles = ["app.json", "app.config.js", "app.config.ts"]
    private static let viteConfigFiles = ["ts", "mts", "cts", "js", "mjs", "cjs"].map { "vite.config." + $0 }
    private static let vitestConfigFiles = ["ts", "mts", "cts", "js", "mjs", "cjs"].map { "vitest.config." + $0 }
    private static let gatsbyConfigFiles = ["gatsby-config.js", "gatsby-config.ts", "gatsby-config.mjs"]
    private static let jekyllConfigFiles = ["_config.yml", "_config.yaml", "_config.toml"]
    private static let quartoProjectFiles = ["_quarto.yml", "_quarto.yaml"]
    private static let eleventyConfigFiles = [".eleventy.js"] + ["buildawesome.config", "eleventy.config"].flatMap { name in
        ["js", "mjs", "cjs", "ts", "mts", "cts"].map { "\(name).\($0)" }
    }
    private static let docusaurusConfigFiles = ["ts", "mts", "cts", "js", "mjs", "cjs"].map { "docusaurus.config." + $0 }
    private static let nycConfigFiles = [".nycrc", ".nycrc.json", ".nycrc.yaml", ".nycrc.yml"]
        + ["js", "cjs", "mjs"].map { "nyc.config." + $0 }
    private static let serverlessFiles = ["yml", "yaml", "json", "js", "mjs", "cjs", "ts"].map { "serverless." + $0 }
    private static let reactRouterConfigFiles = ["js", "jsx", "ts", "tsx", "mjs", "mts"].map { "react-router.config." + $0 }
    private static let remixConfigFiles = ["js", "cjs", "mjs"].map { "remix.config." + $0 }
    private static let unityProjectFile = "ProjectSettings/ProjectVersion.txt"
    private static let dotNetProjectFiles = ["*.csproj", "*.fsproj", "*.vbproj", "*.sln"]
    private static let pytestFiles = [
        "pytest.toml", ".pytest.toml", "pytest.ini", ".pytest.ini", "pyproject.toml", "tox.ini", "setup.cfg",
        "conftest.py",
    ]

    static let definitions: [Definition] = [
        Definition(
            name: "node_modules", markers: ["package.json"], tool: "npm", isGeneric: false,
            source: "https://docs.npmjs.com/cli/v11/configuring-npm/folders"
        ),
        Definition(
            name: ".build", markers: ["Package.swift"], tool: "Swift Package Manager", isGeneric: false,
            source: "Xcode 27: swift build --help (--scratch-path, default .build)", remakesItsClones: true
        ),
        Definition(
            name: "Pods", markers: ["Podfile"], tool: "CocoaPods", isGeneric: false,
            source: "https://guides.cocoapods.org/using/using-cocoapods.html"
        ),
        // Only what `carthage build` makes: `Carthage/Checkouts` holds the dependencies' source, which people commit
        // in and, with `--use-submodules`, change.
        Definition(
            name: "Carthage/Build", markers: ["Cartfile"], tool: "Carthage", isGeneric: false,
            source: "https://github.com/Carthage/Carthage/blob/e33e133a5427129b38bfb1ae18d8f56b29a93204/Documentation/Artifacts.md"
        ),
        Definition(
            name: "DerivedData", markers: ["*.xcodeproj", "*.xcworkspace"], tool: "Xcode", isGeneric: false,
            source: "Xcode 27: man xcodebuild (-derivedDataPath)"
        ),
        Definition(
            name: ".next", markers: nextConfigFiles, tool: "Next.js", isGeneric: false,
            source: "https://nextjs.org/docs/app/api-reference/config/next-config-js/distDir"
        ),
        Definition(
            name: ".nuxt", markers: nuxtConfigFiles, tool: "Nuxt", isGeneric: false,
            source: "https://nuxt.com/docs/4.x/directory-structure/nuxt"
        ),
        Definition(
            name: ".output", markers: nuxtConfigFiles, tool: "Nuxt", isGeneric: false,
            source: "https://nuxt.com/docs/4.x/directory-structure/output"
        ),
        Definition(
            name: ".svelte-kit", markers: ["svelte.config.js"], tool: "SvelteKit", isGeneric: false,
            source: "https://svelte.dev/docs/kit/project-structure"
        ),
        // `.astro` also holds `settings.json`, the preferences set with `astro preferences`, kept nowhere else.
        Definition(
            name: ".astro", markers: astroConfigFiles, tool: "Astro", isGeneric: false,
            source: "https://github.com/withastro/astro/blob/0a1036eef62f13c9609362874c5b88434d1e9300/packages/astro/src/preferences/README.md",
            heldBack: .keepsItsSetup
        ),
        Definition(
            name: ".expo", markers: expoConfigFiles, tool: "Expo", isGeneric: false,
            source: "https://github.com/expo/expo/blob/119b336f677fc6ce44658ea34f79ba823028923d/packages/@expo/cli/src/start/project/dotExpo.ts#L56-L69"
        ),
        Definition(
            name: ".angular", markers: ["angular.json"], tool: "Angular", isGeneric: false,
            source: "https://angular.dev/cli/cache"
        ),
        // `.turbo` also keeps `config.json`, where `turbo link` writes the remote cache the repository is linked to,
        // so only its cache is offered.
        Definition(
            name: ".turbo/cache", markers: ["turbo.json"], tool: "Turborepo", isGeneric: false,
            source: "https://turborepo.dev/docs/reference/configuration#cachedir"
        ),
        Definition(
            name: ".rollup.cache", markers: ["package.json"], tool: "@rollup/plugin-typescript", isGeneric: false,
            source: "https://github.com/rollup/plugins/blob/639f45638234c1c3fabfb13615c78bebaef89ef2/packages/typescript/README.md#L289-L296"
        ),
        Definition(
            name: ".rpt2_cache", markers: ["package.json"], tool: "rollup-plugin-typescript2", isGeneric: false,
            source: "https://github.com/ezolenko/rollup-plugin-typescript2/blob/afaf7140fd640beb6164084a8f27f49e5f9b727e/src/index.ts#L52"
        ),
        Definition(
            name: ".vite-ssg-temp", markers: ["package.json"], tool: "Vite SSG", isGeneric: false,
            source: "https://github.com/antfu-collective/vite-ssg/blob/4be6e3c31b905f991cda89bcfd598442f8388ffd/src/node/build.ts#L38-L64"
        ),
        Definition(
            name: ".solid", markers: ["package.json"], tool: "SolidStart", isGeneric: false,
            source: "https://github.com/solidjs/solid-start/blob/2f44d456e4814b997058fb366d7361f0d6b1e4e8/packages/start-static/index.js#L28-L30"
        ),
        Definition(
            name: ".solid-start", markers: ["package.json"], tool: "SolidStart", isGeneric: false,
            source: "https://github.com/solidjs/solid-start/blob/9b943dc4a168e45bdce94dedc8a7ff54d402b4e8/packages/start/src/config/manifest.ts#L84"
        ),
        Definition(
            name: ".swc", markers: ["package.json", ".swcrc"], tool: "SWC", isGeneric: false,
            source: "https://github.com/swc-project/website/blob/81b00b1c8cc95477b64efd7f3f7a366a787757bd/apps/website/docs/docs/configuration/compilation.mdx#L671-L675"
        ),
        // Only the two bundles: `.shopify` also holds the app's local certificate and key, and its logs.
        Definition(
            name: ".shopify/deploy-bundle", markers: ["shopify.app.toml"], tool: "Shopify CLI", isGeneric: false,
            source: "https://github.com/Shopify/cli/blob/a9f536b4c023c89a9153dab0e31f899203443f5a/packages/app/src/cli/services/deploy/bundle.ts#L24-L26"
        ),
        Definition(
            name: ".shopify/dev-bundle", markers: ["shopify.app.toml"], tool: "Shopify CLI", isGeneric: false,
            source: "https://github.com/Shopify/cli/blob/a9f536b4c023c89a9153dab0e31f899203443f5a/packages/app/src/cli/services/dev/app-events/app-event-watcher.ts#L105"
        ),
        Definition(
            name: ".cache", markers: remixConfigFiles, tool: "Remix", isGeneric: true,
            source: "https://github.com/remix-run/remix/blob/5ff6f9a17add06e7f70da48480c1911ad0a1310f/docs/file-conventions/remix-config.md#L70-L73"
        ),
        Definition(
            name: "public/build", markers: remixConfigFiles, tool: "Remix", isGeneric: true,
            source: "https://github.com/remix-run/remix/blob/5ff6f9a17add06e7f70da48480c1911ad0a1310f/docs/file-conventions/remix-config.md#L44-L47"
        ),
        Definition(
            name: "build", markers: remixConfigFiles, tool: "Remix", isGeneric: true,
            source: "https://github.com/remix-run/remix/blob/5ff6f9a17add06e7f70da48480c1911ad0a1310f/docs/file-conventions/remix-config.md#L151-L155"
        ),
        Definition(
            name: "build", markers: reactRouterConfigFiles, tool: "React Router", isGeneric: true,
            source: "https://github.com/remix-run/react-router/blob/dee9ad2dab41889e8fbdc6848b5781255d9f133a/packages/react-router-dev/config/config.ts#L548"
        ),
        Definition(
            name: ".react-router", markers: ["package.json"] + reactRouterConfigFiles, tool: "React Router",
            isGeneric: false,
            source: "https://github.com/remix-run/react-router/blob/dee9ad2dab41889e8fbdc6848b5781255d9f133a/docs/how-to/route-module-type-safety.md#L17-L22"
        ),
        // Serverless Components keeps each deployment's state there too, which the next deployment reads.
        Definition(
            name: ".serverless", markers: serverlessFiles, tool: "Serverless Framework", isGeneric: false,
            source: "https://github.com/serverless-nextjs/serverless-next.js/blob/74ca15346da6d82aaae44e6d97c5e143844ac12c/README.md#L707-L711",
            proof: .holdsAFileNamed(prefix: "Template.", suffix: ".json"), heldBack: .keepsWhatItDeployed
        ),
        Definition(
            name: ".serverless", markers: serverlessFiles, tool: "Serverless Framework", isGeneric: false,
            source: "https://github.com/serverless/serverless/blob/de91219a8c8f28e07c308b2efc5187fae5445208/docs/sf/providers/aws/cli-reference/package.md#L16"
        ),
        // `.trigger` also keeps the dev session's state, so only its builds are offered.
        Definition(
            name: ".trigger/tmp", markers: ["trigger.config.ts", "trigger.config.mjs", "trigger.config.js"],
            tool: "Trigger.dev", isGeneric: false,
            source: "https://github.com/triggerdotdev/trigger.dev/blob/93465d8549a735074d1ce7696bae3faebe577e8d/packages/cli-v3/src/utilities/tempDirectories.ts#L6-L74"
        ),
        Definition(
            name: ".trigger/tmp-*", markers: ["trigger.config.ts", "trigger.config.mjs", "trigger.config.js"],
            tool: "Trigger.dev", isGeneric: false,
            source: "https://github.com/triggerdotdev/trigger.dev/blob/93465d8549a735074d1ce7696bae3faebe577e8d/packages/cli-v3/src/utilities/tempDirectories.ts#L6-L18"
        ),
        // `.vercel` also names the linked project and keeps the variables `vercel pull` wrote.
        Definition(
            name: ".vercel/output", markers: [".vercel/project.json", "vercel.json"], tool: "Vercel", isGeneric: false,
            source: "https://github.com/vercel/vercel/blob/c628be7835e03a965b93e9cf9e2bd5ac2acbf5eb/packages/cli/src/commands/build/index.ts#L366-L383"
        ),
        Definition(
            name: ".nyc_output", markers: ["package.json"] + nycConfigFiles, tool: "nyc", isGeneric: false,
            source: "https://github.com/istanbuljs/nyc/blob/908620475199fa7b9ea0ea8b21d6d8ad6921e3ae/README.md#L87-L113"
        ),
        Definition(
            name: ".docusaurus", markers: docusaurusConfigFiles, tool: "Docusaurus", isGeneric: false,
            source: "https://github.com/facebook/docusaurus/blob/c245217563f6491fdb79bf5ac91bfa16536e5de9/packages/docusaurus/src/commands/clear.ts#L33-L52"
        ),
        Definition(
            name: "build", markers: docusaurusConfigFiles, tool: "Docusaurus", isGeneric: true,
            source: "https://github.com/facebook/docusaurus/blob/c245217563f6491fdb79bf5ac91bfa16536e5de9/packages/docusaurus/src/commands/clear.ts#L33-L52"
        ),
        // Only what `nx reset` removes, the cache and the database together: before Nx's #37111 a database row whose
        // files were gone was a hit that restored nothing. `.nx` can also hold the release plans a team commits.
        Definition(
            name: ".nx", markers: ["nx.json"], tool: "Nx", isGeneric: false,
            source: "https://github.com/nrwl/nx/blob/ead04276f840b920ffab97eb3f809fef2baf130b/packages/nx/src/command-line/reset/reset.ts#L156-L205",
            proof: .holdsOnly(["cache", "workspace-data"], including: "workspace-data")
        ),
        Definition(
            name: ".parcel-cache", markers: ["package.json"], tool: "Parcel", isGeneric: false,
            source: "https://parceljs.org/features/cli/"
        ),
        // Ruby Sass leaves its cache in whatever folder it ran from, so it is known by what it holds.
        Definition(
            name: ".sass-cache", markers: [], tool: "Ruby Sass", isGeneric: false,
            source: "https://github.com/sass/ruby-sass/blob/7a50eae567260a23d3bbf4d5aaf1a76db43dec32/lib/sass/engine.rb#L171",
            proof: .holdsOnlyFoldersNamedByDigest(characters: 40)
        ),
        Definition(
            name: "storybook-static", markers: [".storybook"], tool: "Storybook", isGeneric: false,
            source: "https://github.com/storybookjs/storybook/blob/dc9b30e8fd8a71383ec01b9510f38bee51457e8a/code/core/src/cli/build.ts"
        ),
        Definition(
            name: "dist", markers: viteConfigFiles, tool: "Vite", isGeneric: true,
            source: "https://vite.dev/config/build-options"
        ),
        Definition(
            name: "out", markers: nextConfigFiles, tool: "Next.js", isGeneric: true,
            source: "https://nextjs.org/docs/app/guides/static-exports"
        ),
        Definition(
            name: "coverage", markers: vitestConfigFiles, tool: "Vitest", isGeneric: true,
            source: "https://vitest.dev/config/coverage"
        ),
        Definition(
            name: ".cache", markers: gatsbyConfigFiles, tool: "Gatsby", isGeneric: true,
            source: "https://www.gatsbyjs.com/docs/reference/gatsby-cli/"
        ),
        Definition(
            name: ".cache", markers: eleventyConfigFiles, tool: "Eleventy Fetch", isGeneric: true,
            source: "https://github.com/11ty/eleventy-fetch/blob/b8e94a79cf3a950dd89d35a85e3e9586ed4fefe5/eleventy-fetch.js#L8-L11"
        ),
        Definition(
            name: "public", markers: gatsbyConfigFiles, tool: "Gatsby", isGeneric: true,
            source: "https://www.gatsbyjs.com/docs/reference/gatsby-cli/"
        ),
        Definition(
            name: "_site", markers: eleventyConfigFiles, tool: "Eleventy", isGeneric: true,
            source: "https://github.com/11ty/eleventy/blob/c0bb3f4219e00629f4f58a771c1783c898b9bdab/src/Util/ProjectDirectories.js#L10-L15"
        ),
        // `_site` is a generic name, and Jekyll keeps in it whatever its `keep_files` setting names.
        Definition(
            name: "_site", markers: jekyllConfigFiles, tool: "Jekyll", isGeneric: true,
            source: "https://github.com/jekyll/jekyll/blob/541d8b2ee75c8907de4744d4b87a7a6f1f997cae/lib/jekyll/configuration.rb#L9-L12"
        ),
        Definition(
            name: ".jekyll-cache", markers: jekyllConfigFiles, tool: "Jekyll", isGeneric: false,
            source: "https://github.com/jekyll/jekyll/blob/541d8b2ee75c8907de4744d4b87a7a6f1f997cae/lib/jekyll/commands/clean.rb#L20-L31"
        ),
        // `_freeze` holds results a project keeps in version control, so it is never listed.
        Definition(
            name: ".quarto", markers: quartoProjectFiles, tool: "Quarto", isGeneric: false,
            source: "https://github.com/quarto-dev/quarto-cli/blob/a57cc76458d91a0577c162a474929119e6b663ba/src/project/project-scratch.ts#L12-L24"
        ),
        Definition(
            name: "_site", markers: quartoProjectFiles, tool: "Quarto", isGeneric: true,
            source: "https://github.com/quarto-dev/quarto-cli/blob/a57cc76458d91a0577c162a474929119e6b663ba/src/project/types/website/website.ts#L112"
        ),
        Definition(
            name: "_book", markers: quartoProjectFiles, tool: "Quarto", isGeneric: true,
            source: "https://github.com/quarto-dev/quarto-cli/blob/a57cc76458d91a0577c162a474929119e6b663ba/src/project/types/book/book.ts#L115"
        ),
        Definition(
            name: "_site", markers: ["site.hs"], tool: "Hakyll", isGeneric: true,
            source: "https://github.com/jaspervdj/hakyll/blob/092b6a497326ba7b80d17249b6bbd41ca9bf5e19/lib/Hakyll/Core/Configuration.hs#L109-L111"
        ),
        Definition(
            name: "_cache", markers: ["site.hs"], tool: "Hakyll", isGeneric: true,
            source: "https://github.com/jaspervdj/hakyll/blob/092b6a497326ba7b80d17249b6bbd41ca9bf5e19/lib/Hakyll/Core/Configuration.hs#L109-L111"
        ),
        Definition(
            name: ".dart_tool", markers: ["pubspec.yaml"], tool: "Dart & Flutter", isGeneric: false,
            source: "https://dart.dev/tools/pub/package-layout"
        ),
        // `.terraform` keeps the selected workspace and the last backend configuration beside the cached
        // providers, and `terraform init` brings back only the providers.
        Definition(
            name: ".terraform", markers: ["*.tf"], tool: "Terraform", isGeneric: false, isEnvironment: true,
            source: "https://developer.hashicorp.com/terraform/cli/init"
        ),
        // Android Studio keeps the JDK a project's Gradle runs on in `.gradle/config.properties` (`java.home`).
        Definition(
            name: ".gradle", markers: gradleFiles, tool: "Gradle", isGeneric: false,
            source: "https://developer.android.com/build/jdks",
            proof: .holds("config.properties"), heldBack: .keepsItsSetup
        ),
        Definition(
            name: ".gradle", markers: gradleFiles, tool: "Gradle", isGeneric: false,
            source: "https://docs.gradle.org/current/userguide/directory_layout.html"
        ),
        Definition(
            name: "target", markers: ["Cargo.toml"], tool: "Cargo", isGeneric: true,
            source: "https://doc.rust-lang.org/cargo/reference/build-cache.html"
        ),
        // xwin's downloads and, by default, the Windows SDK and CRT it unpacks for the build, which only `xwin splat`
        // with the person's own options puts back.
        Definition(
            name: ".xwin-cache", markers: ["Cargo.toml"], tool: "xwin", isGeneric: false, isEnvironment: true,
            source: "https://github.com/Jake-Shadle/xwin/blob/723d758d484f505c214e1b8c298fe34b19ba9e92/README.md#L42"
        ),
        Definition(
            name: "target", markers: ["pom.xml"], tool: "Maven", isGeneric: true,
            source: "https://maven.apache.org/guides/introduction/introduction-to-the-standard-directory-layout.html"
        ),
        Definition(
            name: "target", markers: ["build.sbt"], tool: "sbt", isGeneric: true,
            source: "https://www.scala-sbt.org/1.x/docs/Directories.html"
        ),
        Definition(
            name: "project/target", markers: ["build.sbt"], tool: "sbt", isGeneric: true,
            source: "https://www.scala-sbt.org/1.x/docs/Directories.html"
        ),
        // `.bloop` also keeps `bloop.settings.json`, the workspace settings written there.
        Definition(
            name: ".bloop", markers: ["build.sbt", "build.sc", "build.mill", "pom.xml"] + gradleFiles, tool: "Bloop",
            isGeneric: false,
            source: "https://github.com/scalacenter/bloop/blob/7d07f8224a2c5519c85e37edfef0ce4f42d4d4e6/docs/build-tools/sbt.md#L32-L37",
            heldBack: .keepsItsSetup
        ),
        Definition(
            name: "out", markers: ["build.mill", "build.mill.yaml", "build.sc"], tool: "Mill", isGeneric: true,
            source: "https://github.com/com-lihaoyi/mill/blob/454a2141b7f6baadaaa0dc3e85580221df675220/example/fundamentals/out-dir/1-out-files/build.mill#L1-L35"
        ),
        Definition(
            name: ".cpcache", markers: ["deps.edn"], tool: "Clojure CLI", isGeneric: false,
            source: "https://github.com/clojure/clojure-site/blob/15d0adc7ccd1dc8aa1c622dc824bef76507c276a/content/reference/clojure_cli.adoc#L490-L504"
        ),
        Definition(
            name: "build", markers: gradleFiles, tool: "Gradle", isGeneric: true,
            source: "https://docs.gradle.org/current/userguide/directory_layout.html"
        ),
        Definition(
            name: "build", markers: ["pubspec.yaml"], tool: "Dart & Flutter", isGeneric: true,
            source: "https://docs.flutter.dev/reference/flutter-cli"
        ),
        Definition(
            name: "ios/Flutter/ephemeral", markers: ["pubspec.yaml"], tool: "Flutter", isGeneric: false,
            source: "https://github.com/flutter/flutter/blob/3d9c69bf9efd3b4ac086629657003b47a0fde2f0/packages/flutter_tools/lib/src/xcode_project.dart#L162-L170"
        ),
        Definition(
            name: "macos/Flutter/ephemeral", markers: ["pubspec.yaml"], tool: "Flutter", isGeneric: false,
            source: "https://github.com/flutter/flutter/blob/3d9c69bf9efd3b4ac086629657003b47a0fde2f0/packages/flutter_tools/lib/src/xcode_project.dart#L162-L170"
        ),
        Definition(
            name: "linux/flutter/ephemeral", markers: ["pubspec.yaml"], tool: "Flutter", isGeneric: false,
            source: "https://github.com/flutter/flutter/blob/3d9c69bf9efd3b4ac086629657003b47a0fde2f0/packages/flutter_tools/lib/src/cmake_project.dart#L114-L121"
        ),
        Definition(
            name: "windows/flutter/ephemeral", markers: ["pubspec.yaml"], tool: "Flutter", isGeneric: false,
            source: "https://github.com/flutter/flutter/blob/3d9c69bf9efd3b4ac086629657003b47a0fde2f0/packages/flutter_tools/lib/src/cmake_project.dart#L80-L87"
        ),
        // A module's host apps, which Flutter writes again from its templates; editable ones are `ios` and `android`.
        Definition(
            name: ".ios", markers: ["pubspec.yaml"], tool: "Flutter", isGeneric: false,
            source: "https://github.com/flutter/flutter/blob/3d9c69bf9efd3b4ac086629657003b47a0fde2f0/packages/flutter_tools/lib/src/xcode_project.dart#L1092-L1125"
        ),
        Definition(
            name: ".android", markers: ["pubspec.yaml"], tool: "Flutter", isGeneric: false,
            source: "https://github.com/flutter/flutter/blob/3d9c69bf9efd3b4ac086629657003b47a0fde2f0/packages/flutter_tools/lib/src/project.dart#L1109-L1156"
        ),
        Definition(
            name: ".venv", markers: pythonProjectFiles, tool: "Python", isGeneric: false, isEnvironment: true,
            source: "https://docs.python.org/3/library/venv.html"
        ),
        Definition(
            name: "venv", markers: pythonProjectFiles, tool: "Python", isGeneric: false, isEnvironment: true,
            source: "https://docs.python.org/3/library/venv.html"
        ),
        // PDM installs a project's packages here, and the folder alone switches PDM to this mode.
        Definition(
            name: "__pypackages__", markers: pythonProjectFiles, tool: "PDM", isGeneric: false, isEnvironment: true,
            source: "https://github.com/pdm-project/pdm/blob/b5b69f414480b6974b8ab994b69b57bab91c0358/docs/usage/pep582.md#L7-L11"
        ),
        Definition(
            name: "env", markers: pythonProjectFiles, tool: "Python", isGeneric: true, isEnvironment: true,
            source: "https://docs.python.org/3/library/venv.html", proof: .venv
        ),
        // uv and virtualenv tag every environment they make as a cache, whatever it is called.
        Definition(
            name: "*", markers: [], tool: "Python", isGeneric: false, isEnvironment: true,
            source: "https://peps.python.org/pep-0405/", proof: .holdsAtOrOneLevelDown("pyvenv.cfg"),
            isFoundOnlyByItsTag: true
        ),
        // And any folder holding `pyvenv.cfg` is one, whatever it is called and wherever it is.
        Definition(
            name: "*", markers: [], tool: "Python", isGeneric: false, isEnvironment: true,
            source: "https://peps.python.org/pep-0405/", proof: .venv
        ),
        // A conda environment made in a folder (`conda create -p ./env`) keeps its history in `conda-meta`.
        Definition(
            name: "*", markers: [], tool: "conda", isGeneric: false, isEnvironment: true,
            source: "https://github.com/conda/conda/blob/7a36b1bb51517df7afad108e05bfc70e0a5e1a19/conda/history.py#L93-L94",
            proof: .conda
        ),
        Definition(
            name: "__pycache__", markers: [], tool: "Python", isGeneric: false,
            source: "https://docs.python.org/3/tutorial/modules.html", proof: .holdsOnlyFilesEnding(".pyc")
        ),
        Definition(
            name: ".pytest_cache", markers: pytestFiles, tool: "pytest", isGeneric: false,
            source: "https://docs.pytest.org/en/stable/how-to/cache.html"
        ),
        Definition(
            name: ".mypy_cache", markers: ["mypy.ini", ".mypy.ini", "pyproject.toml", "setup.cfg"], tool: "mypy",
            isGeneric: false, source: "https://mypy.readthedocs.io/en/stable/command_line.html"
        ),
        Definition(
            name: ".ruff_cache", markers: ["pyproject.toml", "ruff.toml", ".ruff.toml"], tool: "Ruff", isGeneric: false,
            source: "https://docs.astral.sh/ruff/settings/"
        ),
        Definition(
            name: ".pyre", markers: [".pyre_configuration", "pyproject.toml"], tool: "Pyre", isGeneric: false,
            source: "https://github.com/facebook/pyre-check/blob/d5614e0a75f539443225fce3c3c55a77cfbfb72c/client/find_directories.py#L27-L32"
        ),
        Definition(
            name: ".pytype", markers: ["setup.cfg"] + pythonProjectFiles, tool: "pytype", isGeneric: false,
            source: "https://github.com/google/pytype/blob/f411a8b445c19500a737ba1671f071e001072618/pytype/tools/analyze_project/config.py#L65-L66"
        ),
        Definition(
            name: "htmlcov", markers: [".coveragerc", "pyproject.toml", "setup.cfg", "tox.ini"], tool: "Coverage.py",
            isGeneric: false, source: "https://coverage.readthedocs.io/en/latest/config.html"
        ),
        Definition(
            name: ".tox", markers: ["tox.ini", "tox.toml", "pyproject.toml", "setup.cfg"], tool: "tox",
            isGeneric: false, isEnvironment: true, source: "https://tox.wiki/en/latest/reference/config.html"
        ),
        Definition(
            name: ".nox", markers: ["noxfile.py"], tool: "Nox", isGeneric: false, isEnvironment: true,
            source: "https://nox.thea.codes/en/stable/usage.html"
        ),
        // Pixi makes these again from `pixi.lock` and never lets them be edited by hand; `.pixi` also holds the
        // project's own `config.toml`.
        Definition(
            name: ".pixi/envs", markers: ["pixi.toml", "pyproject.toml"], tool: "Pixi", isGeneric: false,
            source: "https://github.com/prefix-dev/pixi/blob/98535e0857e25ddc89457ef4779be2a961d8c2df/docs/workspace/environment.md#L70-L141"
        ),
        Definition(
            name: ".pants.d", markers: ["pants.toml"], tool: "Pants", isGeneric: false, source: "https://github.com/pantsbuild/pants/blob/5ec37d43741c80b9e7e999a51ef12cc3e6f3a6c8/docs/docs/using-pants/troubleshooting-common-issues.mdx#L153-L167"
        ),
        Definition(
            name: "dist", markers: ["pants.toml"], tool: "Pants", isGeneric: true, source: "https://github.com/pantsbuild/pants/blob/5ec37d43741c80b9e7e999a51ef12cc3e6f3a6c8/docs/docs/using-pants/troubleshooting-common-issues.mdx#L153-L167"
        ),
        Definition(
            name: "dist", markers: ["pyproject.toml"], tool: "Python", isGeneric: true,
            source: "https://packaging.python.org/en/latest/tutorials/packaging-projects/"
        ),
        // GoReleaser lists what it built in `artifacts.json`, which tells its `dist` from another tool's.
        Definition(
            name: "dist",
            markers: [
                ".goreleaser.yaml", ".goreleaser.yml", "goreleaser.yaml", "goreleaser.yml", ".config/goreleaser.yaml",
                ".config/goreleaser.yml",
            ],
            tool: "GoReleaser", isGeneric: true,
            source: "https://github.com/goreleaser/goreleaser/blob/2d96a9c89438b9655b82562b95d986f40caee54c/www/content/customization/general/dist.md#L7-L13",
            proof: .holds("artifacts.json")
        ),
        Definition(
            name: "Library", markers: [unityProjectFile], tool: "Unity", isGeneric: true,
            source: "https://docs.unity.com/en-us/unity-version-control/ignore-files"
        ),
        Definition(
            name: "Temp", markers: [unityProjectFile], tool: "Unity", isGeneric: true,
            source: "https://docs.unity.com/en-us/unity-version-control/ignore-files"
        ),
        Definition(
            name: "Logs", markers: [unityProjectFile], tool: "Unity", isGeneric: true,
            source: "https://docs.unity.com/en-us/unity-version-control/ignore-files"
        ),
        Definition(
            name: "obj", markers: [unityProjectFile], tool: "Unity", isGeneric: true,
            source: "https://docs.unity.com/en-us/unity-version-control/ignore-files"
        ),
        Definition(
            name: "Binaries", markers: ["*.uproject"], tool: "Unreal Engine", isGeneric: true,
            source: "https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-engine-directory-structure"
        ),
        Definition(
            name: "Intermediate", markers: ["*.uproject"], tool: "Unreal Engine", isGeneric: true,
            source: "https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-engine-directory-structure"
        ),
        Definition(
            name: "DerivedDataCache", markers: ["*.uproject"], tool: "Unreal Engine", isGeneric: false,
            source: "https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-engine-directory-structure"
        ),
        // `.godot` itself also holds the export passwords and keys (`export_credentials.cfg`), kept nowhere else.
        Definition(
            name: ".godot/imported", markers: ["project.godot"], tool: "Godot", isGeneric: false,
            source: "https://docs.godotengine.org/en/stable/tutorials/assets_pipeline/import_process.html"
        ),
        Definition(
            name: ".godot/shader_cache", markers: ["project.godot"], tool: "Godot", isGeneric: false,
            source: "https://github.com/godotengine/godot/blob/232e6b14abf6e590b41d60f11704e42de22bff72/main/main.cpp#L2113-L2116"
        ),
        Definition(
            name: ".import", markers: ["project.godot"], tool: "Godot", isGeneric: false,
            source: "https://docs.godotengine.org/en/3.6/tutorials/best_practices/version_control_systems.html"
        ),
        Definition(
            name: ".liquid", markers: ["*.hs", "*.lhs"], tool: "LiquidHaskell", isGeneric: false,
            source: "https://github.com/ucsd-progsys/liquid-fixpoint/blob/684d0829c19fbee83b892c9f5e20c2598897297c/src/Language/Fixpoint/Utils/Files.hs#L146-L158"
        ),
        // Elm 0.18 keeps the project's packages there, and the exact versions it solved, which nothing else holds.
        Definition(
            name: "elm-stuff", markers: ["elm-package.json"], tool: "Elm", isGeneric: false, isEnvironment: true,
            source: "https://github.com/elm-lang/elm-package/blob/2076638d812d9dea641e6e695951495f523bb98f/src/Elm/Package/Paths.hs#L8-L45"
        ),
        Definition(
            name: "elm-stuff", markers: ["elm.json"], tool: "Elm", isGeneric: false,
            source: "https://github.com/elm/compiler/blob/1c278bf5ecf4136f122ce1cba436783c7f561dac/builder/src/Reporting/Exit.hs#L1994-L2001"
        ),
        Definition(
            name: ".pulp-cache", markers: ["bower.json", "psc-package.json"], tool: "Pulp", isGeneric: false,
            source: "https://github.com/purescript-contrib/pulp/blob/78f7aa6ae76337ea6f8362cac03fb1c8ee1858cd/src/Pulp/Project.purs#L57-L62"
        ),
        Definition(
            name: ".psc-package", markers: ["psc-package.json"], tool: "psc-package", isGeneric: false,
            source: "https://github.com/purescript/psc-package/blob/2817cfd7bbc29de790d2ab7bee582cd6167c16b5/docs/faq.md#L11-L20"
        ),
        Definition(
            name: ".spago", markers: ["spago.yaml", "spago.dhall"], tool: "Spago", isGeneric: false,
            source: "https://github.com/purescript/spago/blob/b9ea21cb1416acb724977cba08f1e9325fae358d/README.md#L1589-L1593"
        ),
        // Not beside `bower.json` alone, which projects that never compile PureScript carry too.
        Definition(
            name: "output", markers: ["spago.yaml", "spago.dhall", "psc-package.json"], tool: "PureScript",
            isGeneric: true,
            source: "https://github.com/purescript/purescript/blob/cb3c4965c8468d26c9b14cf0319db6dbd06ee4ff/app/Command/Compile.hs#L81-L85"
        ),
        Definition(
            name: "bower_components", markers: ["bower.json"], tool: "Bower", isGeneric: false,
            source: "https://github.com/bower/bower/blob/4e0c3c1181c21624c5b3ab5bdf5d3becdb172b5a/packages/bower-config/lib/util/defaults.js#L23-L25"
        ),
        // aider runs in any repository, so its tags cache is known by the database diskcache keeps in it.
        Definition(
            name: ".aider.tags.cache.v*", markers: [], tool: "aider", isGeneric: false,
            source: "https://github.com/Aider-AI/aider/blob/5dc9490bb35f9729ef2c95d00a19ccd30c26339c/aider/repomap.py#L33-L43",
            proof: .holds("cache.db")
        ),
        Definition(
            name: ".reco-work", markers: ["main.go"], tool: "reco", isGeneric: false,
            source: "https://github.com/ReconfigureIO/reco/blob/1aaa5f0874528e5da8ce549071aad6e03e1cc3bb/helper.go#L117-L143"
        ),
        // Only what `atspkg clean` removes: never `cbits` or `gen` beside them, where people keep their own C.
        Definition(
            name: ".atspkg", markers: ["atspkg.dhall"], tool: "atspkg", isGeneric: false,
            source: "https://github.com/vmchale/atspkg/blob/26cdd1ed1130a31e4bb4985fc54e50240228f7df/ats-pkg/src/Language/ATS/Package/Build.hs#L69-L76"
        ),
        Definition(
            name: "ats-deps", markers: ["atspkg.dhall"], tool: "atspkg", isGeneric: false,
            source: "https://github.com/vmchale/atspkg/blob/26cdd1ed1130a31e4bb4985fc54e50240228f7df/ats-pkg/src/Language/ATS/Package/Build.hs#L69-L76"
        ),
        // Meson's own test for its build folder, whatever its name. The folder also keeps the options it was set up
        // with, which Meson's `--wipe` carries over and nothing else in the project holds.
        Definition(
            name: "*", markers: ["meson.build"], tool: "Meson", isGeneric: false,
            source: "https://github.com/mesonbuild/meson/blob/d73f48d3b421a25112cc23e5ab629dc68f3d3791/mesonbuild/mcompile.py#L30-L35",
            proof: .holds("meson-private/coredata.dat"), heldBack: .keepsItsSetup
        ),
        Definition(
            name: "build", markers: ["CMakeLists.txt"], tool: "CMake", isGeneric: true,
            source: "https://cmake.org/cmake/help/latest/manual/cmake.1.html"
        ),
        Definition(
            name: "autom4te.cache", markers: ["configure.ac", "configure.in"], tool: "Autoconf", isGeneric: false,
            source: "https://www.gnu.org/software/autoconf/manual/autoconf-2.72/html_node/Autom4te-Cache.html"
        ),
        Definition(
            name: "cmake-build-*", markers: ["CMakeLists.txt"], tool: "CLion", isGeneric: false,
            source: "https://www.jetbrains.com/help/clion/quick-cmake-tutorial.html"
        ),
        Definition(
            name: "build", markers: ["*.xcodeproj"], tool: "Xcode", isGeneric: true,
            source: "Xcode 27: xcodebuild -showBuildSettings (SYMROOT, the project's build folder)"
        ),
        Definition(
            name: "zig-out", markers: ["build.zig"], tool: "Zig", isGeneric: false,
            source: "https://ziglang.org/learn/build-system/"
        ),
        Definition(
            name: ".zig-cache", markers: ["build.zig"], tool: "Zig", isGeneric: false,
            source: "https://ziglang.org/learn/build-system/"
        ),
        Definition(
            name: "zig-cache", markers: ["build.zig"], tool: "Zig", isGeneric: false,
            source: "https://ziglang.org/download/0.13.0/release-notes.html"
        ),
        Definition(
            name: ".cxx", markers: gradleFiles, tool: "Android Gradle plugin", isGeneric: false,
            source: "https://developer.android.com/ndk/guides/cmake"
        ),
        Definition(
            name: ".stack-work", markers: ["stack.yaml"], tool: "Stack", isGeneric: false,
            source: "https://docs.haskellstack.org/en/stable/topics/stack_work/"
        ),
        Definition(
            name: "dist-newstyle", markers: ["cabal.project", "*.cabal"], tool: "Cabal", isGeneric: false,
            source: "https://cabal.readthedocs.io/en/stable/nix-local-build.html"
        ),
        Definition(
            name: "_build", markers: ["mix.exs"], tool: "Mix", isGeneric: true,
            source: "https://hexdocs.pm/elixir/introduction-to-mix.html"
        ),
        Definition(
            name: "deps", markers: ["mix.exs"], tool: "Mix", isGeneric: true, isEnvironment: true,
            source: "https://mix.hexdocs.pm/Mix.Tasks.Clean.html"
        ),
        Definition(
            name: ".elixir_ls", markers: ["mix.exs"], tool: "ElixirLS", isGeneric: false,
            source: "https://github.com/elixir-lsp/elixir-ls/blob/68df44b681ee0dbef91b8008b0354003a9a451fa/README.md"
        ),
        Definition(
            name: ".elixir-tools", markers: ["mix.exs"], tool: "Next LS", isGeneric: false,
            source: "https://github.com/elixir-tools/next-ls/blob/eb47c98eef92ffe2b369c7c2bf56ce63b837f949/lib/next_ls/runtime/supervisor.ex#L17-L33"
        ),
        Definition(
            name: ".lexical", markers: ["mix.exs"], tool: "Lexical", isGeneric: false,
            source: "https://github.com/lexical-lsp/lexical/blob/477e8b418b27960710109d0014167bb371b0cade/projects/lexical_shared/lib/lexical/project.ex#L31"
        ),
        Definition(
            name: "lib", markers: ["shard.lock"], tool: "Shards", isGeneric: true, isEnvironment: true,
            source: "https://crystal-lang.org/reference/latest/man/shards/index.html"
        ),
        Definition(
            name: "vendor", markers: ["composer.json"], tool: "Composer", isGeneric: true, isEnvironment: true,
            source: "https://getcomposer.org/doc/01-basic-usage.md"
        ),
        Definition(
            name: "tmp/cache", markers: ["config/application.rb"], tool: "Rails", isGeneric: false,
            source: "https://guides.rubyonrails.org/command_line.html"
        ),
        Definition(
            name: ".lake/build", markers: ["lakefile.lean", "lakefile.toml"], tool: "Lake", isGeneric: false,
            source: "https://github.com/leanprover/lean4/blob/97fe6dd85ffeed2451c4a5cd759c0520f4b5cfe5/src/lake/README.md#L110-L117"
        ),
        Definition(
            name: ".terragrunt-cache", markers: ["terragrunt.hcl"], tool: "Terragrunt", isGeneric: false,
            source: "https://docs.terragrunt.com/features/units/terragrunt-cache/"
        ),
        // `.aws-sam` also keeps the pipeline `sam pipeline bootstrap` set up, so only build output is offered.
        Definition(
            name: ".aws-sam/build", markers: samProjectFiles, tool: "AWS SAM", isGeneric: false,
            source: "https://github.com/aws/aws-sam-cli/blob/b73a020cc555abaf6c2cbd3b902b9c91558a3ad9/samcli/commands/_utils/constants.py#L8"
        ),
        Definition(
            name: ".aws-sam/cache", markers: samProjectFiles, tool: "AWS SAM", isGeneric: false,
            source: "https://github.com/aws/aws-sam-cli/blob/b73a020cc555abaf6c2cbd3b902b9c91558a3ad9/samcli/commands/_utils/constants.py#L10"
        ),
        Definition(
            name: ".aws-sam/deps", markers: samProjectFiles, tool: "AWS SAM", isGeneric: false,
            source: "https://github.com/aws/aws-sam-cli/blob/b73a020cc555abaf6c2cbd3b902b9c91558a3ad9/samcli/lib/build/build_graph.py#L32"
        ),
        Definition(
            name: ".aws-sam/auto-dependency-layer", markers: samProjectFiles, tool: "AWS SAM", isGeneric: false,
            source: "https://github.com/aws/aws-sam-cli/blob/b73a020cc555abaf6c2cbd3b902b9c91558a3ad9/samcli/commands/_utils/constants.py#L9"
        ),
        // After the game engines, whose projects carry a .NET project file too.
        Definition(
            name: "bin", markers: dotNetProjectFiles, tool: ".NET", isGeneric: true,
            source: "https://learn.microsoft.com/en-us/dotnet/core/project-sdk/msbuild-props"
        ),
        Definition(
            name: "obj", markers: dotNetProjectFiles, tool: ".NET", isGeneric: true,
            source: "https://learn.microsoft.com/en-us/visualstudio/msbuild/common-msbuild-project-properties"
        ),
    ]

    /// Duplicates uses it to recognize a project folder and leave it alone.
    static func isMarker(_ name: String) -> Bool {
        exactMarkers.contains(name) || markerSuffixes.contains { name.hasSuffix($0) && name.count > $0.count }
    }

    private static let exactMarkers = Set(
        definitions.flatMap(\.markers).filter { !$0.hasPrefix("*") }.compactMap { PathComponents.of($0).first }
    )
    private static let markerSuffixes = Set(
        definitions.flatMap(\.markers).filter { $0.hasPrefix("*") }.map { String($0.dropFirst()) }
    )

    /// Read again right before a move: the artifacts of `chosen` Peel would suggest whose project has changed in the
    /// last 7 days, or can't be read whole anymore. A folder chosen though Peel didn't suggest it stays chosen. `all`
    /// is every artifact the scan found.
    @concurrent
    public static func changedSinceScan(
        _ chosen: [ProjectArtifact], among all: [ProjectArtifact]
    ) async -> [URL: TrashFailure.Reason] {
        let suggested = chosen.filter(\.isRecommended)
        guard !suggested.isEmpty else { return [:] }
        let activities = await lastActivities(of: suggested.map(\.project), passingBy: all.map(\.url))
        let cutoff = Date.now.addingTimeInterval(-recentlyActive)
        var refused: [URL: TrashFailure.Reason] = [:]
        for artifact in suggested {
            let activity = activities[key(of: artifact.project)]
            if activity?.wasReadInTime != true {
                refused[artifact.url] = .changeNotKnown
            } else if activity?.isCertain != true || activity?.date.map({ $0 > cutoff }) == true {
                refused[artifact.url] = .changedSinceScan
            }
        }
        return refused
    }

    /// Each project's name as a list shows it: its folder's name, or, while another of `projects` has a folder of the
    /// same name, as many folders above it as tell them apart, as in `acme/frontend`.
    public static func names(of projects: [URL]) -> [String] {
        let paths = projects.map { PathComponents.of(key(of: $0)) }
        var lengths = Array(repeating: 1, count: paths.count)
        while true {
            let names = paths.indices.map { paths[$0].suffix(lengths[$0]).joined(separator: "/") }
            var grew = false
            for clash in Dictionary(grouping: paths.indices, by: { names[$0] }).values where clash.count > 1 {
                for index in clash where lengths[index] < paths[index].count {
                    lengths[index] += 1
                    grew = true
                }
            }
            if !grew { return names }
        }
    }

    public static let maximumFolders = 40_000
    /// Past this many entries read, a project's last change counts as unknown.
    static let maximumActivitySamples = 10_000

    public struct Scan: Sendable {
        public var artifacts: [ProjectArtifact] = []
        /// True when the scan reached `maximumFolders` and left the deepest folders unread.
        public var wasCutShort = false
        /// The folders that are there and could not be read, or did not answer in time, so what they hold isn't known.
        public var unreadableLocations: [URL] = []
        /// The folders that hold more than a scan reads, which were counted and not read.
        public var crowded: [CrowdedFolder] = []
        public var needsFullDiskAccess = false
        /// The folders not searched, each with the reason: chosen ones in the order they were given, then one gone
        /// by the end of the scan, then one whose disk stopped answering during it, then one inside them that another
        /// app keeps in step.
        public var refusedRoots: [(url: URL, reason: Refusal)] = []
    }

    @concurrent
    public static func scan(roots: [URL], exclusions: Exclusions = .none) async -> Scan {
        await scan(roots: roots, exclusions: exclusions, measure: LeftoverScanner.walk)
    }

    /// `budget` is how long each read may take, as in production unless a test gives more. `listing` and `isLocal`
    /// stand in for the walk's listing and kind of volume in a test.
    @concurrent
    static func scan(
        roots: [URL], exclusions: Exclusions, measure: @escaping LeftoverScanner.Measure,
        within budget: TimeInterval = FileSize.budget,
        jobFolders: [LaunchJobFolder] = launchJobFolders(home: .homeDirectory),
        readOpenFiles: @escaping @Sendable () -> OpenFiles = { OpenFiles() },
        listing: @escaping @Sendable (URL) -> [URL]? = contents(of:),
        isLocal: @escaping @Sendable (URL) -> Bool = isOnALocalVolume(_:)
    ) async -> Scan {
        await withTaskGroup(of: Walked.self) { group in
            var refused: [(url: URL, reason: Refusal)] = []
            var searched: [(root: URL, folder: URL)] = []
            let keepers = SyncedFolders()
            for root in roots {
                // On a thread of its own, since a chosen folder on a disk that stopped answering holds whoever asks.
                let judged = await SlowRead.answer(within: budget) { _ in
                    // Listing a link as a URL answers "Not a directory", so the walk starts from where it leads.
                    refusal(for: root, home: .homeDirectory, keepers: keepers).map(Judgement.refused)
                        ?? .searched(root.isSymbolicLink ? PathPattern.canonical(root) : root)
                }
                switch judged ?? .refused(.unreachable(.didNotAnswer)) {
                case .refused(let reason): refused.append((root, reason))
                case .searched(let folder): searched.append((root, folder))
                }
            }
            let folders = searched.map(\.folder)
            for folder in folders {
                // The highest chosen folder holding this one, so a project is the same whichever walk finds it first.
                let top = folders.filter { PathComponents.isPath(key(of: folder), atOrInside: key(of: $0)) }
                    .min { key(of: $0).count < key(of: $1).count }
                group.addTask {
                    await artifacts(
                        in: folder, within: top, exclusions: exclusions, measure: measure, budget: budget,
                        listing: listing, isLocal: isLocal
                    )
                }
            }
            var found: [ProjectArtifact] = []
            var seen: Set<URL> = []
            var wasCutShort = false
            var unreadable: [URL] = []
            var crowded: [CrowdedFolder] = []
            var keptInStep: [(url: URL, reason: Refusal)] = []
            var stopped: [URL] = []
            for await result in group {
                wasCutShort = wasCutShort || result.wasCutShort
                unreadable += result.unreadable
                crowded += result.crowded
                keptInStep += result.keptInStep.map { ($0.url, .inTheCloud($0.keeper)) }
                stopped += result.stoppedAnswering.filter { !stopped.contains($0) }
                for artifact in result.artifacts where seen.insert(artifact.url).inserted {
                    found.append(artifact)
                }
            }
            // A disk taken away, or gone silent, during the scan: what it held can't be moved, and the walk said
            // nothing of it.
            var gone: [(root: URL, folder: URL, reach: FolderReach)] = []
            for (root, folder) in searched
            where !stopped.contains(where: { PathComponents.isPath(key(of: folder), atOrInside: key(of: $0)) }) {
                let reach = await SlowRead.answer(within: budget) { _ in
                    root.isMissing ? FolderReach.problem(with: root) ?? .gone : nil
                }
                switch reach {
                case nil: stopped.append(folder)
                case let reach??: gone.append((root, folder, reach))
                case .some(nil): break
                }
            }
            let leftOut = gone.map(\.folder) + stopped
            let isLeftOut = { (url: URL) in
                leftOut.contains { PathComponents.isPath(key(of: url), atOrInside: key(of: $0)) }
            }
            let kept = found.filter { !isLeftOut($0.url) }
            let unread = unreadable.filter { !isLeftOut($0) }
            let needsFullDiskAccess = await SlowRead.answer(within: budget) { [listing = FullDiskAccess.listing] _ in
                FullDiskAccess.wouldOpen(anyOf: unread, listing: listing)
            }
            let jobs = await launchJobs(in: jobFolders, within: budget)
            let open = holdingBackWhatProgramsHold(kept, readOpenFiles())
            let tracked = await holdingBackWhatGitTracks(open, within: budget)
            let held = holdingBackWhatLaunchJobsUse(tracked, jobs: jobs)
            return Scan(
                artifacts: holdingBackWhatHasNoLockfile(holdingBackWhatIsShared(held))
                    .sorted { SizeTotal([$0.size]) > SizeTotal([$1.size]) },
                wasCutShort: wasCutShort,
                unreadableLocations: unread.sorted {
                    PathPattern.comparablePath(of: $0) < PathPattern.comparablePath(of: $1)
                },
                crowded: crowded.eachOnce,
                needsFullDiskAccess: needsFullDiskAccess ?? false,
                refusedRoots: refused
                    + gone.map { ($0.root, .unreachable($0.reach)) }
                    + stopped.map { place in
                        (searched.first { $0.folder == place }?.root ?? place, .unreachable(.didNotAnswer))
                    }
                    + keptInStep.sorted { key(of: $0.url) < key(of: $1.url) }
            )
        }
    }

    /// A folder of launchd jobs, with the home `~` and `$HOME` name in a shell its jobs start: the person's own for
    /// agents, which launchd runs in their session, and none for daemons.
    typealias LaunchJobFolder = (url: URL, home: URL?)

    /// The folders of the launchd jobs that may run a project: the person's own agents, and every account's agents
    /// and daemons.
    static func launchJobFolders(home: URL) -> [LaunchJobFolder] {
        [
            (home.appending(path: "Library/LaunchAgents", directoryHint: .isDirectory), home),
            (URL(filePath: "/Library/LaunchAgents", directoryHint: .isDirectory), home),
            (URL(filePath: "/Library/LaunchDaemons", directoryHint: .isDirectory), nil),
        ]
    }

    /// The launchd jobs in `folders`, or nil when reading them took longer than `budget`. A file launchd could not load
    /// as a job is passed over.
    static func launchJobs(in folders: [LaunchJobFolder], within budget: TimeInterval) async -> [LaunchJob]? {
        await SlowRead.answer(within: budget) { _ in
            folders.flatMap { folder in
                BackgroundItems.plists(in: folder.url).compactMap(JobDefinition.init(contentsOf:))
                    .map { LaunchJob($0, home: folder.home) }
            }
        }
    }

    /// What a launchd job names, compared with a project's path as `ShellReferences` compares a path with a shell line.
    struct LaunchJob: Sendable {
        /// Its program, arguments, working folder, and environment values, as launchd hands them over, and the kernel's
        /// name of each that is a path or ends in one after an equals sign.
        let texts: [[UInt8]]
        /// The command string a POSIX shell the job starts reads, where `~` and `$HOME` are `home`.
        let shellCommand: [UInt8]?
        let home: String?
        /// The folder launchd starts the job in, from which a relative path it names is read.
        let workingDirectory: String?
        /// Every text in one, where a project's name is looked for before any of its spellings.
        let joined: [UInt8]

        init(_ job: JobDefinition, home: URL?) {
            let given = [job.program, job.workingDirectory].compactMap(\.self) + job.arguments + job.environment
            let paths = given.flatMap { text in
                ([text] + text.split(separator: "=", maxSplits: 1).dropFirst().map(String.init))
                    .flatMap { $0.split(separator: ":").map(String.init) }
            }
            let kernelNames = paths.filter { $0.hasPrefix("/") }.compactMap { path in
                let name = key(of: PathPattern.canonicalWithoutOpening(URL(filePath: path)))
                return name == path ? nil : name
            }
            texts = (given + kernelNames).map(ShellReferences.comparable)
            shellCommand = UnusualCommand.commandString(job.arguments).map(ShellReferences.comparable)
            self.home = home.map { key(of: $0) }
            workingDirectory = job.workingDirectory.flatMap { folder in
                folder.hasPrefix("/") ? key(of: PathPattern.canonicalWithoutOpening(URL(filePath: folder))) : nil
            }
            joined = Array(texts.joined(separator: [UInt8(ascii: "\n")]))
        }

        /// Whether the job names `project`, or something inside it.
        func names(_ project: Project) -> Bool {
            guard Self.holds(project.name, in: joined) else { return false }
            if texts.contains(where: { text in project.ways.contains { ShellReferences.holdsWhole($0, in: text) } }) {
                return true
            }
            if let home, let shellCommand {
                let atHome = ShellReferences.spellings(of: URL(filePath: project.path), home: URL(filePath: home))
                    .map(ShellReferences.comparable)
                if atHome.contains(where: { ShellReferences.holdsWhole($0, in: shellCommand) }) { return true }
            }
            guard let workingDirectory, PathComponents.isPath(project.path, inside: workingDirectory) else {
                return false
            }
            let relative = String(project.path.dropFirst(workingDirectory == "/" ? 1 : workingDirectory.count + 1))
            let fromThere = ShellReferences.withEscapedSpaces([relative, "./" + relative])
                .map(ShellReferences.comparable)
            return texts.contains { text in fromThere.contains { ShellReferences.holdsWhole($0, in: text) } }
        }

        private static func holds(_ part: [UInt8], in text: [UInt8]) -> Bool {
            text.withUnsafeBytes { haystack in
                part.withUnsafeBytes { needle in
                    guard let start = haystack.baseAddress, let target = needle.baseAddress else { return part.isEmpty }
                    return memmem(start, text.count, target, part.count) != nil
                }
            }
        }

        /// A project's path as `key(of:)` gives it, the ways a job may write it (as it is, under `/private` too where
        /// macOS links it, with its spaces escaped), and its own name up to a space, which each of them holds.
        struct Project {
            let path: String
            let ways: [[UInt8]]
            let name: [UInt8]

            init(_ path: String) {
                self.path = path
                let isUnderALink = ["/var", "/tmp", "/etc"].contains { path == $0 || path.hasPrefix($0 + "/") }
                ways = ([path] + (isUnderALink ? ["/private" + path] : []))
                    .flatMap { ShellReferences.spellings(of: URL(filePath: $0), home: nil) }
                    .map(ShellReferences.comparable)
                name = ShellReferences.comparable(String(URL(filePath: path).lastPathComponent.prefix { $0 != " " }))
            }
        }
    }

    /// Holds back each artifact of a project a launchd job names, which the job may need even while it isn't running,
    /// and, when the jobs couldn't be read in time, each artifact nothing else holds back.
    static func holdingBackWhatLaunchJobsUse(_ artifacts: [ProjectArtifact], jobs: [LaunchJob]?) -> [ProjectArtifact] {
        var named: [String: Bool] = [:]
        return artifacts.map { artifact in
            guard artifact.heldBack == nil else { return artifact }
            var held = artifact
            guard let jobs else {
                held.heldBack = .launchJobsNotReadInTime
                return held
            }
            let project = key(of: artifact.project)
            if named[project] == nil {
                let spelled = LaunchJob.Project(project)
                named[project] = jobs.contains { $0.names(spelled) }
            }
            guard named[project] == true else { return artifact }
            held.heldBack = .usedByALaunchJob
            return held
        }
    }

    /// The files a package manager installs the same packages again from: npm's two, Yarn's, pnpm's, Bun's text and
    /// binary ones, and Deno's (each manager's documentation of its lockfile).
    static let lockfiles = [
        "package-lock.json", "npm-shrinkwrap.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb", "deno.lock",
    ]

    /// Holds back each `node_modules` of a project with no lockfile beside it, or in a workspace's folder above it up
    /// to the folder its walk started from: installing again would bring the newest versions its packages allow.
    static func holdingBackWhatHasNoLockfile(_ artifacts: [ProjectArtifact]) -> [ProjectArtifact] {
        var lockedFolders: [String: Bool] = [:]
        var workspaces: [String: Bool] = [:]
        func holdsALockfile(_ folder: URL, isTheProject: Bool) -> Bool {
            let path = key(of: folder)
            if lockedFolders[path] == nil {
                var info = stat()
                lockedFolders[path] = lockfiles.contains { lstat(path + "/" + $0, &info) == 0 }
            }
            guard lockedFolders[path] == true, !isTheProject else { return lockedFolders[path] == true }
            if workspaces[path] == nil { workspaces[path] = declaresAWorkspace(folder) }
            return workspaces[path] == true
        }
        return artifacts.map { artifact in
            guard artifact.heldBack == nil, artifact.name == "node_modules", artifact.tool == "npm" else {
                return artifact
            }
            let top = artifact.foundBelow.map(key(of:))
            var folder = artifact.project
            while !holdsALockfile(folder, isTheProject: folder == artifact.project) {
                guard let top, PathComponents.isPath(key(of: folder), inside: top) else {
                    var held = artifact
                    held.heldBack = .installedWithoutALockfile
                    return held
                }
                folder = folder.deletingLastPathComponent()
            }
            return artifact
        }
    }

    /// Whether `folder` declares a workspace, the one folder above a project whose lockfile a package manager takes:
    /// `workspaces` in its `package.json`, a `pnpm-workspace.yaml`, or `workspace` in its `deno.json` or `deno.jsonc`.
    static func declaresAWorkspace(_ folder: URL) -> Bool {
        var info = stat()
        guard lstat(folder.appending(path: "pnpm-workspace.yaml").path(percentEncoded: false), &info) != 0 else {
            return true
        }
        return [("package.json", "workspaces"), ("deno.json", "workspace"), ("deno.jsonc", "workspace")].contains {
            guard let data = BoundedRead.data(at: folder.appending(path: $0.0), maximum: 1_000_000),
                  let settings = try? JSONSerialization.jsonObject(with: data, options: .json5Allowed) as? [String: Any]
            else { return false }
            return settings[$0.1].map { !($0 is NSNull) } ?? false
        }
    }

    /// Holds back each artifact a program holds open, listens in, or runs from right now, which the move would refuse,
    /// and each artifact of a project a program runs from or runs a script in, which it may need while it runs.
    static func holdingBackWhatProgramsHold(
        _ artifacts: [ProjectArtifact], _ openFiles: OpenFiles
    ) -> [ProjectArtifact] {
        var runsInProject: [String: Bool] = [:]
        return artifacts.map { artifact in
            guard artifact.heldBack == nil else { return artifact }
            var held = artifact
            if !openFiles.holders(of: artifact.url).isEmpty {
                held.heldBack = .openInAProgram
                return held
            }
            let project = key(of: artifact.project)
            if runsInProject[project] == nil {
                runsInProject[project] = openFiles.runsSomething(inside: artifact.project)
            }
            guard runsInProject[project] == true else { return artifact }
            held.heldBack = .usedByARunningProgram
            return held
        }
    }

    /// Holds back each artifact in `/Users/Shared`, which belongs to every account on the Mac, once nothing found
    /// inside it says more.
    static func holdingBackWhatIsShared(_ artifacts: [ProjectArtifact]) -> [ProjectArtifact] {
        artifacts.map { artifact in
            guard artifact.heldBack == nil, FileAccess.isSharedWithEveryone(artifact.url) else { return artifact }
            var held = artifact
            held.heldBack = .sharedWithEveryone
            return held
        }
    }

    /// Holds back each artifact Git tracks files in, which is part of the project rather than something a build makes
    /// again, and each in a repository whose index can't be read. What the walk saw inside comes first.
    static func holdingBackWhatGitTracks(
        _ artifacts: [ProjectArtifact],
        within budget: TimeInterval = FileSize.budget,
        readingIndex readIndex: @escaping @Sendable (GitIndex.Repository) -> GitIndex? = GitIndex.read
    ) async -> [ProjectArtifact] {
        var result = artifacts
        var indexes: [GitIndex.Repository: GitIndex?] = [:]
        var outOfTime: Set<GitIndex.Repository> = []
        let projects = Dictionary(grouping: result.indices.filter { result[$0].heldBack == nil }) { result[$0].project }
        for (project, positions) in projects {
            guard !Task.isCancelled else { break }
            func hold(_ reason: HoldBack, _ held: [Int]) {
                for position in held { result[position].heldBack = reason }
            }
            let found = await SlowRead.answer(within: budget) { _ in GitIndex.repository(containing: project) }
            guard let found else {
                hold(.gitTrackingNotReadInTime, positions)
                continue
            }
            guard let repository = found else { continue }
            let index: GitIndex?
            if let read = indexes[repository] {
                index = read
            } else {
                let read = await SlowRead.answer(within: budget) { _ in readIndex(repository) }
                if read == nil { outOfTime.insert(repository) }
                index = read ?? nil
                indexes.updateValue(index, forKey: repository)
            }
            guard let index else {
                hold(outOfTime.contains(repository) ? .gitTrackingNotReadInTime : .gitTrackingNotKnown, positions)
                continue
            }
            let folders = positions.map { result[$0].url }
            let tracked = await SlowRead.answer(within: budget) { _ in
                folders.map { index.tracksSomething(atOrInside: $0, of: repository) }
            }
            guard let tracked else {
                hold(.gitTrackingNotReadInTime, positions)
                continue
            }
            hold(.trackedByGit, zip(positions, tracked).filter(\.1).map(\.0))
        }
        return result
    }

    /// Why the walk never enters a folder of a name.
    public enum Skipped: Sendable, Hashable {
        case hidden(String)
        case library
        case filledBy(folder: String, tool: String)
    }

    public enum Refusal: Sendable, Hashable {
        case tooBroad
        /// A folder macOS or every account uses, such as `/Applications`, `/opt`, or `/Users/Shared`.
        case systemFolder
        case inTheCloud(SyncKeeper)
        /// A folder Peel can't reach, and why.
        case unreachable(FolderReach)
        /// An app or another package, or a folder inside one: what is inside belongs to it.
        case inAPackage
        /// A folder the walk never enters (`isSkipped`), or one inside it: apps and tools keep what they install there.
        case neverSearched(Skipped)
        case insideAnotherFolder(URL)
        case holdsAnotherFolder(URL)
    }

    /// Why `root` can't join `listed`: what a folder inside another finds would be searched twice.
    static func overlap(of root: URL, with listed: [URL]) -> Refusal? {
        let path = PathPattern.comparablePath(of: PathPattern.canonical(root))
        for folder in listed {
            let other = PathPattern.comparablePath(of: PathPattern.canonical(folder))
            if PathComponents.isPath(path, atOrInside: other) { return .insideAnotherFolder(folder) }
            if PathComponents.isPath(other, atOrInside: path) { return .holdsAnotherFolder(folder) }
        }
        return nil
    }

    /// The folders in the home folder where people usually keep projects, and the ones apps make projects in, suggested
    /// until one is chosen: each only when it is a real folder there, and the person still confirms it.
    @concurrent
    public static func suggestedRoots(home: URL = .homeDirectory) async -> [URL] {
        (["Developer", "Projects", "Code", "src", "dev", "workspace", "repos"] + projectsOfApps).compactMap { name in
            let url = home.appending(path: name, directoryHint: .isDirectory)
            guard url.isRealFolder, refusal(for: url, home: home) == nil else { return nil }
            return PathPattern.spelledOnDisk(url)
        }
    }

    /// Why each of `roots` cannot join `listed`, in their order. Each is judged within `FileSize.budget`, since a
    /// folder on a network volume that stopped answering would hold the thread, and one that doesn't answer in time
    /// can't be reached.
    @concurrent
    public static func refusals(
        of roots: [URL], besides listed: [URL] = [], home: URL = .homeDirectory
    ) async -> [Refusal?] {
        var taken = listed
        var reasons: [Refusal?] = []
        let keepers = SyncedFolders()
        for root in roots {
            let others = taken
            let answer = await SlowRead.answer(within: FileSize.budget) { _ in
                refusal(for: root, home: home, keepers: keepers) ?? overlap(of: root, with: others)
            }
            let reason = answer ?? .unreachable(.didNotAnswer)
            reasons.append(reason)
            if reason == nil { taken.append(root) }
        }
        return reasons
    }

    /// Why `root` cannot be searched, or nil. Every spelling of the path is checked: `/users/me` and
    /// `/System/Volumes/Data/Users/me` are the same home folder, and a link into a cloud folder is that cloud folder.
    public static func refusal(for root: URL, home: URL = .homeDirectory) -> Refusal? {
        refusal(for: root, home: home, keepers: SyncedFolders())
    }

    /// `keepers` is made by whoever asks, since the sync apps it knows are looked up when it is made.
    static func refusal(for root: URL, home: URL, keepers: SyncedFolders) -> Refusal? {
        // The kernel's name for the folder: links resolved, each name as the disk holds it, as the walk sees names.
        let kernelName = PathPattern.canonical(root).path(percentEncoded: false)
        let spellings = ([PathPattern.comparablePath(of: root), kernelName]
            + Array(ProtectedData.spellings(of: PathPattern.comparablePath(of: root)))).map { $0.lowercased() }
        let homes = ([PathPattern.comparablePath(of: home), PathPattern.canonical(home).path(percentEncoded: false)]
            + Array(ProtectedData.spellings(of: PathPattern.comparablePath(of: home)))).map { spelling in
                var path = spelling.lowercased()
                while path.count > 1, path.hasSuffix("/") { path.removeLast() }
                return path
            }

        for spelling in spellings {
            var path = spelling
            while path.count > 1, path.hasSuffix("/") { path.removeLast() }
            let components = PathComponents.of(path)
            let isInACloudFolder = zip(components, components.dropFirst()).contains { folder, inside in
                folder == "library" && ["mobile documents", "cloudstorage"].contains(inside)
            }
            if isInACloudFolder { return .inTheCloud(.cloud) }
            if homes.contains(path) { return .tooBroad }
            // The data volume's own path reaches the same folders as the path without it.
            let names = components.starts(with: ["system", "volumes", "data"]) ? Array(components.dropFirst(3)) : components
            if names.isEmpty { return .tooBroad }
            if names.count == 1 { return .systemFolder }
            // A home folder and a volume root both have two components, so they are recognized by name.
            if names.count == 2, names[0] == "volumes" { return .tooBroad }
            if names.count == 2, names[0] == "users" { return names[1] == "shared" ? .systemFolder : .tooBroad }
        }

        if let problem = FolderReach.problem(with: root) { return .unreachable(problem) }
        if let keeper = keepers.keeper(of: URL(filePath: kernelName, directoryHint: .isDirectory)) {
            return .inTheCloud(keeper)
        }
        if root.isOrIsInsideAPackage { return .inAPackage }
        // What these apps make there are checkouts of projects, though they sit in a hidden folder.
        let names = PathComponents.of(kernelName)
        let place = projectsOfApps.lazy
            .map { PathComponents.of(PathPattern.canonical(home.appending(path: $0)).path(percentEncoded: false)) }
            .first { names.starts(with: $0) }
        return names.dropFirst(place?.count ?? 0).lazy.compactMap(skipped).first.map(Refusal.neverSearched)
    }

    /// Where the Codex app makes its worktrees, `$CODEX_HOME/worktrees` with `~/.codex` as `CODEX_HOME`
    /// (developers.openai.com/codex/app/worktrees).
    static let codexWorktrees = ".codex/worktrees"
    /// The worktrees and new projects T3 Code makes in its home (its `config.ts` and `docs/user/source-control.md`).
    static let projectsOfT3Code = [".t3/worktrees", ".t3/projects"]
    private static let projectsOfApps = [codexWorktrees] + projectsOfT3Code

    /// Walks `root` for artifacts. Each folder is counted and read on a thread of its own, within `budget`, since a
    /// folder on a network volume that stopped answering would otherwise hold one of the threads every scan
    /// shares, where a Stop cannot reach it. Once the root, or a folder on a volume that isn't local, doesn't answer,
    /// nothing more is asked of that volume. A project is looked for up to `top`, by default `root`. `listing`,
    /// `counting` and `isLocal` stand in for the listing, the count and the kind of volume in a test.
    static func artifacts(
        in root: URL,
        within top: URL? = nil,
        exclusions: Exclusions,
        measure: LeftoverScanner.Measure,
        budget: TimeInterval = FileSize.budget,
        entryLimit: Int = ScanReads.entryLimit,
        listing: @escaping @Sendable (URL) -> [URL]? = contents(of:),
        counting: @escaping @Sendable (URL, Int) -> CrowdedFolder? = crowded(_:limit:),
        isLocal: @escaping @Sendable (URL) -> Bool = isOnALocalVolume(_:)
    ) async -> Walked {
        var pending: [Pending] = []
        var unreadable: [URL] = []
        var crowded: [CrowdedFolder] = []
        var keptInStep: [(url: URL, keeper: SyncKeeper)] = []
        let keepers = SyncedFolders()
        // Each folder with the volume of the folder it was listed in.
        var queue: [(url: URL, volume: Volume?)] = [(root, nil)]
        // An index, since `removeFirst` would make the walk quadratic.
        var next = 0
        var visited = 0
        var projectFolders: [String: Bool] = [:]
        var localities: [dev_t: Bool] = [:]
        // The first folder read on each volume, which stands for the volume once it stops answering.
        var firstRead: [dev_t: URL] = [:]
        var silent: Set<dev_t> = []
        var stoppedAnswering: [URL] = []

        while next < queue.count, visited < maximumFolders, !Task.isCancelled {
            let (folder, volume) = queue[next]
            next += 1
            // The folders already walked are let go now and then, so a long walk does not keep them all.
            if next >= 4_096 {
                queue.removeFirst(next)
                next = 0
            }
            if let volume, silent.contains(volume.device) { continue }
            visited += 1
            let known = localities
            let answer = await SlowRead.answer(within: budget) { _ in
                read(folder, entryLimit: entryLimit, exclusions: exclusions, keepers: keepers, listing: listing,
                     counting: counting) { known[$0] ?? isLocal(folder) }
            }
            let look: Look
            let here: Volume?
            switch answer {
            case .tooFull(let tooFull)?:
                crowded.append(tooFull)
                continue
            case .looked(let found, let read)?:
                look = found
                here = read
            case .gone?:
                continue
            case .unreadable?:
                unreadable.append(folder)
                continue
            // No answer in time: a folder on this Mac is left unread, while the root, or a folder on a volume on
            // another computer, says that volume stopped answering.
            case nil:
                if let volume, volume.isLocal {
                    unreadable.append(folder)
                } else {
                    if let volume { silent.insert(volume.device) }
                    stoppedAnswering.append(volume.flatMap { firstRead[$0.device] } ?? folder)
                }
                continue
            }
            if let here {
                localities[here.device] = here.isLocal
                firstRead[here.device] = firstRead[here.device] ?? folder
            }
            ScanCount.current?.add(look.entries)
            if let keeper = look.keptInStepBy {
                keptInStep.append((folder, keeper))
            }
            // A folder that is an artifact itself is read as any other and goes no further.
            if let itself = look.itself, key(of: folder) != key(of: root), !exclusions.holds(folder) {
                let above = folder.deletingLastPathComponent()
                let url = above.appending(path: itself.name)
                let project = await project(
                    above: above, within: top ?? root, listing: listing, budget: budget, known: &projectFolders
                )
                pending.append(Pending(
                    url: url, project: project, found: itself, contents: await measure(url), device: here?.device
                ))
                continue
            }

            for artifact in look.found {
                let url = folder.appending(path: artifact.name)
                let project = artifact.isBesideItsToolsFile
                    ? folder
                    : await project(
                        above: folder, within: top ?? root, listing: listing, budget: budget, known: &projectFolders
                    )
                pending.append(Pending(
                    url: url, project: project, found: artifact, contents: await measure(url), device: here?.device
                ))
            }

            queue += look.folders.map { ($0, here) }
        }
        let answered = pending.filter { $0.device.map { !silent.contains($0) } ?? true }
        return Walked(
            artifacts: await withLastActivity(answered, below: root.deletingLastPathComponent(), within: budget),
            wasCutShort: next < queue.count,
            unreadable: unreadable,
            crowded: crowded,
            keptInStep: keptInStep,
            stoppedAnswering: stoppedAnswering
        )
    }

    /// What one walk found and what it couldn't look at.
    struct Walked: Sendable {
        let artifacts: [ProjectArtifact]
        let wasCutShort: Bool
        let unreadable: [URL]
        let crowded: [CrowdedFolder]
        let keptInStep: [(url: URL, keeper: SyncKeeper)]
        /// Where the walk first read each volume that then stopped answering, or the root that never answered.
        let stoppedAnswering: [URL]
    }

    private struct Pending: Sendable {
        let url: URL
        let project: URL
        let found: Found
        let contents: FolderContents?
        let device: dev_t?
    }

    /// The volume a folder is on, as the walk read it.
    private struct Volume: Sendable {
        let device: dev_t
        let isLocal: Bool
    }

    /// Whether `url` is on a volume stored on this Mac, as Foundation tells it. One it can't tell counts as local, so
    /// only a volume known to be on another computer is passed over once it stops answering.
    static func isOnALocalVolume(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.volumeIsLocalKey]))?.volumeIsLocal ?? true
    }

    /// Builds write into artifacts while nobody works on a project, so its last change passes by every one inside.
    private static func withLastActivity(
        _ pending: [Pending], below folder: URL, within budget: TimeInterval
    ) async -> [ProjectArtifact] {
        let activities = await lastActivities(of: pending.map(\.project), passingBy: pending.map(\.url), within: budget)
        return pending.map { artifact in
            let activity = activities[key(of: artifact.project)] ?? Activity(date: nil, isCertain: false)
            let heldBack = HoldBack.seen(in: artifact.contents)
            return ProjectArtifact(
                url: artifact.url,
                project: artifact.project,
                name: artifact.found.name,
                tool: artifact.found.definition?.tool,
                size: artifact.contents.flatMap { $0.couldNotBeRead ? nil : $0.size },
                lastActivity: activity.date,
                lastActivityIsCertain: activity.isCertain,
                lastActivityWasReadInTime: activity.wasReadInTime,
                hasGenericName: artifact.found.definition?.isGeneric ?? false,
                isEnvironment: artifact.found.definition?.isEnvironment ?? false,
                heldBack: artifact.found.stays
                    ?? (heldBack == .holdsRepository && artifact.found.remakesItsClones ? nil : heldBack)
                    ?? artifact.found.definition?.heldBack
                    ?? (artifact.found.definition == nil ? .markedOnlyByACacheTag : nil),
                foundBelow: folder
            )
        }
    }

    struct Activity: Sendable {
        let date: Date?
        let isCertain: Bool
        var wasReadInTime = true
    }

    /// Each project's last change, keyed by `key(of:)`, passing by every one of `artifacts` inside it, those of the
    /// projects inside it included. `read` stands in for the read in a test.
    static func lastActivities(
        of projects: [URL],
        passingBy artifacts: [URL],
        within budget: TimeInterval = FileSize.budget,
        reading read: @escaping @Sendable (URL, Set<String>, @escaping @Sendable () -> Bool)
            -> (date: Date?, isCertain: Bool) = { lastActivity(in: $0, ignoring: $1, isGivenUp: $2) }
    ) async -> [String: Activity] {
        let projects = Dictionary(projects.map { (key(of: $0), $0) }, uniquingKeysWith: { first, _ in first })
        var inside: [String: Set<String>] = [:]
        for artifact in artifacts {
            let path = key(of: artifact)
            var above = artifact.deletingLastPathComponent()
            while true {
                let folder = key(of: above)
                if projects[folder] != nil {
                    inside[folder, default: []].insert(String(path.dropFirst(folder.count + 1)))
                }
                guard folder != "/" else { break }
                above = above.deletingLastPathComponent()
            }
        }
        var activities: [String: Activity] = [:]
        for (project, folder) in projects {
            guard !Task.isCancelled else { break }
            let ignoring = inside[project] ?? []
            let answer = await SlowRead.answer(within: budget) { isGivenUp in read(folder, ignoring, isGivenUp) }
            activities[project] = Activity(
                date: answer?.date, isCertain: answer?.isCertain ?? false, wasReadInTime: answer != nil
            )
        }
        return activities
    }

    /// The nearest folder from `folder` up to `root` holding a repository or a tool's project file, else `folder`.
    private static func project(
        above folder: URL,
        within root: URL,
        listing: @escaping @Sendable (URL) -> [URL]?,
        budget: TimeInterval,
        known: inout [String: Bool]
    ) async -> URL {
        let top = key(of: root)
        var candidate = folder
        while true {
            let path = key(of: candidate)
            guard path == top || PathComponents.isPath(path, atOrInside: top) else { return folder }
            let isProject: Bool
            if let answer = known[path] {
                isProject = answer
            } else {
                let place = candidate
                isProject = await SlowRead.answer(within: budget) { _ in
                    listing(place).map { holdsAProject(names: Set($0.map(\.lastPathComponent)), in: place) } ?? false
                } ?? false
                known[path] = isProject
            }
            if isProject { return candidate }
            guard path != top else { return folder }
            candidate = candidate.deletingLastPathComponent()
        }
    }

    static func holdsAProject(names: Set<String>, in folder: URL) -> Bool {
        !names.isDisjoint(with: FileSize.repositoryMarkers)
            || definitions.contains { !$0.markers.isEmpty && $0.hasMarker(besides: names, in: folder) }
    }

    /// What one folder holds and which of its entries are artifacts.
    private struct Look: Sendable {
        /// How many entries the folder holds.
        let entries: Int
        var found: [Found]
        /// The folders in it the walk goes on into.
        var folders: [URL] = []
        var keptInStepBy: SyncKeeper?
        /// The folder itself, when it is of a kind known whatever its name or tagged as a cache.
        var itself: Found?
    }

    /// What the walk's read of one folder gave: what it holds and the volume it is on, that it holds more than the
    /// walk reads, that it went away, which leaves nothing to read, or that it is there and could not be read.
    private enum Read: Sendable {
        case looked(Look, Volume?)
        case tooFull(CrowdedFolder)
        case gone
        case unreadable
    }

    /// A chosen folder judged before its walk: why it isn't searched, or the folder the walk starts from.
    private enum Judgement: Sendable {
        case refused(Refusal)
        case searched(URL)
    }

    /// Reads one folder for the walk, on the walk's reading thread. `isLocal` tells the kind of a volume by its device.
    private static func read(
        _ folder: URL, entryLimit: Int, exclusions: Exclusions, keepers: SyncedFolders, listing: (URL) -> [URL]?,
        counting: (URL, Int) -> CrowdedFolder?, isLocal: (dev_t) -> Bool
    ) -> Read {
        if let tooFull = counting(folder, entryLimit) { return .tooFull(tooFull) }
        guard var look = look(in: folder, exclusions: exclusions, keepers: keepers, listing: listing) else {
            return folder.isMissing ? .gone : .unreadable
        }
        look.itself?.stays = ParentAccess(folder.deletingLastPathComponent()).whyItStays(folder)
        if !look.found.isEmpty {
            let access = ParentAccess(folder)
            for index in look.found.indices {
                look.found[index].stays = access.whyItStays(folder.appending(path: look.found[index].name))
            }
        }
        var info = stat()
        guard lstat(folder.path(percentEncoded: false), &info) == 0 else { return .looked(look, nil) }
        return .looked(look, Volume(device: info.st_dev, isLocal: isLocal(info.st_dev)))
    }

    private struct Found: Sendable {
        let name: String
        let definition: Definition?
        let isTaggedAsACache: Bool
        var isBesideItsToolsFile = false
        var stays: HoldBack?

        var remakesItsClones: Bool { isTaggedAsACache && definition?.remakesItsClones == true }
    }

    /// Lists `folder` and finds the artifacts in it and the folders the walk goes on into, or nil when it cannot be
    /// listed.
    private static func look(
        in folder: URL, exclusions: Exclusions, keepers: SyncedFolders, listing: (URL) -> [URL]?
    ) -> Look? {
        guard let entries = listing(folder) else { return nil }
        // What a folder another app keeps in step holds would go from the other devices too.
        guard !keepers.marksAFolder(entries) else {
            return Look(entries: 0, found: [], keptInStepBy: keepers.keeper(of: folder))
        }
        let names = Set(entries.map(\.lastPathComponent))
        // An entry of the listing carries what the listing read of it, so asking it again costs the disk nothing.
        let listed = Dictionary(entries.map { ($0.lastPathComponent, $0) }, uniquingKeysWith: { first, _ in first })
        var artifactNames: Set<String> = []
        var found: [Found] = []
        // A kind known whatever its name is read from the listing of a folder the walk goes into, and only a folder it
        // passes by is asked here.
        for definition in definitions where !definition.isFoundOnlyByItsTag {
            let candidates = definition.candidates(among: names, in: folder)
                .filter { !definition.isKnownByItself || isSkipped($0) }
            guard !candidates.isEmpty, definition.hasMarker(besides: names, in: folder) else { continue }
            for name in candidates {
                let url = listed[name] ?? folder.appending(path: name)
                guard isRealFolder(url), definition.proof?.holds(at: url) ?? true else { continue }
                guard !exclusions.excludes(url), !exclusions.holds(url) else { continue }
                guard artifactNames.insert(name).inserted else { continue }
                found.append(Found(
                    name: name, definition: definition, isTaggedAsACache: isTaggedAsACache(url),
                    isBesideItsToolsFile: !definition.markers.isEmpty
                ))
            }
        }
        for entry in entries where isSkipped(entry.lastPathComponent) {
            guard !artifactNames.contains(entry.lastPathComponent) else { continue }
            guard isRealFolder(entry), isTaggedAsACache(entry) else { continue }
            guard !exclusions.excludes(entry), !exclusions.holds(entry) else { continue }
            artifactNames.insert(entry.lastPathComponent)
            let definition = definitions.first { $0.name == "*" && $0.proof?.holds(at: entry) == true }
            found.append(Found(name: entry.lastPathComponent, definition: definition, isTaggedAsACache: true))
        }
        let isWalked = { (entry: URL) in
            isRealFolder(entry) && !exclusions.excludes(entry) && !isSkipped(entry.lastPathComponent)
        }
        let folders = entries.filter { !artifactNames.contains($0.lastPathComponent) && isWalked($0) }
        let checkouts = listed[".claude"].map { worktrees(in: $0, listing: listing).filter(isWalked) } ?? []
        return Look(
            entries: entries.count, found: found, folders: folders + checkouts, itself: itself(folder, names: names)
        )
    }

    /// The checkouts Claude Code keeps in `.claude/worktrees` at a repository's root
    /// (code.claude.com/docs/en/worktrees), which the walk goes into; nothing else of the hidden `.claude` is read.
    private static func worktrees(in claude: URL, listing: (URL) -> [URL]?) -> [URL] {
        let worktrees = claude.appending(path: "worktrees", directoryHint: .isDirectory)
        guard isRealFolder(claude), isRealFolder(worktrees) else { return [] }
        return listing(worktrees) ?? []
    }

    /// `folder` as an artifact of a kind known whatever its name, or tagged as a cache, from the names it holds.
    private static func itself(_ folder: URL, names: Set<String>) -> Found? {
        let isTagged = names.contains("CACHEDIR.TAG") && isTaggedAsACache(folder)
        let known = definitions.first { definition in
            guard definition.isKnownByItself, let proof = definition.proof else { return false }
            return proof.mayHold(among: names) && proof.holds(at: folder)
        }
        if let known { return Found(name: folder.lastPathComponent, definition: known, isTaggedAsACache: isTagged) }
        guard isTagged else { return nil }
        // A kind known by its tool's own files, whatever the name, still names the folder away from its project.
        let definition = definitions.first { $0.name == "*" && $0.proof?.holds(at: folder) == true }
        return Found(name: folder.lastPathComponent, definition: definition, isTaggedAsACache: true)
    }

    /// A hidden folder is usually a tool's own store, such as `~/.npm` with its many `node_modules`, which belong
    /// to the Developer page. A generic name like `public` is walked, since it is the person's own folder unless
    /// the file of the tool that makes it sits beside it.
    static func skipped(_ name: String) -> Skipped? {
        if name.hasPrefix(".") { return .hidden(name) }
        if name == "Library" { return .library }
        return toolsFilling[name].map { .filledBy(folder: name, tool: $0) }
    }

    static func isSkipped(_ name: String) -> Bool {
        skipped(name) != nil
    }

    /// The tool that fills each folder the walk never enters by its name, from the first definition that names it.
    private static let toolsFilling = Dictionary(
        definitions.filter { !$0.isGeneric }.map { ($0.name, $0.tool) }, uniquingKeysWith: { first, _ in first }
    )

    /// Files Git updates whenever the repository changes: three reads can answer for a whole repository. A worktree or
    /// a submodule keeps them in the folder its `.git` file names.
    private static let gitMarks = ["index", "HEAD", "logs/HEAD"]

    /// What the read of a project's last change passes by besides its artifacts: Git's own store, which its marks
    /// answer for, installed packages, which change when installed, and what Finder writes in a folder it has shown.
    private static let passedByForActivity: Set<String> = [".git", "node_modules", ".DS_Store"]

    /// Stops at the first change within `recentlyActive`, which alone answers the question.
    /// The date of a plain folder does not count, since moving an artifact out changes it.
    static func lastActivity(
        in project: URL,
        ignoring artifacts: Set<String>,
        isGivenUp: () -> Bool = { false }
    ) -> (date: Date?, isCertain: Bool) {
        let now = Date.now
        let cutoff = now.addingTimeInterval(-recentlyActive), tomorrow = now.addingTimeInterval(24 * 3_600)
        var newest: Date?
        // A date past tomorrow comes from a wrong clock.
        func isRecent(_ date: Date) -> Bool {
            guard date <= tomorrow else { return false }
            newest = newest.map { max($0, date) } ?? date
            return date > cutoff
        }
        let gitDirectory = GitIndex.gitDirectory(at: project.appending(path: ".git"))
        for mark in gitDirectory.map({ directory in gitMarks.map { directory.appending(path: $0) } }) ?? [] {
            guard let date = try? mark.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { continue }
            if isRecent(date) { return (date, true) }
        }

        guard let enumerator = FileManager.default.enumerator(
            at: project,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return (newest, newest != nil) }

        let base = key(of: project)
        var samples = 0
        // The project's artifacts are among its entries, so a walk that saw nothing could not read the folder.
        var sawAnything = false
        for case let url as URL in enumerator {
            guard !isGivenUp() else { return (newest, false) }
            sawAnything = true
            let name = url.lastPathComponent
            let relative = String(key(of: url).dropFirst(base.count + 1))
            if artifacts.contains(relative) || passedByForActivity.contains(name) {
                // `skipDescendants()` after a file, such as a submodule's `.git`, would skip the next folder.
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                    enumerator.skipDescendants()
                }
                continue
            }
            samples += 1
            guard samples <= maximumActivitySamples else { return (newest, false) }
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isDirectoryKey]),
                  let date = values.contentModificationDate,
                  values.isDirectory != true || (!url.pathExtension.isEmpty && url.isAPackage)
            else { continue }
            if isRecent(date) { return (date, true) }
        }
        return (newest, newest != nil || sawAnything)
    }

    static func key(of url: URL) -> String {
        PathPattern.comparablePath(of: url)
    }

    /// A cache directory tag is how a tool says everything inside can be made again (Cache Directory Tagging
    /// Specification).
    static func isTaggedAsACache(_ folder: URL) -> Bool {
        let signature = Data("Signature: 8a477f597d28d172789f06886806bc55".utf8)
        guard let tag = BoundedRead.data(at: folder.appending(path: "CACHEDIR.TAG"), maximum: 4_096) else { return false }
        return tag.starts(with: signature)
    }

    /// Not a link, a cloud placeholder, or a package, as an Electron app ships `package.json` beside `node_modules`.
    /// Only a name with an extension is asked whether it is a package: a network disk answers that in a few trips.
    static func isRealFolder(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isUbiquitousItemKey])
        guard values?.isDirectory == true, values?.isSymbolicLink != true, values?.isUbiquitousItem != true else {
            return false
        }
        return url.pathExtension.isEmpty || (try? url.resourceValues(forKeys: [.isPackageKey]))?.isPackage != true
    }

    /// `folder` as one holding more than `limit` entries, counted by its file system, or where it keeps no count,
    /// read a few names at a time up to `limit`; nil when it holds no more.
    static func crowded(_ folder: URL, limit: Int) -> CrowdedFolder? {
        if let count = FolderEntries.count(at: folder.path(percentEncoded: false)) {
            return count > limit ? CrowdedFolder(url: folder, entries: count) : nil
        }
        guard case .holdsTooMany(let count) = ScanReads.listing(of: folder, limit: limit) else { return nil }
        return CrowdedFolder(url: folder, entries: count)
    }

    static func holdsPythonEnvironments(_ folder: URL) -> Bool {
        (contents(of: folder) ?? []).contains { Proof.venv.holds(at: $0) || Proof.conda.holds(at: $0) }
    }

    static func contents(of folder: URL) -> [URL]? {
        try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isUbiquitousItemKey]
        )
    }
}

extension ProjectArtifact {
    public func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        return SearchText.matches(name, query)
            || (tool.map { SearchText.matches($0, query) } ?? false)
            || SearchText.matches(project.lastPathComponent, query)
    }
}
