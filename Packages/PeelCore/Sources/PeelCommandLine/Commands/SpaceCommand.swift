import ArgumentParser
import Foundation
import PeelCore

struct SpaceCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "space",
        abstract: "List the areas that take room on this Mac, and move what one holds to the Trash.",
        discussion: "Each area is named by an identifier, which `peel space <area>` takes to list what the area holds. Peel only shows an area its own app or tool should empty, such as a virtual machine's disks. With --remove, only what the app would suggest goes: never what Peel couldn't measure, what it holds back, or what an open app or a running program uses. What needs administrator access is left for the Peel app."
    )

    @Argument(help: "The area to look into or empty, as `peel space` names it.")
    var area: String?

    @Flag(help: RemovalOptions.movesWhatPeelSuggests)
    var remove = false

    @OptionGroup var removal: RemovalOptions

    @OptionGroup var output: OutputOptions

    struct AreaRecord: Encodable {
        let id: String
        let category: String
        let size: MeasuredSize
        /// `trash` for an area Peel moves things from, `readOnly` for one only its own app or tool should empty.
        let handling: String
        let paths: [String]
    }

    struct ItemRecord: Encodable {
        let path: String
        let size: MeasuredSize
        let suggested: Bool
        /// Why `--remove` leaves it, or `null` when it moves it.
        let stays: String?

        private enum CodingKeys: String, CodingKey {
            case path, size, suggested, stays
        }

        /// Encodes a missing `stays` as `null`, for the reason `AppRecord` gives.
        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(path, forKey: .path)
            try container.encode(size, forKey: .size)
            try container.encode(suggested, forKey: .suggested)
            try container.encode(stays, forKey: .stays)
        }
    }

    func validate() throws {
        try removal.validate(removing: remove, with: output)
        if remove, area == nil {
            throw ValidationError("Name the area to empty. See `peel space`.")
        }
    }

    func run() async throws {
        let exclusions = await UnreadableExclusions.load()
        // An area named on the command line is measured whatever its size, as the app's page of it is.
        let report = await ProgressLine.counting {
            await SpaceInventory.scan(keeping: Set([area].compactMap(\.self)), exclusions: exclusions)
        }
        guard let area else {
            return try list(report.items)
        }
        guard let item = report.items.first(where: { $0.id == area }) else {
            throw CommandFailure("Space has no area called \(Output.quoted(area)). See `peel space`.")
        }
        guard item.handling == .trash else {
            throw CommandFailure("Peel only shows \(area): its own app or tool is the one to empty it.")
        }
        let plan = await SpaceRemoval.plan(for: item, exclusions: exclusions, running: await RunningCopies.current)
        if remove {
            let service = TrashService(exclusions: exclusions)
            return try await clean(item, plan: plan, exclusions: exclusions, using: service)
        }
        if output.json {
            try Output.json(Self.records(for: plan))
        } else if plan.removable.isEmpty {
            Output.line("Nothing here can be moved.")
        } else {
            Output.table(Self.rows(for: plan))
        }
        Self.notes(for: plan).forEach(Output.note)
    }

    private func list(_ items: [SpaceItem]) throws {
        if output.json {
            try Output.json(items.map {
                AreaRecord(
                    id: $0.id, category: $0.category.rawValue, size: MeasuredSize($0.size),
                    handling: $0.handling == .trash ? "trash" : "readOnly", paths: $0.urls.map(Output.path)
                )
            })
        } else if items.isEmpty {
            Output.line("No area takes much room.")
        } else {
            Output.table(items.map { [Output.size($0.size), $0.id, $0.handling == .trash ? "" : "only shown"] })
        }
    }

    /// Why `url` stays when `--remove` empties the area, or nil when it moves.
    static func whyItStays(_ url: URL, in plan: SpaceRemoval.Plan) -> (name: String, summary: String)? {
        if let heldBack = plan.heldBack[url] { return (heldBack.rawValue, heldBack.summary) }
        guard plan.suggested.contains(url) else { return ("notMeasured", "couldn't be measured") }
        return plan.needsTheHelper.contains(url) ? ("needsAdministrator", "needs an administrator, move it in the Peel app") : nil
    }

    static func rows(for plan: SpaceRemoval.Plan) -> [[String]] {
        plan.removable.map { url in
            [Output.size(plan.sizes[url]), Output.path(url), whyItStays(url, in: plan).map { "\($0.summary), kept" } ?? "suggested"]
        } + plan.inUse.map { item in
            let apps = item.names.map(Output.plain).formatted(.list(type: .and))
            return [Output.size(nil), Output.path(item.url), "\(apps) \(item.names.count == 1 ? "is" : "are") open, kept"]
        }
    }

    static func records(for plan: SpaceRemoval.Plan) -> [ItemRecord] {
        plan.removable.map { url in
            let stays = whyItStays(url, in: plan)
            return ItemRecord(
                path: Output.path(url), size: MeasuredSize(plan.sizes[url]), suggested: stays == nil, stays: stays?.name
            )
        } + plan.inUse.map {
            ItemRecord(path: Output.path($0.url), size: MeasuredSize(nil), suggested: false, stays: "usedByAnOpenApp")
        }
    }

    /// The apps to quit, and the folders Peel couldn't look into, said on standard error whatever the output.
    static func notes(for plan: SpaceRemoval.Plan) -> [String] {
        var notes: [String] = []
        if !plan.appsToQuit.isEmpty {
            let apps = plan.appsToQuit.map(Output.plain).formatted(.list(type: .and))
            notes.append("Quit \(apps) to include \(plan.appsToQuit.count == 1 ? "its" : "their") folders.")
        }
        if !plan.unreadable.isEmpty {
            notes.append(Output.unreadableNote(for: plan.unreadable, needsFullDiskAccess: plan.needsFullDiskAccess))
        }
        return notes
    }

    /// Moves what the app would suggest of `item`, asking the area again right before, as the app does: what an app
    /// opened since uses stays, and so does what was written since the plan where the area holds that back.
    func clean(
        _ item: SpaceItem,
        plan: SpaceRemoval.Plan,
        exclusions: Exclusions,
        environment: SearchEnvironment = .current,
        using service: TrashService,
        recordingIn log: RemovalLog = RemovalLog(),
        refusals: RefusalLog = RefusalLog()
    ) async throws {
        let suggested = plan.removable.filter(plan.suggested.contains)
        let left = plan.removable.filter { !plan.suggested.contains($0) }
        let heldBack = left.compactMap { url in
            Self.whyItStays(url, in: plan).map { Cleanup.Report.Item(url, size: plan.sizes[url], stays: $0.name) }
        } + plan.inUse.map { Cleanup.Report.Item($0.url, size: nil, stays: "usedByAnOpenApp") }
        let staying = left.compactMap { url in
            Self.whyItStays(url, in: plan).map { "\(Output.plain(Output.path(url))) stays: \($0.summary)" }
        }
        let notes = Self.notes(for: plan) + staying
        guard !suggested.isEmpty else {
            if output.json {
                try Output.json(Cleanup.Report.nothingMoves(dryRun: removal.dryRun, items: heldBack))
            } else {
                Output.line("Nothing here is safe to suggest. See `peel space \(item.id)`.")
            }
            notes.forEach(Output.note)
            return
        }
        let cleanup = Cleanup.of(
            suggested.map { (url: $0, size: plan.sizes[$0]) },
            source: item.id,
            sourceKey: "space.\(item.id)",
            tool: "space",
            needingAdministrator: plan.needsTheHelper,
            service: service
        )
        try await cleanup.run(
            question: "Move \(Output.count(cleanup.moving.count, "item", "items")) of \(item.id) to the Trash?",
            notes: notes,
            dryRun: removal.dryRun,
            yes: removal.yes,
            json: output.json,
            heldBack: heldBack,
            using: service,
            recordingIn: log,
            refusals: refusals
        ) { service, urls in
            let now = await SpaceRemoval.movableNow(
                in: item, environment: environment, exclusions: exclusions, running: await RunningCopies.current
            )
            let chosen = Set(urls)
            let written = item.holdsBackRecentWrites
                ? await SpaceRemoval.writtenRecently(
                    now.removable.filter { chosen.contains($0) && plan.heldBack[$0] != .writtenRecently }
                )
                : []
            let moving = SpaceRemoval.moving(chosen, offeredNow: now, written: written)
            var result = await service.trash(moving.removable)
            // What the area no longer offers at all changed since the plan, as the app tells it.
            let told = Set(moving.removable + moving.failures.map(\.url))
            result.failures += moving.failures
                + urls.filter { !told.contains($0) }.map { TrashFailure(url: $0, reason: .changedSinceScan) }
            return result
        }
    }
}
