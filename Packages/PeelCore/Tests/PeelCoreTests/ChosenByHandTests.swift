import Foundation
@testable import PeelCore
import Testing

struct ChosenByHandTests {
    private static func app(_ name: String) -> InstalledApp {
        InstalledApp(
            url: URL(filePath: "/Applications/\(name).app", directoryHint: .isDirectory),
            bundleIdentifier: "org.example-\(name.lowercased()).app", name: name
        )
    }

    private static func file(
        _ name: String, confidence: MatchConfidence = .certain, sharedWith others: [InstalledApp] = []
    ) -> Leftover {
        Leftover(
            url: URL(filePath: "/Users/someone/Library/Caches/\(name)"), kind: .caches,
            match: LeftoverMatch(
                reason: .bundleIdentifier, confidence: confidence, sharedWith: others.map(\.reference), heldBack: nil
            ),
            size: 1_000, isMeasured: true, requiresPrivileges: false
        )
    }

    private static func uninstallation(
        _ app: InstalledApp, _ files: [Leftover], needsTheHelper: Bool = false
    ) -> Uninstallation {
        Uninstallation(
            app: app, appSize: 10_000, appRequiresPrivileges: needsTheHelper,
            scan: LeftoverScan(leftovers: files, unreadableLocations: [])
        )
    }

    private static let tide = app("Tide")
    private static let reef = app("Reef")
    private static let dune = app("Dune")

    private static func bulk(_ uninstallations: Uninstallation...) -> BulkUninstallation {
        BulkUninstallation(uninstallations: uninstallations)
    }

    @Test func whatThePersonChoseStaysWhenAnotherAppJoins() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let review = Self.file("Tides", confidence: .possible)
        let ofTide = Self.uninstallation(Self.tide, [caches, logs, review])
        let ofReef = Self.uninstallation(Self.reef, [Self.file("Reef")])
        let two = Self.bulk(ofTide, ofReef)
        var first = UninstallSelection()
        var selected = first.update([], in: two, canUseHelper: true)
        selected = first.personChanged(
            from: selected, to: selected.subtracting([caches.url]).union([review.url]), in: two
        )
        let chosen = first.chosenByHand(selected, in: two)

        let three = Self.bulk(ofTide, ofReef, Self.uninstallation(Self.dune, [Self.file("Dune")]))
        var second = UninstallSelection()
        let suggested = second.update([], in: three, canUseHelper: true)
        let started = second.start(with: suggested, changedBy: chosen, in: three)

        #expect(started == suggested.subtracting([caches.url]).union([review.url]))
        #expect(second.update(started, in: three, canUseHelper: true) == started, "a scan of the new page undid it")
    }

    @Test func aRowThePersonLeftAloneFollowsTheNewPage() {
        let shared = Self.file("Maker", sharedWith: [Self.reef])
        let alone = Self.uninstallation(Self.tide, [Self.file("Tide"), shared])
        var first = UninstallSelection()
        let selected = first.update([], in: alone, canUseHelper: true)
        #expect(!selected.contains(shared.url))
        let chosen = first.chosenByHand(selected, in: alone)

        let both = Self.bulk(alone, Self.uninstallation(Self.reef, [Self.file("Maker", sharedWith: [Self.tide])]))
        var second = UninstallSelection()
        let suggested = second.update([], in: both, canUseHelper: true)
        #expect(suggested.contains(shared.url), "both of the apps that use it go")
        #expect(second.start(with: suggested, changedBy: [Self.tide.url: chosen], in: both) == suggested)
    }

    @Test func anAppKeptOnThePageOfSeveralIsKeptWithItsFiles() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let ofTide = Self.uninstallation(Self.tide, [caches, logs])
        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, [Self.file("Reef")]))
        var first = UninstallSelection()
        var selected = first.update([], in: two, canUseHelper: true)
        selected = first.personChanged(from: selected, to: selected.subtracting([logs.url]), in: two)
        selected = first.personChanged(from: selected, to: selected.subtracting([Self.tide.url]), in: two)
        let chosen = first.chosenByHand(selected, in: two)

        let three = Self.bulk(ofTide, Self.uninstallation(Self.dune, [Self.file("Dune")]))
        var second = UninstallSelection()
        let started = second.start(
            with: second.update([], in: three, canUseHelper: true), changedBy: chosen, in: three
        )
        #expect(started.isDisjoint(with: [Self.tide.url, caches.url, logs.url]))
        let again = second.personChanged(from: started, to: started.union([Self.tide.url]), in: three)
        #expect(again.contains(caches.url) && !again.contains(logs.url), "its files come back as they were")

        var own = UninstallSelection()
        let onItsPage = own.update([], in: ofTide, canUseHelper: true)
        #expect(chosen[Self.tide.url].map { own.start(with: onItsPage, changedBy: $0, in: ofTide) } == [])
    }

    @Test func aFileSelectedOfAnAppThatIsKeptStaysSelected() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let ofTide = Self.uninstallation(Self.tide, [caches, logs])
        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, []))
        var first = UninstallSelection()
        var selected = first.update([], in: two, canUseHelper: true)
        selected = first.personChanged(from: selected, to: selected.subtracting([Self.tide.url]), in: two)
        selected = first.personChanged(from: selected, to: selected.union([caches.url]), in: two)
        let chosen = first.chosenByHand(selected, in: two)

        let three = Self.bulk(ofTide, Self.uninstallation(Self.dune, []))
        var second = UninstallSelection()
        let started = second.start(
            with: second.update([], in: three, canUseHelper: true), changedBy: chosen, in: three
        )
        #expect(started == [caches.url, Self.dune.url])
        var own = UninstallSelection()
        let onItsPage = own.update([], in: ofTide, canUseHelper: true)
        #expect(chosen[Self.tide.url].map { own.start(with: onItsPage, changedBy: $0, in: ofTide) } == [caches.url])
    }

    @Test func aChoiceMadeOnThePageOfAnAppHoldsOnThePageOfSeveral() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let ofTide = Self.uninstallation(Self.tide, [caches, logs])
        var first = UninstallSelection()
        let selected = first.update([], in: ofTide, canUseHelper: true)
        let chosen = first.chosenByHand(selected.subtracting([logs.url]), in: ofTide)

        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, []))
        var second = UninstallSelection()
        let suggested = second.update([], in: two, canUseHelper: true)
        let started = second.start(with: suggested, changedBy: [Self.tide.url: chosen], in: two)
        #expect(started == suggested.subtracting([logs.url]))
    }

    @Test func whatMovedToTheTrashIsForgotten() {
        let (caches, review) = (Self.file("Tide"), Self.file("Tides", confidence: .possible))
        let ofTide = Self.uninstallation(Self.tide, [caches, review])
        var page = UninstallSelection()
        let suggested = page.update([], in: ofTide, canUseHelper: true)
        var chosen = page.chosenByHand([caches.url, review.url], in: ofTide)
        #expect(page.start(with: suggested, changedBy: chosen, in: ofTide) == [caches.url, review.url])

        chosen.forget([review.url])
        #expect(page.start(with: suggested, changedBy: chosen, in: ofTide) == [caches.url])
    }

    /// Its files were chosen for it going: selected now, they would go and leave it without them.
    @Test func nothingChosenForAnAppThatWentIsSelectedOnceItHasToStay() {
        let (caches, review) = (Self.file("Tide"), Self.file("Tides", confidence: .possible))
        let ofTide = Self.uninstallation(Self.tide, [caches, review], needsTheHelper: true)
        var first = UninstallSelection()
        let suggested = first.update([], in: ofTide, canUseHelper: true)
        let chosen = first.chosenByHand(suggested.union([review.url]), in: ofTide)

        var own = UninstallSelection()
        let nothing = own.update([], in: ofTide, canUseHelper: false)
        #expect(own.start(with: nothing, changedBy: chosen, in: ofTide).isEmpty)
        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, []))
        var several = UninstallSelection()
        let started = several.start(
            with: several.update([], in: two, canUseHelper: false), changedBy: [Self.tide.url: chosen], in: two
        )
        #expect(started == [Self.reef.url])
    }

    @Test func aPageMadeWhileTheHelperIsAwayStartsFromTheChoicesOnceItIsBack() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let ofTide = Self.uninstallation(Self.tide, [caches, logs], needsTheHelper: true)
        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, []))
        var first = UninstallSelection()
        let selected = first.update([], in: ofTide, canUseHelper: true).subtracting([caches.url])
        let chosen = first.chosenByHand(selected, in: ofTide)

        var own = UninstallSelection()
        let without = own.start(with: own.update([], in: ofTide, canUseHelper: false), changedBy: chosen, in: ofTide)
        #expect(without.isEmpty)
        #expect(own.update(without, in: ofTide, canUseHelper: true) == selected)

        var several = UninstallSelection()
        let started = several.start(
            with: several.update([], in: two, canUseHelper: false), changedBy: [Self.tide.url: chosen], in: two
        )
        #expect(started == [Self.reef.url])
        #expect(several.update(started, in: two, canUseHelper: true) == selected.union([Self.reef.url]))
    }

    /// Reef was changed while the helper was away, so nothing of Tide comes back on this page. The next one suggests
    /// it again, as it was left.
    @Test func whatWasDeselectedStaysSoOnTheNextPageThoughAnotherAppWasChangedMeanwhile() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let ofReef = Self.uninstallation(Self.reef, [Self.file("Reef")])
        let two = Self.bulk(Self.uninstallation(Self.tide, [caches, logs], needsTheHelper: true), ofReef)
        var first = UninstallSelection()
        let suggested = first.update([], in: two, canUseHelper: true)
        let selected = first.personChanged(from: suggested, to: suggested.subtracting([caches.url]), in: two)
        let without = first.update(selected, in: two, canUseHelper: false)
        let changed = first.personChanged(from: without, to: [Self.reef.url], in: two)
        #expect(first.update(changed, in: two, canUseHelper: true) == [Self.reef.url])

        var second = UninstallSelection()
        let started = second.start(
            with: second.update([], in: two, canUseHelper: true),
            changedBy: first.chosenByHand([Self.reef.url], in: two), in: two
        )
        #expect(started == [Self.reef.url, Self.tide.url, logs.url])
    }

    /// A choice made while the helper is away joins the ones made before it went.
    @Test func whatWasDeselectedStaysSoWhenSomethingIsSelectedWhileTheHelperIsAway() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let review = Self.file("Tides", confidence: .possible)
        let ofTide = Self.uninstallation(Self.tide, [caches, logs, review], needsTheHelper: true)
        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, []))
        let left: Set = [Self.tide.url, logs.url, review.url]
        var first = UninstallSelection()
        let selected = first.update([], in: ofTide, canUseHelper: true).subtracting([caches.url])
        #expect(first.update(selected, in: ofTide, canUseHelper: false).isEmpty)
        let away = first.chosenByHand([review.url], in: ofTide)

        var own = UninstallSelection()
        let suggested = own.update([], in: ofTide, canUseHelper: true)
        #expect(own.start(with: suggested, changedBy: away, in: ofTide) == left)
        var several = UninstallSelection()
        let ofTwo = several.update([], in: two, canUseHelper: true)
        #expect(several.start(with: ofTwo, changedBy: [Self.tide.url: away], in: two) == left.union([Self.reef.url]))

        #expect(first.update([review.url], in: ofTide, canUseHelper: true) == [review.url])
        let back = first.chosenByHand([review.url, logs.url], in: ofTide)
        var next = UninstallSelection()
        #expect(next.start(with: next.update([], in: ofTide, canUseHelper: true), changedBy: back, in: ofTide) == left)
    }

    @Test func whatWasSelectedAndDeselectedWhileTheHelperWasAwayStaysDeselectedOnceItIsBack() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let review = Self.file("Tides", confidence: .possible)
        let ofTide = Self.uninstallation(Self.tide, [caches, logs, review], needsTheHelper: true)
        var first = UninstallSelection()
        let selected = first.update([], in: ofTide, canUseHelper: true).subtracting([caches.url])
        _ = first.update(selected, in: ofTide, canUseHelper: false)
        let away = first.chosenByHand([review.url], in: ofTide)

        var page = UninstallSelection()
        let nothing = page.update([], in: ofTide, canUseHelper: false)
        #expect(page.start(with: nothing, changedBy: away, in: ofTide) == [review.url])
        #expect(page.update([], in: ofTide, canUseHelper: true) == selected)
    }

    @Test func aFileSelectedBeforeTheHelperWentAndDeselectedSinceStaysDeselected() {
        let (caches, review) = (Self.file("Tide"), Self.file("Tides", confidence: .possible))
        let ofTide = Self.uninstallation(Self.tide, [caches, review], needsTheHelper: true)
        let two = Self.bulk(ofTide, Self.uninstallation(Self.reef, []))
        var own = UninstallSelection()
        let suggested = own.update([], in: ofTide, canUseHelper: true)
        #expect(own.update(suggested.union([review.url]), in: ofTide, canUseHelper: false).isEmpty)
        for selected: Set in [[review.url], []] { _ = own.chosenByHand(selected, in: ofTide) }
        #expect(own.update([], in: ofTide, canUseHelper: true) == suggested)

        var several = UninstallSelection()
        let ofTwo = several.update([], in: two, canUseHelper: true)
        var selected = several.personChanged(from: ofTwo, to: ofTwo.union([review.url]), in: two)
        selected = several.update(selected, in: two, canUseHelper: false)
        #expect(selected == [Self.reef.url])
        for clicked in [selected.union([review.url]), selected] {
            selected = several.personChanged(from: selected, to: clicked, in: two)
            _ = several.chosenByHand(selected, in: two)
        }
        #expect(several.update(selected, in: two, canUseHelper: true) == ofTwo)
    }

    @Test func anAppThatIsKeptWithAFileOfItSelectedIsStillKeptOnceTheHelperIsBack() {
        let (caches, logs) = (Self.file("Tide"), Self.file("Tide Logs"))
        let two = Self.bulk(
            Self.uninstallation(Self.tide, [caches, logs], needsTheHelper: true), Self.uninstallation(Self.reef, [])
        )
        var first = UninstallSelection()
        var selected = first.update([], in: two, canUseHelper: true)
        selected = first.personChanged(from: selected, to: selected.subtracting([Self.tide.url]), in: two)
        selected = first.personChanged(from: selected, to: selected.union([caches.url]), in: two)
        #expect(first.update(selected, in: two, canUseHelper: true) == selected, "a scan of the page")
        let without = first.update(selected, in: two, canUseHelper: false)
        #expect(without == selected)

        let chosen = first.chosenByHand(without, in: two)
        var second = UninstallSelection()
        let suggested = second.update([], in: two, canUseHelper: true)
        #expect(second.start(with: suggested, changedBy: chosen, in: two) == selected)
    }

    @Test func aFileChosenForAnAppThatStayedThenIsStillSelected() {
        let (caches, review) = (Self.file("Tide"), Self.file("Tides", confidence: .possible))
        let ofTide = Self.uninstallation(Self.tide, [caches, review], needsTheHelper: true)
        var first = UninstallSelection()
        #expect(first.update([], in: ofTide, canUseHelper: false).isEmpty)
        let chosen = first.chosenByHand([review.url], in: ofTide)

        var again = UninstallSelection()
        let nothing = again.update([], in: ofTide, canUseHelper: false)
        #expect(again.start(with: nothing, changedBy: chosen, in: ofTide) == [review.url])
    }
}
