import Foundation
@testable import Peel
import PeelCore
import SwiftUI
import Testing

struct SpaceModelsLineTests {
    @MainActor @Test func theLineIsAsTallBeforeTheModelsAreMeasuredAsAfter() {
        let models = SizeTotal(known: 461_200_000_000, isComplete: false)
        var everyHeight: Set<[Double]> = []
        for language in Bundle.main.localizations where language != "Base" {
            func heights(_ models: SizeTotal?, note: Text?) -> [Double] {
                let line = models.map { ModelsFact(models: $0, note: note) }
                    .environment(\.locale, Locale(identifier: language))
                let host = NSHostingController(rootView: line)
                return stride(from: 280, through: 560, by: 10).map {
                    host.sizeThatFits(in: CGSize(width: $0, height: 1_000)).height
                }
            }
            let measured = heights(models, note: Text(verbatim: "What they take."))
            #expect(heights(SkeletonFigure.of(SkeletonFigure.kept(models)), note: nil) == measured, "\(language)")
            everyHeight.insert(measured)
        }
        #expect(everyHeight.count > 1, "every language measured alike, so the locale never reached the words")
    }

    /// The figure counts only the model folders the Developer page knows, never every model on the Mac.
    @Test func eachSentenceSaysItCountsWhatDeveloperLists() {
        for reading in [SizeTotal.Reading.exactly(1_000), .atLeast(1_000), .unknown] {
            let sentence = SpaceList.modelsSentence(reading).key
            #expect(sentence.contains("AI models and datasets the Developer page lists"), "\(sentence)")
        }
    }
}
