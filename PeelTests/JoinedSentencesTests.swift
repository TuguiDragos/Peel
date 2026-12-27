import Foundation
@testable import Peel
import Testing

struct JoinedSentencesTests {
    @Test func sentencesFollowOneAnotherAndKeepTheirLook() throws {
        #expect(["One.", "Two 100%.", "Three."].joinedAsSentences() == "One. Two 100%. Three.")
        #expect(["One."].joinedAsSentences() == "One.")
        #expect([String]().joinedAsSentences().isEmpty)

        let command = AttributedString(localized: "To stop trusting it, run `\("mkcert -uninstall")` first.")
        let said = [AttributedString("It stays."), command].joinedAsSentences()
        #expect(String(said.characters) == "It stays. To stop trusting it, run mkcert -uninstall first.")
        let code = said.runs.filter { $0.inlinePresentationIntent == .code }.map { String(said[$0.range].characters) }
        #expect(code == ["mkcert -uninstall"])
    }
}
