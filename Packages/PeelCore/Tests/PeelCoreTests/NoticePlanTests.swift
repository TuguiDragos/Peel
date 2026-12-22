import CoreGraphics
@testable import PeelCore
import Testing

struct NoticePlanTests {
    private let mark = CGSize(width: 26, height: 26)

    /// Words that wrap as a paragraph does: `length` points of text, in lines of 15 points.
    private func text(_ length: CGFloat) -> (CGFloat?) -> CGSize {
        { width in
            guard let width, width < length else { return CGSize(width: length, height: 15) }
            return CGSize(width: width, height: (length / width).rounded(.up) * 15)
        }
    }

    private func plan(
        width: CGFloat?, mark: CGSize? = nil, actions: CGSize, markGap: CGFloat = 10,
        title: @escaping (CGFloat?) -> CGSize, longest: ((CGFloat?) -> CGSize)? = nil,
        detail: ((CGFloat?) -> CGSize)? = nil, markMiddle: CGFloat? = nil,
        wrapping: NoticePlan.Wrapping = .keepsTheLines
    ) -> NoticePlan {
        let under = actions.width > 0 ? CGSize(width: width ?? actions.width, height: actions.height) : .zero
        return NoticePlan(
            width: width, mark: mark ?? self.mark, actions: actions, actionsUnder: under, markGap: markGap,
            detailGap: 1, actionsGap: 10, actionsTop: 8, words: title, mostWords: longest, detail: detail,
            markMiddle: markMiddle, wrapping: wrapping
        )
    }

    @Test func aNoticeIsArrangedForTheLongestItsWordsGet() {
        for width in stride(from: 300.0, through: 700, by: 20) {
            let actions = CGSize(width: 200, height: 24)
            let now = plan(width: width, actions: actions, title: text(250), longest: text(330))
            let then = plan(width: width, actions: actions, title: text(330))
            #expect(now.isBeside == then.isBeside && now.size == then.size && now.actions == then.actions, "\(width)")
        }
    }

    @Test func wordsOverTheirButtonsStandInTheMiddleHoweverLongTheyGet() {
        let plan = plan(width: 480, actions: CGSize(width: 200, height: 24), title: text(250), longest: text(330))
        #expect(!plan.isBeside)
        #expect(plan.words.width == 250)
        #expect((plan.mark.minX + plan.words.maxX) / 2 == 240)
    }

    @Test func aDetailNeverRunsUnderTheButtons() {
        for (width, actions, detail) in [(520.0, 190.0, 400.0), (520, 190, 900), (900, 300, 3500), (330, 100, 1200)] {
            let plan = plan(
                width: width, actions: CGSize(width: actions, height: 28), title: text(120), detail: text(detail)
            )
            let apart = plan.detail.maxX <= plan.actions.minX
                || plan.actions.minY - plan.detail.maxY >= 8 || plan.detail.minY - plan.actions.maxY >= 8
            #expect(apart)
        }
    }

    @Test func theButtonsStandInTheMiddleOfTheTitleAndTheLineUnderIt() {
        let plan = plan(width: 520, actions: CGSize(width: 150, height: 28), title: text(200), detail: text(200))
        let top = min(plan.mark.minY, plan.words.minY)
        let bottom = max(plan.mark.maxY, plan.detail.maxY)

        #expect(plan.isBeside)
        #expect(plan.actions.midY == (top + bottom) / 2)
        #expect(plan.detail.maxX <= plan.actions.minX)
    }

    @Test func aMarkBesideWordsOfOneLineSitsWhereItIsToldOnThatLine() {
        let plan = plan(width: 400, actions: .zero, title: text(200), markMiddle: 8.25)
        #expect(plan.mark.midY - plan.words.minY == 8.25)
        #expect(plan.mark.minY == 0)
        #expect(plan.size.height == 26)
    }

    @Test func aMarkBesideAWrappedTitleSitsWhereItIsToldOnItsFirstLine() {
        let plan = plan(width: 300, actions: .zero, title: text(400), markMiddle: 8.25)
        #expect(plan.words.height == 30)
        #expect(plan.mark.midY - plan.words.minY == 8.25)
        #expect(plan.mark.minY == 0)
        #expect(plan.size.height == 34.75)
    }

    @Test func theMarkSitsWhereItIsToldOnTheTitleWhileTheButtonsStandInTheMiddle() {
        let plan = plan(
            width: 520, actions: CGSize(width: 150, height: 28), title: text(200), detail: text(200), markMiddle: 8.25
        )
        #expect(plan.isBeside)
        #expect(plan.mark == CGRect(x: 0, y: 0, width: 26, height: 26))
        #expect(plan.words == CGRect(x: 36, y: 4.75, width: 324, height: 15))
        #expect(plan.detail == CGRect(x: 36, y: 27, width: 324, height: 15))
        #expect(plan.actions == CGRect(x: 370, y: 7, width: 150, height: 28))
        #expect(plan.size == CGSize(width: 520, height: 42))
    }

    @Test func aTitleThatWouldWrapBesideTheButtonsSendsThemUnderAndEachLineStandsInTheMiddle() {
        let plan = plan(
            width: 480, mark: CGSize(width: 24, height: 17), actions: CGSize(width: 100, height: 24), markGap: 8,
            title: text(400), detail: text(300)
        )
        #expect(!plan.isBeside)
        #expect(plan.mark == CGRect(x: 24, y: 0, width: 24, height: 17))
        #expect(plan.words == CGRect(x: 56, y: 1, width: 400, height: 15))
        #expect(plan.detail == CGRect(x: 90, y: 18, width: 300, height: 15))
        #expect(plan.actions == CGRect(x: 0, y: 41, width: 480, height: 24))
        #expect(plan.size == CGSize(width: 480, height: 65))
    }

    @Test func theDetailStartsUnderTheMarkWhenTheButtonsGoUnderTheWords() {
        for detail in [text(330), text(600)] {
            let plan = plan(width: 400, actions: CGSize(width: 200, height: 24), title: text(200), detail: detail)
            #expect(!plan.isBeside)
            #expect(plan.detail.minY > plan.mark.maxY)
            #expect(plan.actions.minY > plan.detail.maxY)
        }
    }

    @Test func withoutButtonsATitleAndItsDetailStandAsTheyDoBesideAButton() {
        let bare = plan(width: 400, actions: .zero, title: text(200), detail: text(300))
        let withAButton = plan(width: 400, actions: CGSize(width: 100, height: 24), title: text(200), detail: text(300))
        #expect(bare.mark == withAButton.mark)
        #expect(bare.words.minY == withAButton.words.minY)
        #expect(bare.detail.minY == withAButton.detail.minY)
    }

    @Test func wordsToldToWrapBesideTheButtonsDoWhileTheNoticeComesOutShorter() {
        let plan = plan(
            width: 480, mark: CGSize(width: 24, height: 17), actions: CGSize(width: 100, height: 24), markGap: 8,
            title: text(400), detail: text(300), wrapping: .besideTheButtons
        )
        #expect(plan.isBeside)
        #expect(plan.mark == CGRect(x: 0, y: 0, width: 24, height: 17))
        #expect(plan.words == CGRect(x: 32, y: 1, width: 338, height: 30))
        #expect(plan.detail == CGRect(x: 32, y: 32, width: 338, height: 15))
        #expect(plan.actions == CGRect(x: 380, y: 11.5, width: 100, height: 24))
        #expect(plan.size == CGSize(width: 480, height: 47))
    }

    @Test func wordsToldToWrapBesideTheButtonsKeepToTheLeadingEdgeOverButtonsUnderThem() {
        let plan = plan(
            width: 480, mark: CGSize(width: 24, height: 17), actions: CGSize(width: 100, height: 12), markGap: 8,
            title: text(400), detail: text(300), wrapping: .besideTheButtons
        )
        #expect(!plan.isBeside)
        #expect(plan.mark == CGRect(x: 0, y: 0, width: 24, height: 17))
        #expect(plan.words == CGRect(x: 32, y: 1, width: 448, height: 15))
        #expect(plan.detail == CGRect(x: 32, y: 18, width: 448, height: 15))
        #expect(plan.actions == CGRect(x: 0, y: 41, width: 480, height: 12))
        #expect(plan.size == CGSize(width: 480, height: 53))
    }

    @Test func aLongDetailWrapsBesideTheButtonsOnlyWhileItStandsNoTallerThanThreeOfThem() {
        let tall = plan(width: 520, actions: CGSize(width: 190, height: 28), title: text(250), detail: text(900))
        #expect(tall.isBeside)
        #expect(tall.detail.width == 284)
        #expect(tall.detail.height == 60)

        let low = plan(width: 520, actions: CGSize(width: 190, height: 22), title: text(250), detail: text(900))
        #expect(!low.isBeside)
        #expect(low.detail.width == 484)
        #expect(low.detail.height == 30)
    }

    @Test func aVeryLongDetailSendsTheButtonsUnderIt() {
        let plan = plan(width: 900, actions: CGSize(width: 300, height: 22), title: text(200), detail: text(3500))
        #expect(!plan.isBeside)
        #expect(plan.detail.width == 864)
        #expect(plan.actions.minY > plan.detail.maxY)
    }

    @Test func wordsToldToWrapBesideTheButtonsStandNoTallerThanThreeOfThem() {
        let plan = plan(
            width: 900, actions: CGSize(width: 300, height: 30), title: text(3500), wrapping: .besideTheButtons
        )
        #expect(!plan.isBeside)
    }

    @Test func aNarrowColumnSendsTheButtonsUnderALongDetail() {
        let plan = plan(
            width: 330, actions: CGSize(width: 100, height: 22), markGap: 8, title: text(120), detail: text(1200)
        )
        #expect(!plan.isBeside)
        #expect(plan.mark == CGRect(x: 0, y: 0, width: 26, height: 26))
        #expect(plan.words == CGRect(x: 34, y: 5.5, width: 296, height: 15))
        #expect(plan.detail == CGRect(x: 34, y: 27, width: 296, height: 75))
        #expect(plan.actions == CGRect(x: 0, y: 110, width: 330, height: 22))
        #expect(plan.size == CGSize(width: 330, height: 132))
    }

    @Test func withoutButtonsTheWordsStandBesideTheMarkOnlyOnOneLine() {
        let short = plan(width: 400, actions: .zero, title: text(300))
        #expect(short.isBeside)
        #expect(short.words == CGRect(x: 36, y: 5.5, width: 364, height: 15))
        #expect(short.size == CGSize(width: 400, height: 26))

        let long = plan(width: 400, actions: .zero, title: text(200), detail: text(500))
        #expect(!long.isBeside)
        #expect(long.mark == CGRect(x: 0, y: 0, width: 26, height: 26))
        #expect(long.detail == CGRect(x: 36, y: 27, width: 364, height: 30))
        #expect(long.size == CGSize(width: 400, height: 57))
    }

    @Test func aTitleWiderThanTheRoomBesideTheButtonsSendsThemUnder() {
        let unbreakable: (CGFloat?) -> CGSize = { _ in CGSize(width: 300, height: 15) }
        let plan = plan(width: 400, actions: CGSize(width: 150, height: 28), title: unbreakable, detail: text(100))
        #expect(!plan.isBeside)
    }

    @Test func withoutAWidthEverythingStandsOnOneLine() {
        let plan = plan(width: nil, actions: CGSize(width: 190, height: 28), title: text(250), detail: text(400))
        #expect(plan.isBeside)
        #expect(plan.size == CGSize(width: 636, height: 42))
        #expect(plan.actions.minX == 446)
    }

    @Test func aMarkWithNoWidthTakesNoRoom() {
        let plan = plan(width: 520, mark: .zero, actions: CGSize(width: 190, height: 28), title: text(250))
        #expect(plan.isBeside)
        #expect(plan.words.minX == 0)
        #expect(plan.words.width == 320)
        #expect(plan.detail == .zero)
    }
}
