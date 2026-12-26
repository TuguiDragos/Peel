import Foundation
import PeelCore

struct AppRecord: Encodable {
    let name: String
    let bundleIdentifier: String?
    let version: String?
    /// The version the app runs when it updated itself outside its bundle, or `null`.
    let runningVersion: String?
    let path: String
    let isFromAppStore: Bool

    init(_ app: InstalledApp) {
        name = app.name
        bundleIdentifier = app.bundleIdentifier
        version = app.version
        runningVersion = app.runningVersion
        path = Output.path(app.url)
        isFromAppStore = app.isFromAppStore
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case bundleIdentifier
        case version
        case runningVersion
        case path
        case isFromAppStore
    }

    /// Encodes a missing identifier or version as `null`. The synthesized encoding would leave the key out, and a
    /// script needs every record to have the same keys.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(bundleIdentifier, forKey: .bundleIdentifier)
        try container.encode(version, forKey: .version)
        try container.encode(runningVersion, forKey: .runningVersion)
        try container.encode(path, forKey: .path)
        try container.encode(isFromAppStore, forKey: .isFromAppStore)
    }
}

struct LeftoverRecord: Encodable {
    let path: String
    /// Nil when the size isn't known, as for a folder that didn't answer in time. A script must not count it as zero.
    let size: Int64?
    let reason: String
    let confidence: String
    /// Why Peel left the item unselected on purpose, or `null` when it didn't.
    let heldBack: String?
    /// The app that syncs the item and its marker, when it is held back for syncing through one, or `null`.
    let syncedBy: SyncRecord?
    /// Where the item leads when it is a symbolic link, which moving it leaves in place, or `null`.
    let leadsTo: String?
    /// True for a job's file whose job launchd has loaded from it, which stays loaded while the file stays.
    let loaded: Bool
    /// True for a settings file that isn't a property list any app can read.
    let damaged: Bool
    let sharedWith: [String]
    /// Other copies of the app that use the item too, by their place, since they share its identifier.
    let otherCopies: [String]
    let isRecommended: Bool
    let needsAdministrator: Bool
    /// The listed item it sits inside, or `null`.
    let inside: String?

    init(_ leftover: Leftover, inside: URL? = nil) {
        path = Output.path(leftover.url)
        size = LeftoversCommand.measured(leftover)
        reason = leftover.match.reason.rawValue
        confidence = leftover.match.confidence.summary
        heldBack = leftover.match.heldBack?.rawValue
        syncedBy = leftover.match.heldBack == .inTheCloud ? leftover.syncedBy?.record : nil
        leadsTo = leftover.leadsTo.map(Output.path)
        loaded = leftover.isALoadedJob
        damaged = leftover.holdsDamagedSettings
        sharedWith = leftover.match.sharedWith
        otherCopies = leftover.match.otherCopies.map(Output.path)
        isRecommended = leftover.match.isRecommended
        needsAdministrator = leftover.requiresPrivileges
        self.inside = inside.map(Output.path)
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case size
        case reason
        case confidence
        case heldBack
        case syncedBy
        case leadsTo
        case loaded
        case damaged
        case sharedWith
        case otherCopies
        case isRecommended
        case needsAdministrator
        case inside
    }

    /// Encodes an unknown size and a missing `heldBack` as `null`, for the reason `AppRecord` gives.
    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(size, forKey: .size)
        try container.encode(reason, forKey: .reason)
        try container.encode(confidence, forKey: .confidence)
        try container.encode(heldBack, forKey: .heldBack)
        try container.encode(syncedBy, forKey: .syncedBy)
        try container.encode(leadsTo, forKey: .leadsTo)
        try container.encode(loaded, forKey: .loaded)
        try container.encode(damaged, forKey: .damaged)
        try container.encode(sharedWith, forKey: .sharedWith)
        try container.encode(otherCopies, forKey: .otherCopies)
        try container.encode(isRecommended, forKey: .isRecommended)
        try container.encode(needsAdministrator, forKey: .needsAdministrator)
        try container.encode(inside, forKey: .inside)
    }
}

/// A size in bytes for JSON output. An unknown size is encoded as `null`: the key is never left out, and the
/// size is never given as zero.
struct MeasuredSize: Encodable {
    let bytes: Int64?

    init(_ bytes: Int64?) {
        self.bytes = bytes
    }

    /// A total is known only when all of its parts are. Otherwise the sum is only a lower bound, so it is `null`.
    init(_ total: SizeTotal) {
        bytes = total.isComplete ? total.known : nil
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        if let bytes {
            try container.encode(bytes)
        } else {
            try container.encodeNil()
        }
    }
}

struct FileRecord: Encodable {
    let path: String
    let size: MeasuredSize
}

/// A place left out with the link on its way, and where that link leads, `null` when it cannot be read.
struct KeptElsewhereLink: Encodable {
    let path: String
    let link: String
    let leadsTo: String?

    init(_ place: LinkedPlace) {
        path = Output.path(place.url)
        link = Output.path(place.link)
        leadsTo = place.target.map(Output.path)
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case link
        case leadsTo
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(link, forKey: .link)
        try container.encode(leadsTo, forKey: .leadsTo)
    }
}

/// A move that failed, with its reason in the words `peel history --refused` uses and its detail, or `null`.
struct FailureRecord: Encodable {
    let path: String
    let reason: String
    let detail: String?

    init(_ failure: TrashFailure) {
        path = Output.path(failure.url)
        reason = failure.reason.name
        detail = failure.reason.detail
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case reason
        case detail
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(path, forKey: .path)
        try container.encode(reason, forKey: .reason)
        try container.encode(detail, forKey: .detail)
    }
}
