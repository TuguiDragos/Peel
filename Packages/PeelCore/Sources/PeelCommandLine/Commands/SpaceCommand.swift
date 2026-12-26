import ArgumentParser
import Foundation
import PeelCore

struct SpaceCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "space",
        abstract: "List the areas that take room on this Mac, and move what one holds to the Trash.",
        discussion: "Each area is named by an identifier, which `peel space <area>` takes to list what the area holds. The list leaves out areas under \(Output.size(SpaceInventory.minimumSize)), which you can still name. Peel only lists an area that its own app or tool empties, such as the disks of a virtual machine, or that you empty in Finder, and says which. With --remove, only what the app would suggest goes: never what Peel could not measure, what it holds back, or what an open app or a running program uses. What needs administrator access is left for the Peel app."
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
        /// `trash` for an area Peel moves things from, `readOnly` for one it only lists.
        let handling: String
        let removedByHand: Bool
        let commands: [String]
        let paths: [String]

        init(_ area: SpaceItem, size: SizeTotal) {
            id = area.id
            category = area.category.rawValue
            self.size = MeasuredSize(size)
            handling = area.isReadOnly ? "readOnly" : "trash"
            removedByHand = area.isRemovedByHand
            commands = area.commands
            paths = area.urls.map(Output.path)
        }
    }

    /// What the list of areas, or of what one holds, writes as JSON, with what it left out.
    struct Report: Encodable {
        var area: AreaRecord?
        var areas: [AreaRecord]?
        var items: [ItemRecord]?
        let unreadableLocations: [String]
        let keptElsewhere: [String]
        let keptElsewhereLinks: [KeptElsewhereLink]
        let needsFullDiskAccess: Bool
        let closedEvenWithFullDiskAccess: Bool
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
        guard let area else {
            return try list(await ProgressLine.counting { await SpaceInventory.scan(exclusions: exclusions) })
        }
        let (item, keptElsewhere) = try Self.area(
            area, in: await SpaceInventory.area(named: area, exclusions: exclusions)
        )
        guard item.handling == .trash else {
            guard !remove else { throw CommandFailure(Self.whoEmpties(item)) }
            let sizes = await ProgressLine.counting { await SpaceInventory.sizes(of: item, exclusions: exclusions) }
            return try show(item, sizes: sizes, keptElsewhere: keptElsewhere)
        }
        let running = await RunningCopies.current
        var plan = await ProgressLine.counting {
            await SpaceRemoval.plan(for: item, exclusions: exclusions, running: running)
        }
        if remove {
            let service = TrashService(exclusions: exclusions)
            return try await clean(item, plan: plan, exclusions: exclusions, using: service)
        }
        plan.developerSizes = await ProgressLine.counting { await SpaceRemoval.sizesLeftToDeveloper(in: plan) }
        let rows = Self.rows(of: plan)
        if output.json {
            try Output.json(Self.report(for: plan, of: item, keptElsewhere: keptElsewhere))
        } else if rows.isEmpty {
            Output.line("Nothing here can be moved.")
        } else {
            Output.table(rows.map { row in
                [Output.size(row.size), Output.path(row.url), row.stays.map { "\($0.summary), kept" } ?? "suggested"]
            })
        }
        Self.notes(for: plan, keptElsewhere: keptElsewhere).forEach(Output.note)
    }

    static func area(
        _ name: String, in found: SpaceInventory.Named
    ) throws -> (item: SpaceItem, keptElsewhere: [LinkedPlace]) {
        let name = Output.quoted(name)
        let nothing = "Space has nothing to list for \(name)"
        switch found {
        case .area(let item, let keptElsewhere): return (item, keptElsewhere)
        case .unknown: throw CommandFailure("Space has no area called \(name). See `peel space`.")
        case .notOnThisMac: throw CommandFailure("\(nothing): its folders are not on this Mac.")
        case .excluded: throw CommandFailure("\(nothing): you excluded its folders. See `peel exclusions list`.")
        case .keptElsewhere(let places): throw CommandFailure("\(nothing). \(Output.keptElsewhereNote(for: places))")
        }
    }

    func list(_ report: SpaceReport) throws {
        if output.json {
            try Output.json(Self.report(for: report))
        } else if report.items.isEmpty {
            Output.line("No area takes much room.")
        } else {
            Output.table(report.items.map { [Output.size($0.size), $0.id, $0.isReadOnly ? "listed only" : ""] })
        }
        Self.notes(for: report).forEach(Output.note)
    }

    static func report(for report: SpaceReport) -> Report {
        Report(
            areas: report.items.map { AreaRecord($0, size: $0.size) },
            unreadableLocations: report.items.flatMap { $0.unread + $0.late }.map(Output.path),
            keptElsewhere: report.keptElsewhere.map { Output.path($0.url) },
            keptElsewhereLinks: report.keptElsewhere.map(KeptElsewhereLink.init),
            needsFullDiskAccess: report.needsFullDiskAccess,
            closedEvenWithFullDiskAccess: report.staysClosedWithFullDiskAccess
        )
    }

    static func notes(for report: SpaceReport) -> [String] {
        notes(
            unread: report.items.flatMap(\.unread), late: report.items.flatMap(\.late),
            needsFullDiskAccess: report.needsFullDiskAccess, keptElsewhere: report.keptElsewhere
        )
    }

    /// Why a size is not known, or may be more, and what is left out.
    private static func notes(
        unread: [URL], late: [URL], needsFullDiskAccess: Bool, keptElsewhere: [LinkedPlace]
    ) -> [String] {
        var notes: [String] = []
        if !unread.isEmpty {
            let note = "Peel could not read all of \(Output.list(Output.named(unread))), so more may be there than this says."
            let access = Output.accessNote(for: unread, needsFullDiskAccess: needsFullDiskAccess)
            notes.append([note, Output.whyNotRead(unread), access].compactMap(\.self).joined(separator: " "))
        }
        if !late.isEmpty {
            let size = late.count == 1 ? "its size is" : "their sizes are"
            notes.append("Peel stopped measuring \(Output.list(Output.named(late))) after \(Int(FileSize.budget)) seconds, so \(size) not known.")
        }
        if !keptElsewhere.isEmpty { notes.append(Output.keptElsewhereNote(for: keptElsewhere)) }
        return notes
    }

    /// An area Peel only lists: its places, who empties it, and the commands of its tool.
    func show(_ item: SpaceItem, sizes: SpaceInventory.PlaceSizes, keptElsewhere: [LinkedPlace]) throws {
        let places = item.urls.map { (url: $0, size: sizes.sizes[$0] ?? SizeTotal([nil])) }
        if output.json {
            try Output.json(Report(
                area: AreaRecord(item, size: SizeTotal(combining: places.map(\.size))),
                items: places.map {
                    ItemRecord(
                        path: Output.path($0.url), size: MeasuredSize($0.size), suggested: false, stays: "listedOnly"
                    )
                },
                unreadableLocations: (sizes.unread + sizes.late).map(Output.path),
                keptElsewhere: keptElsewhere.map { Output.path($0.url) },
                keptElsewhereLinks: keptElsewhere.map(KeptElsewhereLink.init),
                needsFullDiskAccess: sizes.needsFullDiskAccess,
                closedEvenWithFullDiskAccess: Output.closedEvenWithFullDiskAccess(
                    sizes.unread, needsFullDiskAccess: sizes.needsFullDiskAccess
                )
            ))
        } else {
            Output.table(places.map {
                [Output.size($0.size), Output.path($0.url)] + (item.placeNotes[$0.url].map { [$0.summary] } ?? [])
            })
            Output.line(Self.whoEmpties(item))
            if !item.commands.isEmpty {
                Output.line(item.commands.count == 1
                    ? "This command frees it. It deletes for good, without the Trash:"
                    : "These commands are for it. Those that remove something delete it for good, without the Trash:")
                item.commands.forEach { Output.line("  " + $0) }
            }
        }
        Self.notes(
            unread: sizes.unread, late: sizes.late, needsFullDiskAccess: sizes.needsFullDiskAccess,
            keptElsewhere: keptElsewhere
        ).forEach(Output.note)
    }

    static func whoEmpties(_ item: SpaceItem) -> String {
        if item.isFreedByPeel {
            return "Peel only lists \(item.id) here. The iCloud Drive page of the Peel app removes its downloads."
        }
        return item.isRemovedByHand
            ? "Peel only lists \(item.id), and no app or tool on this Mac empties it. Move what you no longer need to the Trash in Finder."
            : "Peel only lists \(item.id): its own app or tool empties it."
    }

    /// Why `url` stays when `--remove` empties the area, or nil when it moves.
    static func whyItStays(_ url: URL, in plan: SpaceRemoval.Plan) -> (name: String, summary: String)? {
        if let heldBack = plan.heldBack[url] { return (heldBack.rawValue, heldBack.summary) }
        guard plan.suggested.contains(url) else { return ("notMeasured", "couldn't be measured") }
        return plan.needsTheHelper.contains(url) ? ("needsAdministrator", "needs an administrator, move it in the Peel app") : nil
    }

    /// What an area holds: what `--remove` moves, and why the rest stays.
    struct Row {
        let url: URL
        let size: Int64?
        let stays: (name: String, summary: String)?
    }

    static func rows(of plan: SpaceRemoval.Plan) -> [Row] {
        plan.removable.map { Row(url: $0, size: plan.sizes[$0], stays: whyItStays($0, in: plan)) }
            + plan.inUse.map { item in
                let apps = item.names.map(Output.plain).formatted(.list(type: .and))
                return Row(
                    url: item.url, size: nil,
                    stays: ("usedByAnOpenApp", "\(apps) \(item.names.count == 1 ? "is" : "are") open")
                )
            }
            + plan.leftToDeveloper.map { folder in
                let why = "`peel caches` lists it with the developer tools"
                return Row(url: folder, size: plan.developerSizes?[folder], stays: ("leftToDeveloper", why))
            }
            + plan.refused.sorted { $0.key.path < $1.key.path }.map { url, refusal in
                Row(url: url, size: nil, stays: (refusal.name, refusal.summary))
            }
    }

    static func report(for plan: SpaceRemoval.Plan, of item: SpaceItem, keptElsewhere: [LinkedPlace]) -> Report {
        let rows = rows(of: plan)
        return Report(
            area: AreaRecord(item, size: SizeTotal(rows.map(\.size) + plan.unreadable.map { _ in nil })),
            items: rows.map { row in
                ItemRecord(
                    path: Output.path(row.url), size: MeasuredSize(row.size), suggested: row.stays == nil,
                    stays: row.stays?.name
                )
            },
            unreadableLocations: plan.unreadable.map(Output.path),
            keptElsewhere: keptElsewhere.map { Output.path($0.url) },
            keptElsewhereLinks: keptElsewhere.map(KeptElsewhereLink.init),
            needsFullDiskAccess: plan.needsFullDiskAccess,
            closedEvenWithFullDiskAccess: Output.closedEvenWithFullDiskAccess(
                plan.unreadable, needsFullDiskAccess: plan.needsFullDiskAccess
            )
        )
    }

    /// The apps to quit, and the folders Peel couldn't look into, said on standard error whatever the output.
    static func notes(for plan: SpaceRemoval.Plan, keptElsewhere: [LinkedPlace] = []) -> [String] {
        var notes: [String] = []
        if !plan.appsToQuit.isEmpty {
            let apps = plan.appsToQuit.map(Output.plain).formatted(.list(type: .and))
            notes.append("Quit \(apps) to include \(plan.appsToQuit.count == 1 ? "its" : "their") folders.")
        }
        if !plan.unreadable.isEmpty {
            notes.append(Output.unreadableNote(for: plan.unreadable, needsFullDiskAccess: plan.needsFullDiskAccess))
        }
        if !keptElsewhere.isEmpty { notes.append(Output.keptElsewhereNote(for: keptElsewhere)) }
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
        let rows = Self.rows(of: plan)
        let suggested = rows.filter { $0.stays == nil }
        let heldBack = rows.compactMap { row in
            row.stays.map { Cleanup.Report.Item(row.url, size: row.size, stays: $0.name) }
        }
        let staying = rows.compactMap { row in
            row.stays.map { "\(Output.plain(Output.path(row.url))) stays: \($0.summary)" }
        }
        let notes = Self.notes(for: plan) + staying
        guard !suggested.isEmpty else {
            if !removal.dryRun { try service.requireTheExclusions() }
            if output.json {
                try Output.json(Cleanup.Report.nothingMoves(dryRun: removal.dryRun, items: heldBack))
            } else {
                Output.line("Nothing here is safe to suggest. See `peel space \(item.id)`.")
            }
            notes.forEach(Output.note)
            return
        }
        let cleanup = Cleanup.of(
            suggested.map { (url: $0.url, size: $0.size) },
            source: item.id,
            sourceKey: "space.\(item.id)",
            tool: "space",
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
            let moving = await SpaceRemoval.moving(
                Set(urls), of: plan, in: item, environment: environment, exclusions: exclusions,
                running: await RunningCopies.current
            )
            var result = await service.trash(moving.removable)
            // What the area no longer offers at all changed since the plan, as the app tells it.
            let told = Set(moving.removable + moving.failures.map(\.url))
            result.failures += moving.failures
                + urls.filter { !told.contains($0) }.map { TrashFailure(url: $0, reason: .changedSinceScan) }
            return result
        }
    }
}
