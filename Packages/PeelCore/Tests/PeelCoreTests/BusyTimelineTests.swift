import PeelCore
import Testing

struct BusyTimelineTests {
    private func timeline() -> BusyTimeline {
        BusyTimeline(wait: .milliseconds(150), least: .milliseconds(400))
    }

    @Test func workThatEndsInTheFirstMomentNeverSaysItIsBusy() {
        var line = timeline()
        line.busy(true, at: .zero)
        #expect(line.stage == .waiting)
        #expect(line.nextChange == .milliseconds(150))

        line.busy(false, at: .milliseconds(120))
        #expect(line.stage == .idle)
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

    @Test func onceShownItStaysTheLeastTimeThenGoes() {
        var line = timeline()
        line.busy(true, at: .zero)
        line.advance(to: .milliseconds(200))
        line.busy(false, at: .milliseconds(300))
        #expect(line.stage == .holding)
        #expect(line.nextChange == .milliseconds(550))

        line.advance(to: .milliseconds(549))
        #expect(line.stage == .holding)
        line.advance(to: .milliseconds(550))
        #expect(line.stage == .idle)
        #expect(line.nextChange == nil)
    }

    @Test func workLongerThanTheLeastTimeGoesAtItsEnd() {
        var line = timeline()
        line.busy(true, at: .zero)
        line.advance(to: .seconds(1))
        line.busy(false, at: .seconds(2))
        #expect(line.stage == .idle)
        #expect(line.nextChange == nil)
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
        line.busy(true, at: .milliseconds(650))
        #expect(line.stage == .waiting)
    }

    @Test func theUpdateThatChangesTheWorkShowsTheStageItLeadsTo() {
        var line = timeline()
        #expect(line.stage(whileBusy: true) == .waiting)

        line.busy(true, at: .zero)
        #expect(line.stage(whileBusy: false) == .idle)

        line.advance(to: .milliseconds(150))
        #expect(line.stage(whileBusy: false) == .holding)

        line.busy(false, at: .milliseconds(200))
        #expect(line.stage(whileBusy: true) == .shown)
    }

    @Test func whatTheStagesSay() {
        #expect(BusyTimeline.Stage.shown.saysBusy && BusyTimeline.Stage.holding.saysBusy)
        #expect(!BusyTimeline.Stage.waiting.saysBusy && !BusyTimeline.Stage.idle.saysBusy)
    }
}
