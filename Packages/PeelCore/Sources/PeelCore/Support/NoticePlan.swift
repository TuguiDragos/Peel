public import CoreGraphics

/// Where a notice's mark, words, detail and buttons go. With a detail, the buttons and the mark stand on the line of
/// the words while those keep their lines there, and the detail takes the whole width under them (for a detail that
/// stays clear of the buttons, only while it does; otherwise it stands with the words, as below). Otherwise the buttons
/// stand beside the words while the notice is shorter so, the words keep their lines, every word fits and the words
/// stand no taller than three buttons (words told to wrap beside them take the detail along), while a title never
/// breaks for one. Without buttons the words stand beside the mark while each fits on one line. Otherwise the buttons
/// stand under the words: the words with their mark and the detail each stand in the middle while every line stays
/// whole, and take the whole width when they wrap. The mark stands on the words' first line, and the detail starts
/// under the mark as well as the words.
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
    ///   - detail: The detail's size likewise, under the words.
    ///   - markMiddle: Where the mark's middle goes beside the words' first line, from the words' top.
    ///   - wrapping: How words that would wrap beside the buttons give way to them.
    ///   - detailClearsTheButtons: Whether the detail never runs under the buttons, as on Home's card.
    public init(
        width: CGFloat?, mark: CGSize, actions: CGSize, actionsUnder: CGSize, markGap: CGFloat, detailGap: CGFloat,
        actionsGap: CGFloat, actionsTop: CGFloat, words: (CGFloat?) -> CGSize, detail: ((CGFloat?) -> CGSize)?,
        markMiddle: CGFloat? = nil, wrapping: Wrapping = .keepsTheLines, detailClearsTheButtons: Bool = false
    ) {
        let markRoom = mark.width > 0 ? mark.width + markGap : 0
        let hasActions = actions.width > 0
        let actionsRoom = hasActions ? actionsGap + actions.width : 0
        let oneLine = Parts(words: words(nil), detail: detail?(nil))
        guard let width, width.isFinite else {
            let room = max(oneLine.words.width, oneLine.detail?.width ?? 0)
            self.init(
                arranged: oneLine, beside: true, centered: false, room: room, width: markRoom + room + actionsRoom,
                mark: mark, markRoom: markRoom, actions: hasActions ? actions : .zero, gaps: (detailGap, actionsTop),
                firstLine: oneLine.words.height, markMiddle: markMiddle
            )
            return
        }
        let room = max(width - markRoom - actionsRoom, 0)
        let wholeRoom = max(width - markRoom, 0)
        if hasActions, wrapping == .keepsTheLines, let detail {
            let title = words(room)
            if title.width <= room, title.height <= oneLine.words.height {
                let under = detail(wholeRoom)
                if !detailClearsTheButtons || under.width <= room {
                    self.init(
                        title: title, detail: under, width: width, mark: mark, markRoom: markRoom,
                        room: room, actions: actions, detailGap: detailGap, markMiddle: markMiddle
                    )
                    return
                }
            }
        }
        let beside = Parts(words: words(room), detail: detail?(room))
        let under = Parts(words: words(wholeRoom), detail: detail?(wholeRoom))
        let wrapsBeside = wrapping == .besideTheButtons
        let isBeside = hasActions
            ? beside.fit(in: room) && (wrapsBeside || beside.words.height <= under.words.height)
                && beside.height(detailGap) <= 3 * actions.height
                && max(mark.height, beside.height(detailGap), actions.height)
                < max(mark.height, under.height(detailGap)) + actionsTop + actionsUnder.height
            : oneLine.fit(in: wholeRoom)
        let centered = !wrapsBeside && hasActions && !isBeside && oneLine.fit(in: wholeRoom)
        let parts = centered ? oneLine : isBeside ? beside : under
        self.init(
            arranged: parts, beside: isBeside, centered: centered, room: isBeside ? room : wholeRoom, width: width,
            mark: mark, markRoom: markRoom, actions: !hasActions ? .zero : isBeside ? actions : actionsUnder,
            gaps: (detailGap, actionsTop), firstLine: oneLine.words.height, markMiddle: markMiddle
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

    /// The title, the mark and the buttons on one line, their middles on one axis, and the detail under them all.
    private init(
        title: CGSize, detail: CGSize, width: CGFloat, mark: CGSize, markRoom: CGFloat, room: CGFloat,
        actions: CGSize, detailGap: CGFloat, markMiddle: CGFloat?
    ) {
        let middle = markMiddle ?? title.height / 2
        let titleTop = max(0, mark.height / 2 - middle, actions.height / 2 - middle)
        let axis = titleTop + middle
        let line = max(titleTop + title.height, axis + mark.height / 2, axis + actions.height / 2)
        isBeside = true
        self.mark = CGRect(origin: CGPoint(x: 0, y: axis - mark.height / 2), size: mark)
        words = CGRect(x: markRoom, y: titleTop, width: room, height: title.height)
        self.detail = CGRect(x: markRoom, y: line + detailGap, width: width - markRoom, height: detail.height)
        self.actions = CGRect(origin: CGPoint(x: width - actions.width, y: axis - actions.height / 2), size: actions)
        size = CGSize(width: width, height: line + detailGap + detail.height)
    }

    private init(
        arranged parts: Parts, beside: Bool, centered: Bool, room: CGFloat, width: CGFloat, mark: CGSize,
        markRoom: CGFloat, actions: CGSize, gaps: (detail: CGFloat, actionsTop: CGFloat), firstLine: CGFloat,
        markMiddle: CGFloat?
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
        let wordsX = centered ? (width - markRoom - parts.words.width) / 2 + markRoom : markRoom
        isBeside = beside
        self.mark = CGRect(origin: CGPoint(x: wordsX - markRoom, y: top + markTop), size: mark)
        words = CGRect(
            x: wordsX, y: top + wordsTop, width: centered ? parts.words.width : room, height: parts.words.height
        )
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
