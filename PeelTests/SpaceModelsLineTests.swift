import Foundation
@testable import Peel
@testable import PeelCore
import SwiftUI
import Testing

@MainActor
struct SpaceModelsLineTests {
    private static func size(_ known: Int64, isComplete: Bool = true) -> SizeTotal {
        SizeTotal(known: known, isComplete: isComplete)
    }

    private static func lastTime(_ size: SizeTotal) -> SizeTotal? {
        SkeletonFigure.of(SkeletonFigure.kept(size))
    }

    /// Each size that comes to a line without one, with the room the line kept for it: none taken last time, as much,
    /// and less, when it may be taller, which the column fades for.
    @Test func theLineIsAsTallBeforeTheModelsAreMeasuredAsAfter() {
        let over = Self.size(461_200_000_000, isComplete: false), wide = Self.size(123_450_000_000)
        let cases = [
            (nil, Self.size(1_200)), (nil, wide), (Self.lastTime(over), over), (Self.lastTime(wide), Self.size(1_200)),
            (Self.lastTime(Self.size(1_200)), wide), (nil, over),
        ]
        var everyHeight: Set<[Double]> = [], grew = 0
        for language in Bundle.main.localizations where language != "Base" {
            func line(_ models: SizeTotal?, lastTime: SizeTotal?) -> some View {
                ModelsFact(models: models, lastTime: lastTime, note: models.map { _ in Text(verbatim: "What they take.") })
                    .environment(\.locale, Locale(identifier: language))
            }
            for (lastTime, size) in cases {
                let host = NSHostingController(rootView: line(nil, lastTime: lastTime))
                func heights() -> [Double] {
                    stride(from: 280, through: 560, by: 10).map {
                        host.sizeThatFits(in: CGSize(width: $0, height: 1_000)).height
                    }
                }
                let awaited = heights()
                host.rootView = line(size, lastTime: Self.lastTime(size))
                let measured = heights()
                let fades = ModelsFact.mayWrap(size, room: lastTime ?? Self.size(888_880_000_000))
                #expect(measured == awaited || fades, "\(language), \(size.text) in the room of \(lastTime?.text ?? "any")")
                everyHeight.insert(awaited)
                if measured != awaited { grew += 1 }
            }
        }
        #expect(everyHeight.count > 1, "every language measured alike, so the locale never reached the words")
        #expect(grew > 0, "no size ever needed more room, so the fade was never asked for")
    }

    @Test func theDayOfTheLastLookNamesItsYearOnlyWhenThatIsNotThisOne() throws {
        let year = Calendar.current.component(.year, from: .now)
        let sentence = { (year: Int) in
            let day = try #require(Calendar.current.date(from: DateComponents(year: year, month: 1, day: 1)))
            var sentence = SpaceList.sentence(for: .init(bytes: 1_200_000_000, since: day))
            sentence.locale = Locale(identifier: "en_US")
            return String(localized: sentence)
        }

        #expect(try !sentence(year).contains("\(year)"))
        #expect(try sentence(year - 1).contains("\(year - 1)"))
    }

    @Test func theColumnFadesOnlyForASizeThatCanMakeTheLineWrap() {
        let small = Self.size(9_500_000_000), grown = Self.size(10_200_000_000)
        #expect(!ModelsFact.mayWrap(nil, room: small))
        #expect(!ModelsFact.mayWrap(small, room: Self.lastTime(small)))
        #expect(!ModelsFact.mayWrap(small, room: Self.lastTime(grown)))
        #expect(ModelsFact.mayWrap(grown, room: Self.lastTime(small)))
        #expect(ModelsFact.mayWrap(Self.size(9_500_000_000, isComplete: false), room: Self.lastTime(small)))
        #expect(!ModelsFact.mayWrap(grown, room: nil))
        #expect(ModelsFact.mayWrap(Self.size(0, isComplete: false), room: nil))
    }

    @Test func theColumnFadesWhenTheLineComesOrGoesAndNeverForItsFigure() {
        func rows(models size: Int64?, needsFullDiskAccess: Bool = false) -> [AnyHashable] {
            SpaceList.rows(
                of: SpaceReport(items: [], needsFullDiskAccess: needsFullDiskAccess),
                strip: DiskStrip(disks: [], snapshots: [], hasModels: size != nil, models: size.map { Self.size($0) })
            )
        }

        #expect(rows(models: 3_000) == rows(models: 40_000_000_000))
        #expect(rows(models: 3_000) != rows(models: nil))
        #expect(rows(models: nil) != rows(models: nil, needsFullDiskAccess: true))
    }

    /// The figure counts only the model folders the Developer page knows, never every model on the Mac.
    @Test func eachSentenceSaysItCountsWhatDeveloperLists() {
        for reading in [SizeTotal.Reading.exactly(1_000), .atLeast(1_000), .unknown] {
            let sentence = SpaceList.modelsSentence(reading).key
            #expect(sentence.contains("AI models and datasets the Developer page lists"), "\(sentence)")
        }
    }
}
