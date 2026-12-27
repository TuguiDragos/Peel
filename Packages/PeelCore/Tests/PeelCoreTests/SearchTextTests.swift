import Foundation
import PeelCore
import Testing

@Suite struct SearchTextTests {
    @Test(arguments: [
        ("Illustrator", "illustrator"), ("IINA", "iina"), ("Insomnia", "ins"), ("Firefox", "FIREFOX"), ("GIMP", "gimp"),
        ("Itsycal", "i"), ("com.apple.Finder", "FINDER"), ("İstanbul Radyo", "istanbul"), ("Kırmızı Notlar", "KIRMIZI"),
        ("Ärger", "arger"), ("Straße", "strasse"),
    ])
    func findsANameWhateverItsCaseAndAccents(name: String, typed: String) {
        #expect(SearchText.matches(name, typed))
    }

    /// The reason no language is asked for: Turkish folds `I` to `ı`.
    @Test func theRulesOfTurkishMissAnEnglishName() {
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]
        #expect("IINA".range(of: "iina", options: options, locale: Locale(identifier: "tr_TR")) == nil)
    }

    @Test(arguments: ["Kırmızı", "kirmizi", "KIRMIZI", "kırmizi"])
    func findsADotlessIHoweverItIsTyped(typed: String) {
        #expect(SearchText.matches("Kırmızı Notlar", typed) && SearchText.matches("KIRMIZI NOTLAR", typed))
        #expect(!SearchText.matches("Karmaza Notlar", typed))
    }

    @Test func findsFullWidthLettersTypedThroughAnEastAsianInput() {
        #expect(SearchText.matches("Safari", "ｓａｆａｒｉ"))
    }

    @Test func findsEveryWordTypedInAnyOrder() {
        let name = "Visual Studio Code"

        #expect(SearchText.matches(name, "visual code") && SearchText.matches(name, "code  visual "))
        #expect(SearchText.matches(name, "Visual\u{3000}Code"))
        #expect(SearchText.matches("İstanbul Radyo", "radyo istanbul"))
        #expect(SearchText.matches("Mail", "Mail ") && SearchText.matches("iCloud Drive\nConcerts", "concerts"))
        #expect(!SearchText.matches(name, "visual xcode") && !SearchText.matches(name, "  "))
        #expect(!SearchText.matches("iCloud Drive\nConcerts", "drive concerts"))
    }

    private struct Entry: Identifiable, Equatable {
        let id: Int
    }

    @Test func findsTheItemsWhoseKeyHoldsTheQueryInTheirOrder() async {
        let items = (0..<5).map(Entry.init)
        let keys = [0: "Duplicates\nReport 1.pdf", 1: "Developer\nnotes.txt", 2: "Duplicates\nRÉPORT 2.pdf", 4: "report"]

        #expect(await SearchText.matching("report", among: items, keys: keys) == [items[0], items[2], items[4]])
        #expect(await SearchText.matching("nothing", among: items, keys: keys) == [])
    }

    @Test func givesUpWhenTheSearchIsCanceled() async {
        let items = (0..<5).map(Entry.init)
        let task = Task { () -> [Entry]? in
            withUnsafeCurrentTask { $0?.cancel() }
            return await SearchText.matching("report", among: items, keys: [0: "report"])
        }
        #expect(await task.value == nil)
    }

    @Test func findsNothingThatIsNotThere() {
        #expect(!SearchText.matches("Safari", "chrome"))
        #expect(!SearchText.matches("Safari", ""))
    }
}
