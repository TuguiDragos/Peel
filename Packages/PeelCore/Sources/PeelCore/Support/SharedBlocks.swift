import Foundation

/// Blocks several holders keep on the disk: the names of one file, or its full clones. macOS counts the holders, so the
/// blocks are known to go free once that many of them go.
struct SharedBlocks: Sendable, Hashable {
    enum Held: Sendable, Hashable {
        case file(UInt64, onDisk: dev_t)
        case clones(UInt64, onDisk: dev_t)
    }

    private struct Count: Sendable, Hashable {
        var going: Int
        let holders: Int
        let size: Int64
    }

    /// The most remembered at once, so the walk of a million clones holds little memory.
    static let limit = 50_000

    private var counts: [Held: Count] = [:]

    var isEmpty: Bool { counts.isEmpty }

    func holds(_ held: Held) -> Bool { counts[held] != nil }

    /// False when it is not remembered, at `limit`.
    @discardableResult
    mutating func add(_ held: Held, going: Int, of holders: Int, size: Int64) -> Bool {
        guard counts[held] != nil || counts.count < Self.limit else { return false }
        counts[held, default: Count(going: 0, holders: holders, size: size)].going += going
        return true
    }

    mutating func add(_ other: SharedBlocks, noting each: (Held) -> Void) {
        for (held, count) in other.counts where add(held, going: count.going, of: count.holders, size: count.size) {
            each(held)
        }
    }

    func forEachFreed(_ body: (Held, Int64) -> Void) {
        for (held, count) in counts where count.going >= count.holders { body(held, count.size) }
    }

    var freed: Int64 { counts.values.filter { $0.going >= $0.holders }.map(\.size).cappedSum }

    /// Those a holder keeps on the disk.
    var kept: SharedBlocks {
        var kept = SharedBlocks()
        kept.counts = counts.filter { $0.value.going < $0.value.holders }
        return kept
    }
}

/// What several items hold together, free once they all go: an app and a clone of it.
struct FreedTogether: Sendable, Hashable {
    let holders: Set<URL>
    /// The holder it counts with.
    let first: URL
    let size: Int64

    /// `items` in the order of what the shared part counts with first. One that goes by itself once another does counts
    /// as held by that one (`goingWith`), and one inside another item is part of it.
    static func among(_ items: [(url: URL, blocks: SharedBlocks)], goingWith: [URL: URL] = [:]) -> [FreedTogether] {
        guard items.count(where: { !$0.blocks.isEmpty }) > 1 else { return [] }
        let inside = ItemsInsideOthers(items.map(\.url))
        let sharing = items.filter { !$0.blocks.isEmpty && inside.holder(of: $0.url) == nil }
            .map { (url: goingWith[$0.url] ?? $0.url, blocks: $0.blocks) }
        var all = SharedBlocks()
        var holders: [SharedBlocks.Held: Set<URL>] = [:]
        for item in sharing {
            all.add(item.blocks) { holders[$0, default: []].insert(item.url) }
        }
        var sizes: [Set<URL>: Int64] = [:]
        all.forEachFreed { held, size in
            guard let urls = holders[held] else { return }
            sizes[urls] = (sizes[urls] ?? 0).addingCapped(size)
        }
        return sizes.compactMap { urls, size in
            sharing.first { urls.contains($0.url) }.map { FreedTogether(holders: urls, first: $0.url, size: size) }
        }
    }
}

extension [FreedTogether] {
    /// Whether `item` frees with `urls` what it holds with others.
    func frees(_ item: URL, moving urls: Set<URL>) -> Bool {
        contains { $0.first == item && $0.holders.isSubset(of: urls) }
    }
}

extension [URL: Int64] {
    func adding(_ together: [FreedTogether]) -> [URL: Int64] {
        together.reduce(into: self) { sizes, freed in
            guard freed.holders.allSatisfy({ self[$0] != nil }) else { return }
            sizes[freed.first] = (sizes[freed.first] ?? 0).addingCapped(freed.size)
        }
    }
}
