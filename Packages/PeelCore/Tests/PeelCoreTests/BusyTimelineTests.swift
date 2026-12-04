import PeelCore
import Testing

struct BusyTimelineTests {
    private func timeline(fade: Duration = .milliseconds(220), settle: Duration = .zero) -> BusyTimeline {
        BusyTimeline(wait: .milliseconds(150), least: .milliseconds(400), fade: fade, settle: settle)
    }

    @Test func workThatEndsInTheFirstMomentNeverSaysItIsBusy() {
        var line = timeline()
        line.busy(true, at: .zero)
        #expect(line.stage == .waiting)
        #expect(line.nextChange == .milliseconds(150))

        line.busy(false, at: .milliseconds(120))
        #expect(line.stage == .idle)
        #expect(line.reveals == 1)
        #expect(line.nextChange == nil)
    }

    @Test func longerWorkSaysSoOnceTheFirstMomentHasPassed() {
        var line = timeline()
        line.busy(true, at: .zero)
        line.advance(to: .milliseconds(149))
        #expect(line.stage == .waiting)

        line.advance(to: .milliseconds(150))
        #expect(line.stage == .shown)
        #expect(line.nextChange == nil)
    }

    @Test func onceShownItStaysTheLeastTimeThenGoesBeforeWhatWasFoundShows() {
        var line = timeline()
        line.busy(true, at: .zero)
        line.advance(to: .milliseconds(200))
        line.busy(false, at: .milliseconds(300))
        #expect(line.stage == .holding)
        #expect(line.nextChange == .milliseconds(550))

        line.advance(to: .milliseconds(549))
        #expect(line.stage == .holding)
        line.advance(to: .milliseconds(550))
        #expect(line.stage == .leaving)
        #expect(line.nextChange == .milliseconds(770))
        #expect(line.reveals == 0)

        line.advance(to: .milliseconds(770))
        #expect(line.stage == .idle)
        #expect(line.reveals == 1)
    }

    @Test func workLongerThanTheLeastTimeGoesAtItsEnd() {
        var line = timeline()
        line.busy(true, at: .zero)
        line.advance(to: .seconds(1))
        line.busy(false, at: .seconds(2))
        #expect(line.stage == .leaving)
        #expect(line.nextChange == .milliseconds(2_220))
    }

    @Test func workBusyAgainBeforeItHasGoneKeepsSayingSo() {
        var line = timeline()
        line.busy(true, at: .zero)
        line.advance(to: .milliseconds(200))
        line.busy(false, at: .milliseconds(300))
        line.busy(true, at: .milliseconds(400))
        #expect(line.stage == .shown)
        line.busy(false, at: .milliseconds(450))
        #expect(line.nextChange == .milliseconds(550))

        line.advance(to: .milliseconds(600))
        #expect(line.stage == .leaving)
        line.busy(true, at: .milliseconds(650))
        #expect(line.stage == .shown)
        line.busy(false, at: .milliseconds(700))
        #expect(line.nextChange == .milliseconds(1_050))
        #expect(line.reveals == 0)
    }

    @Test func theUpdateThatChangesTheWorkShowsTheStageItLeadsTo() {
        var line = timeline()
        #expect(line.stage(whileBusy: true) == .waiting)
        #expect(line.reveals(whileBusy: true) == 0)

        line.busy(true, at: .zero)
        #expect(line.stage(whileBusy: false) == .idle)
        #expect(line.reveals(whileBusy: false) == 1)

        line.advance(to: .milliseconds(150))
        #expect(line.stage(whileBusy: false) == .holding)
        #expect(line.reveals(whileBusy: false) == 0)

        line.busy(false, at: .milliseconds(200))
        #expect(line.stage(whileBusy: true) == .shown)
        line.advance(to: .milliseconds(550))
        #expect(line.stage(whileBusy: true) == .shown)
    }

    @Test func withoutAFadeItGoesStraightBackOnceItsLeastTimeHasPassed() {
        var line = timeline(fade: .zero)
        line.busy(true, at: .zero)
        line.advance(to: .milliseconds(150))
        line.busy(false, at: .milliseconds(600))
        #expect(line.stage == .idle)
        #expect(line.reveals == 1)
    }

    @Test func quickWorkNeverSaysItIsBusy() {
        var line = timeline(settle: .milliseconds(30))
        line.busy(true, at: .zero)
        line.busy(false, at: .milliseconds(100))
        for now in stride(from: 100, through: 400, by: 10) {
            line.advance(to: .milliseconds(now))
            #expect(!line.stage.saysBusy)
        }
        #expect(line.stage == .idle)
        #expect(line.reveals == 1)
    }

    @Test func whatQuickWorkFoundWaitsHiddenThenComesIn() {
        var line = timeline(settle: .milliseconds(30))
        line.busy(true, at: .zero)
        line.busy(false, at: .milliseconds(100))
        #expect(line.stage == .settling)
        #expect(line.nextChange == .milliseconds(130))
        #expect(line.reveals == 0)

        line.advance(to: .milliseconds(129))
        #expect(line.stage == .settling)
        line.advance(to: .milliseconds(130))
        #expect(line.stage == .arriving)
        #expect(line.nextChange == .milliseconds(350))
        #expect(line.reveals == 0)

        line.advance(to: .milliseconds(350))
        #expect(line.stage == .idle)
        #expect(line.nextChange == nil)
        #expect(line.reveals == 1)
    }

    @Test func quickWorkBusyAgainBeforeWhatItFoundShowsWaitsTheFirstMomentAgain() {
        var line = timeline(settle: .milliseconds(30))
        line.busy(true, at: .zero)
        line.busy(false, at: .milliseconds(100))
        line.busy(true, at: .milliseconds(110))
        #expect(line.stage == .waiting)
        #expect(line.nextChange == .milliseconds(260))

        line.busy(false, at: .milliseconds(200))
        line.advance(to: .milliseconds(230))
        #expect(line.stage == .arriving)
        line.busy(true, at: .milliseconds(240))
        #expect(line.stage == .waiting)
        #expect(line.nextChange == .milliseconds(390))
        #expect(line.reveals == 0)
    }

    @Test func longWorkSaysItIsBusyAsItWouldWithoutASettle() {
        var line = timeline(settle: .milliseconds(30))
        line.busy(true, at: .zero)
        line.advance(to: .milliseconds(150))
        #expect(line.stage == .shown)
        line.busy(false, at: .milliseconds(300))
        #expect(line.stage == .holding)
        #expect(line.nextChange == .milliseconds(550))

        line.advance(to: .milliseconds(550))
        #expect(line.stage == .leaving)
        #expect(line.nextChange == .milliseconds(770))
        line.advance(to: .milliseconds(770))
        #expect(line.stage == .idle)
        #expect(line.reveals == 1)
    }

    @Test func theUpdateThatEndsQuickWorkShowsItSettling() {
        var line = timeline(settle: .milliseconds(30))
        line.busy(true, at: .zero)
        #expect(line.stage(whileBusy: false) == .settling)
        #expect(line.reveals(whileBusy: false) == 0)

        line.busy(false, at: .milliseconds(50))
        #expect(line.stage(whileBusy: true) == .waiting)
        line.advance(to: .milliseconds(80))
        #expect(line.stage(whileBusy: true) == .waiting)
    }

    @Test func whatTheStagesSay() {
        #expect(BusyTimeline.Stage.shown.saysBusy && BusyTimeline.Stage.holding.saysBusy)
        #expect(!BusyTimeline.Stage.waiting.saysBusy && !BusyTimeline.Stage.leaving.saysBusy)
        #expect(!BusyTimeline.Stage.settling.saysBusy && !BusyTimeline.Stage.arriving.saysBusy)
        #expect(!BusyTimeline.Stage.idle.saysBusy)
    }
}
