public import CoreGraphics

/// Where a notice's mark, words, detail and buttons go. The buttons stand beside the words while the notice is shorter
/// so, the words keep their lines, every word fits and the words stand no taller than three buttons (words told to wrap
/// beside them take the detail along), while a title never breaks for one. They stand in the middle of everything
/// beside them, and a step line chooses where it breaks (`StepLines`). Without buttons the words stand beside the mark
/// while each fits on one line. Otherwise the buttons stand under the words: the words with their mark and the detail
/// each stand in the middle while every line stays whole, and take the whole width when they wrap. The mark stands on
/// the words' first line, and the detail starts under the mark as well as the words.
public struct NoticePlan: Equatable, Sendable {
    public let isBeside: Bool
    public let mark: CGRect
    public let words: CGRect
    public let detail: CGRect
    public let actions: CGRect
    public let size: CGSize

    /// - Parameters:
    ///   - mark: A mark with no width takes no room, nor the gap after it.
    ///   - actions: The buttons on one line. With no width there are none.
    ///   - actionsUnder: The buttons under the words, laid out across the whole width.
    ///   - words: The words' size at a width, or on one line for nil: a title, or a block that keeps its lines.
    ///   - mostWords: The same for the longest the words get once they change. The notice is arranged for these, so
    ///     nothing around the words moves then.
    ///   - detail: The detail's size likewise, under the words.
    ///   - markMiddle: Where the mark's middle goes beside the words' first line, from the words' top.
    ///   - wrapping: How words that would wrap beside the buttons give way to them.
    public init(
        width: CGFloat?, mark: CGSize, actions: CGSize, actionsUnder: CGSize, markGap: CGFloat, detailGap: CGFloat,
        actionsGap: CGFloat, actionsTop: CGFloat, words: (CGFloat?) -> CGSize,
        mostWords: ((CGFloat?) -> CGSize)? = nil, detail: ((CGFloat?) -> CGSize)?, markMiddle: CGFloat? = nil,
        wrapping: Wrapping = .keepsTheLines
    ) {
        let markRoom = mark.width > 0 ? mark.width + markGap : 0
        let hasActions = actions.width > 0
        let actionsRoom = hasActions ? actionsGap + actions.width : 0
        func most(_ width: CGFloat?) -> CGSize { mostWords?(width) ?? words(width) }
        let oneLine = Parts(words: most(nil), detail: detail?(nil))
        guard let width, width.isFinite else {
            let room = max(oneLine.words.width, oneLine.detail?.width ?? 0)
            self.init(
                arranged: oneLine, wordsWidth: room, beside: true, centered: false, room: room,
                width: markRoom + room + actionsRoom,
                mark: mark, markRoom: markRoom, actions: hasActions ? actions : .zero, gaps: (detailGap, actionsTop),
                firstLine: oneLine.words.height, markMiddle: markMiddle
            )
            return
        }
        let room = max(width - markRoom - actionsRoom, 0)
        let wholeRoom = max(width - markRoom, 0)
        let beside = Parts(words: most(room), detail: detail?(room))
        let under = Parts(words: most(wholeRoom), detail: detail?(wholeRoom))
        let wrapsBeside = wrapping == .besideTheButtons
        let isBeside = hasActions
            ? beside.fit(in: room) && (wrapsBeside || beside.words.height <= under.words.height)
                && beside.height(detailGap) <= 3 * actions.height
                && max(mark.height, beside.height(detailGap), actions.height)
                < max(mark.height, under.height(detailGap)) + actionsTop + actionsUnder.height
            : oneLine.fit(in: wholeRoom)
        let centered = !wrapsBeside && hasActions && !isBeside && oneLine.fit(in: wholeRoom)
        let parts = centered ? oneLine : isBeside ? beside : under
        let given = isBeside ? room : wholeRoom
        self.init(
            arranged: parts, wordsWidth: centered ? words(nil).width : given, beside: isBeside, centered: centered,
            room: given, width: width, mark: mark, markRoom: markRoom,
            actions: !hasActions ? .zero : isBeside ? actions : actionsUnder, gaps: (detailGap, actionsTop),
            firstLine: oneLine.words.height, markMiddle: markMiddle
        )
    }

    public enum Wrapping: Sendable {
        /// The words keep their lines, and the buttons go under them rather than make them wrap.
        case keepsTheLines
        /// The words wrap beside the buttons while the notice comes out shorter so, and keep to the leading edge.
        case besideTheButtons
    }

    private struct Parts {
        let words: CGSize
        let detail: CGSize?

        func fit(in room: CGFloat) -> Bool {
            words.width <= room && (detail?.width ?? 0) <= room
        }

        func height(_ detailGap: CGFloat) -> CGFloat {
            words.height + (detail.map { detailGap + $0.height } ?? 0)
        }
    }

    private init(
        arranged parts: Parts, wordsWidth: CGFloat, beside: Bool, centered: Bool, room: CGFloat, width: CGFloat,
        mark: CGSize, markRoom: CGFloat, actions: CGSize, gaps: (detail: CGFloat, actionsTop: CGFloat),
        firstLine: CGFloat, markMiddle: CGFloat?
    ) {
        let middle = markMiddle ?? firstLine / 2
        let wordsTop = max(mark.height / 2 - middle, 0)
        let markTop = wordsTop + middle - mark.height / 2
        let detailTop = max(wordsTop + parts.words.height, markTop + mark.height) + gaps.detail
        let stack = max(
            markTop + mark.height, parts.detail.map { detailTop + $0.height } ?? wordsTop + parts.words.height
        )
        let height = beside ? max(stack, actions.height) : stack
        let top = beside ? (height - stack) / 2 : 0
        let wordsX = centered ? (width - markRoom - wordsWidth) / 2 + markRoom : markRoom
        isBeside = beside
        self.mark = CGRect(origin: CGPoint(x: wordsX - markRoom, y: top + markTop), size: mark)
        words = CGRect(x: wordsX, y: top + wordsTop, width: wordsWidth, height: parts.words.height)
        detail = parts.detail.map {
            CGRect(
                x: centered ? (width - $0.width) / 2 : markRoom, y: top + detailTop,
                width: centered ? $0.width : room, height: $0.height
            )
        } ?? .zero
        if actions.width <= 0 {
            self.actions = .zero
            size = CGSize(width: width, height: height)
        } else if beside {
            self.actions = CGRect(
                origin: CGPoint(x: width - actions.width, y: (height - actions.height) / 2), size: actions
            )
            size = CGSize(width: width, height: height)
        } else {
            self.actions = CGRect(x: 0, y: height + gaps.actionsTop, width: width, height: actions.height)
            size = CGSize(width: width, height: height + gaps.actionsTop + actions.height)
        }
    }
}
