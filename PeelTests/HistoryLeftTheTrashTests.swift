import AppKit
import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct HistoryLeftTheTrashTests {
    private func history(in folder: URL) -> RemovalHistoryStore {
        RemovalHistoryStore(
            log: RemovalLog(url: folder.appending(path: "removals.json")),
            refusals: RefusalLog(url: folder.appending(path: "refusals.json")),
            knowsTheExclusions: { true }
        )
    }

    /// Records each removal as moved into `trash`, where a test then puts the files that are still there.
    private func record(_ removals: [[String]], into history: RemovalHistoryStore, trash: URL) async {
        let part = RemovalPart(source: "Example", sourceKey: nil, tool: Tool.developer.rawValue)
        for names in removals {
            var removal = RemovalInProgress()
            let items = names.map {
                TrashedItem(
                    originalURL: trash.deletingLastPathComponent().appending(path: $0),
                    trashedURL: trash.appending(path: $0), date: .now
                )
            }
            await history.record(TrashResult(trashed: items), part: part, sizes: [:], in: &removal)
            history.finish(removal)
        }
    }

    @Test func looksAgainOnceTheTrashIsLookedAtAgainThoughHistoryListsTheSame() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let history = history(in: folder)
        await record([["One"]], into: history, trash: trash)
        try Data().write(to: trash.appending(path: "One"))
        await history.load()
        let before = HistoryList.look(in: history)

        try FileManager.default.removeItem(at: trash.appending(path: "One"))
        await history.reload()

        #expect(history.batches.count == 1)
        #expect(HistoryList.look(in: history) != before, "the rows kept what Peel found before the Trash was emptied")
    }

    @Test func theMarkOfWhatLeftTheTrashSitsOnTheCornerOfTheSymbolOfItsRow() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let history = history(in: folder)
        await record([["One"]], into: history, trash: trash)
        let batch = try #require(history.batches.first)

        let plain = try #require(Self.pixels(of: HistoryBatchRow(batch: batch, left: nil).environment(history)))
        let marked = try #require(Self.pixels(of: HistoryBatchRow(batch: batch, left: .all).environment(history)))
        let mark = try #require(Self.difference(plain, marked))

        #expect(mark.maxX <= 70, "the mark spans \(mark)")
        #expect(mark.maxY > plain.height / 2, "the mark spans \(mark)")
    }

    @Test func theSymbolAndTheMarkOnItsCornerLetTheRowShowThroughWhateverItStandsOn() throws {
        let row = ToolRow(systemImage: "clock.arrow.circlepath") {
            EmptyView()
        } details: {
            EmptyView()
        } iconMark: {
            LeftTheTrashMark(kind: .all)
        }
        let onGray = try #require(Self.pixels(of: row, on: Color(white: 0.86)))
        let onBlue = try #require(Self.pixels(of: row, on: Color(red: 0, green: 0.35, blue: 0.82)))
        let same = stride(from: 0, to: onGray.bytes.count, by: 4).count { index in
            (0..<3).allSatisfy { abs(Int(onGray.bytes[index + $0]) - Int(onBlue.bytes[index + $0])) <= 6 }
        }

        #expect(same == 0, "\(same) pixels read the same on two rows of different colors")
    }

    private struct Pixels {
        let bytes: [UInt8]
        let width: Int
        let height: Double
    }

    private static func pixels(of row: some View, on ground: Color = .white) -> Pixels? {
        let renderer = ImageRenderer(
            content: row.frame(width: 360, height: 60).background(ground).environment(\.colorScheme, .light)
        )
        renderer.scale = 2
        guard let image = renderer.cgImage else { return nil }
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Pixels(bytes: bytes, width: image.width, height: Double(image.height) / 2)
    }

    private static func difference(_ one: Pixels, _ other: Pixels) -> CGRect? {
        guard one.width == other.width, one.bytes.count == other.bytes.count else { return nil }
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for index in stride(from: 0, to: one.bytes.count, by: 4) {
            let changed = (0..<3).contains { abs(Int(one.bytes[index + $0]) - Int(other.bytes[index + $0])) > 24 }
            guard changed else { continue }
            let x = (index / 4) % one.width, y = (index / 4) / one.width
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
        guard maxX >= 0 else { return nil }
        return CGRect(
            x: Double(minX) / 2, y: Double(minY) / 2, width: Double(maxX - minX + 1) / 2,
            height: Double(maxY - minY + 1) / 2
        )
    }

    @Test func aRemovalsRowStandsFurtherFromItsNeighborsThanAToolsRow() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let history = history(in: folder)
        await record([["One"]], into: history, trash: trash)
        let batch = try #require(history.batches.first)

        let removal = NSHostingView(rootView: HistoryBatchRow(batch: batch, left: nil).environment(history))
        let tool = NSHostingView(rootView: ToolRow(systemImage: "clock.arrow.circlepath") {
            Text(verbatim: batch.title)
        } details: {
            Text("^[\(batch.records.count) item](inflect: true)")
        })

        #expect(removal.fittingSize.height - tool.fittingSize.height == 4)
    }

    @Test func aRowSaysHowMuchOfItsRemovalLeftTheTrash() {
        #expect(HistoryList.leftKind(gone: 3, of: 3) == .all)
        #expect(HistoryList.leftKind(gone: 1, of: 3) == .part)
        #expect(HistoryList.leftKind(gone: 0, of: 3) == nil)
    }

    @Test func aRowMarksWhatLeftTheTrashWithItsSymbolAloneAndKeepsTheWordsForVoiceOverAndThePointer() {
        let caption = NSFont.preferredFont(forTextStyle: .caption1)
        let widths = [HistoryList.LeftKind.all, .part].map { kind in
            let words = String(localized: LeftTheTrashMark.words(for: kind)) as NSString
            let width = NSHostingView(rootView: LeftTheTrashMark(kind: kind)).fittingSize.width
            #expect(width < words.size(withAttributes: [.font: caption]).width, "the row still draws the words")
            return width
        }
        #expect(widths[0] == widths[1], "the mark is as wide as its words, so it draws them")
        #expect(String(localized: LeftTheTrashMark.words(for: .all)) == "Left the Trash")
        #expect(String(localized: LeftTheTrashMark.words(for: .part)) == "Partly left the Trash")
    }

    @Test func selectWhatLeftTheTrashChecksExactlyTheRemovalsSomethingHasLeftAndNothingUnderNotMoved() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let history = history(in: folder)
        await record([["One", "Two"], ["Three", "Four"], ["Five"]], into: history, trash: trash)
        for name in ["One", "Five"] { try Data().write(to: trash.appending(path: name)) }
        var notMoved = RemovalInProgress()
        let stayed = TrashFailure(url: folder.appending(path: "Stayed"), reason: .locked)
        let part = RemovalPart(source: "Example", sourceKey: nil, tool: Tool.developer.rawValue)
        await history.record(TrashResult(failures: [stayed]), part: part, sizes: [:], in: &notMoved)
        await history.load()
        let stillInTheTrash = try #require(
            history.batches.first { $0.records.map(\.originalURL.lastPathComponent) == ["Five"] }
        )
        history.checkedRemovals = [stillInTheTrash.id]
        history.checkedRefusals = Set(history.refusalBatches.map(\.id))
        try #require(history.checkedRefusals.count == 1)

        let gone = HistoryList.gone(in: await RemovalStanding.leftTheTrash(history.records))
        HistoryList.selectWhatLeftTheTrash(among: history.batches, gone: gone, in: history)

        let checked = history.batches.filter { history.checkedRemovals.contains($0.id) }.map { batch in
            Set(batch.records.map(\.originalURL.lastPathComponent))
        }
        #expect(Set(checked) == [["One", "Two"], ["Three", "Four"]])
        #expect(history.checkedRemovals.count == 2)
        #expect(history.checkedRefusals.isEmpty, "it checked, or left checked, an entry under Not Moved")
    }

    @Test func selectWhatLeftTheTrashIsOffUntilALookFindsSuchARemovalInTheList() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "PeelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let trash = folder.appending(path: "Trash", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
        let history = history(in: folder)
        await record([["One"], ["Two"]], into: history, trash: trash)
        try Data().write(to: trash.appending(path: "One"))
        await history.load()
        let gone = HistoryList.gone(in: await RemovalStanding.leftTheTrash(history.records))
        let inTheTrash = history.batches.filter { $0.records.map(\.originalURL.lastPathComponent) == ["One"] }

        #expect(HistoryList.whatLeftTheTrash(among: history.batches, gone: nil).isEmpty)
        #expect(HistoryList.whatLeftTheTrash(among: history.batches, gone: gone).count == 1)
        #expect(HistoryList.whatLeftTheTrash(among: inTheTrash, gone: gone).isEmpty)
        #expect(HistoryList.whatLeftTheTrash(among: [], gone: gone).isEmpty)
    }
}
