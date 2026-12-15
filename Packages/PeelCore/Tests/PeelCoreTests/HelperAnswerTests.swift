import Foundation
@testable import PeelCore
import PeelPrivileged
import Synchronization
import Testing

/// The helper's version question, under the selector Peel sends.
@objc private protocol VersionQuestion {
    @objc(protocolVersionWithReply:)
    func protocolVersion(withReply reply: @escaping (Int) -> Void)
}

private final class StandInHelper: NSObject, VersionQuestion, NSXPCListenerDelegate {
    /// What it answers to each question in turn, the last one again once the others are given.
    private let versions: Mutex<[Int?]>
    private let listener = NSXPCListener.anonymous()
    let handledAt = Mutex<UInt32?>(nil)
    let questions = Mutex(0)
    private let rejections: Record<Int>

    convenience init(answering version: Int?, rejectingFirst rejected: Int = 0) {
        self.init(answering: [version], rejectingFirst: rejected)
    }

    init(answering versions: [Int?], rejectingFirst rejected: Int = 0) {
        self.versions = Mutex(versions)
        rejections = Record(rejected)
        super.init()
        listener.delegate = self
        listener.resume()
    }

    /// Its first `rejected` connections require code no process has, so XPC turns their answers away, as it turns
    /// away an update's old helper once its program is gone.
    var connecting: @Sendable () -> NSXPCConnection? {
        let endpoint = listener.endpoint
        let rejections = rejections
        return {
            let connection = NSXPCConnection(listenerEndpoint: endpoint)
            if rejections.value.withLock({ left in
                defer { left = max(0, left - 1) }
                return left > 0
            }) {
                connection.setCodeSigningRequirement("identifier \"org.example.nobody\"")
            }
            return connection
        }
    }

    func stop() {
        listener.invalidate()
    }

    func protocolVersion(withReply reply: @escaping (Int) -> Void) {
        handledAt.withLock { $0 = qos_class_self().rawValue }
        questions.withLock { $0 += 1 }
        let version = versions.withLock { $0.count > 1 ? $0.removeFirst() : $0.first ?? nil }
        if let version { reply(version) }
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: (any VersionQuestion).self)
        connection.exportedObject = self
        connection.resume()
        return true
    }
}

private final class Record<Value: Sendable>: Sendable {
    let value: Mutex<Value>

    init(_ value: Value) {
        self.value = Mutex(value)
    }
}

struct HelperAnswerTests {
    /// As long as a request waits, so only what the stand-in answers decides, however busy the suite keeps the Mac.
    private static let anyWait = PrivilegedHelper.requestWait

    @Test func theHelperAnswersARequestBeforeTheAppStopsWaitingForIt() {
        #expect(HelperRequest.timeToMove + 30 <= PrivilegedHelper.requestWait)
    }

    @Test func theTimerThatEndsAWaitForTheHelperNeverWaitsBehindWorkOfLowerQuality() {
        #expect(PrivilegedHelper.timers.label == DispatchQueue.global(qos: .userInitiated).label)
    }

    @Test func aHelperThatNeverAnswersIsNotAnsweringOnceItsOwnWaitEnds() async {
        let helper = StandInHelper(answering: nil)
        defer { helper.stop() }
        let connecting = helper.connecting

        let question = await timedWhereItRuns { await PrivilegedHelper.isResponding(connecting: connecting) }

        #expect(!question.value)
        #expect(question.took < .seconds(PrivilegedHelper.requestWait))
    }

    @Test func theHelperOfThisVersionIsAnswering() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion)
        defer { helper.stop() }

        #expect(await PrivilegedHelper.isResponding(connecting: helper.connecting, waitingAtMost: Self.anyWait))
    }

    @Test func aHelperAnUpdateLeftRunningGivesWayToTheOneOfThisVersion() async {
        let helper = StandInHelper(answering: [HelperIdentity.protocolVersion - 1, HelperIdentity.protocolVersion])
        defer { helper.stop() }
        let watched = Record<[pid_t]>([])
        let lookedUp = Record(0)

        let answering = await PrivilegedHelper.isResponding(
            connecting: helper.connecting, waitingAtMost: Self.anyWait,
            runningHelper: { _, _ in
                lookedUp.value.withLock { $0 += 1 }
                return nil
            },
            untilEnded: { process, _ in
                watched.value.withLock { $0.append(process) }
                return true
            }
        )

        #expect(answering)
        #expect(watched.value.withLock { $0 } == [getpid()])
        #expect(lookedUp.value.withLock { $0 } == 0)
    }

    @Test func aHelperWhoseAnswerIsTurnedAwayGivesWayToTheOneOfThisVersion() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion, rejectingFirst: 1)
        defer { helper.stop() }
        let before = Date.now
        let askedAt = Record<[Date]>([])
        let watched = Record<[pid_t]>([])

        let answering = await PrivilegedHelper.isResponding(
            connecting: helper.connecting, waitingAtMost: Self.anyWait,
            runningHelper: { asked, _ in
                askedAt.value.withLock { $0.append(asked) }
                return getpid()
            },
            untilEnded: { process, _ in
                watched.value.withLock { $0.append(process) }
                return true
            }
        )

        #expect(answering)
        #expect(helper.questions.withLock { $0 } == 2)
        #expect(watched.value.withLock { $0 } == [getpid()])
        #expect(askedAt.value.withLock { $0 }.allSatisfy { $0 >= before && $0 <= .now })
        #expect(askedAt.value.withLock { $0.count } == 1)
    }

    @Test func aHelperTurnedAwayIsAskedAgainAtOnceWhenNoProcessRunsIt() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion, rejectingFirst: 1)
        defer { helper.stop() }
        let watched = Record<[pid_t]>([])

        let answering = await PrivilegedHelper.isResponding(
            connecting: helper.connecting, waitingAtMost: Self.anyWait,
            runningHelper: { _, _ in nil },
            untilEnded: { process, _ in
                watched.value.withLock { $0.append(process) }
                return true
            }
        )

        #expect(answering)
        #expect(helper.questions.withLock { $0 } == 2)
        #expect(watched.value.withLock { $0 }.isEmpty)
    }

    @Test func aHelperTurnedAwayWhoseProcessKeepsRunningIsNotAnswering() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion, rejectingFirst: 1)
        defer { helper.stop() }

        let answering = await PrivilegedHelper.isResponding(
            connecting: helper.connecting, waitingAtMost: Self.anyWait,
            runningHelper: { _, _ in getpid() },
            untilEnded: { _, _ in false }
        )

        #expect(!answering)
        #expect(helper.questions.withLock { $0 } == 1)
    }

    @Test func aHelperOfAnotherVersionIsAskedOnceMoreOnceItsProcessEnds() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion - 1)
        defer { helper.stop() }

        let answering = await PrivilegedHelper.isResponding(
            connecting: helper.connecting, waitingAtMost: Self.anyWait, untilEnded: { _, _ in true }
        )

        #expect(!answering)
        #expect(helper.questions.withLock { $0 } == 2)
    }

    @Test func aHelperOfAnotherVersionWhoseProcessKeepsRunningIsNotAnswering() async {
        let helper = StandInHelper(answering: [HelperIdentity.protocolVersion - 1, HelperIdentity.protocolVersion])
        defer { helper.stop() }

        let answering = await PrivilegedHelper.isResponding(
            connecting: helper.connecting, waitingAtMost: Self.anyWait, untilEnded: { _, _ in false }
        )

        #expect(!answering)
        #expect(helper.questions.withLock { $0 } == 1)
    }

    @Test func onlyTheProcessThatRanTheHelperBeforePeelAskedCanHaveAnswered() {
        let asked = Date(timeIntervalSince1970: 1_000_000)
        let running = Launchctl.Answer.details(Launchctl.JobDetails(path: "(submitted by smd.92)", pid: 5236))
        let stopped = Launchctl.Answer.details(Launchctl.JobDetails(path: "(submitted by smd.92)"))

        #expect(PrivilegedHelper.process(in: running, startedBefore: asked) { _ in asked - 60 } == 5236)
        #expect(PrivilegedHelper.process(in: running, startedBefore: asked) { _ in asked + 1 } == nil)
        #expect(PrivilegedHelper.process(in: running, startedBefore: asked) { _ in nil } == nil)
        #expect(PrivilegedHelper.process(in: stopped, startedBefore: asked) { _ in asked - 60 } == nil)
        #expect(PrivilegedHelper.process(in: .gone, startedBefore: asked) { _ in asked - 60 } == nil)
        #expect(PrivilegedHelper.process(in: .unreadable, startedBefore: asked) { _ in asked - 60 } == nil)
    }

    @Test func withNoConnectionThereIsNoAnswer() async {
        #expect(await !PrivilegedHelper.isResponding(connecting: { nil }))
    }

    @Test func aRequestIsNeverSentToAHelperThatDoesNotAnswer() async {
        let helper = StandInHelper(answering: nil)
        defer { helper.stop() }
        let connecting = helper.connecting
        let sent = Record(false)

        let request = await timedWhereItRuns {
            await PrivilegedHelper.request(
                connecting: connecting, fallback: "unanswered", refused: "refused", approval: { Data() }
            ) { _, _, finish in
                sent.value.withLock { $0 = true }
                finish("answered")
            }
        }

        #expect(request.value == "unanswered")
        #expect(!sent.value.withLock { $0 })
        #expect(request.took < .seconds(PrivilegedHelper.requestWait))
    }

    @Test func aHelperThatWasNeverAskedIsNotSaidToBeMovingAnything() async throws {
        let helper = StandInHelper(answering: nil)
        defer { helper.stop() }
        let directory = try TemporaryDirectory()
        let file = try directory.file("item")

        let moved = await PrivilegedHelper.moveToTrash([file], connecting: helper.connecting, answerWait: 0.2)

        #expect(moved.request == .notSent)
        #expect(moved.result.failures.map(\.reason) == [.failed(PrivilegedHelper.unavailable)])
        #expect(file.isThere)
    }

    @Test func aPutBackOfMoreThanOneRequestHoldsIsRefusedForEveryItemAndAsksTheHelperNothing() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion)
        defer { helper.stop() }
        let items = (0...HelperRequest.maximumItems).map { index in
            TrashedItem(
                originalURL: URL(filePath: "/Library/Application Support/org.example.item\(index)"),
                trashedURL: URL(filePath: "/Users/Shared/.Trash/org.example.item\(index)"), date: .now
            )
        }

        let reply = await PrivilegedHelper.restore(items, connecting: helper.connecting, answerWait: Self.anyWait)
        let answers = reply.left

        #expect(answers == items.map { _ in HelperRefusal.tooManyItems.rawValue })
        #expect(helper.questions.withLock { $0 } == 0)
    }

    @Test func anUnansweredPutBackCountsAsBackOnlyWhatStandsInItsPlaceAgain() throws {
        let directory = try TemporaryDirectory()
        let back = try directory.file("org.example.back", contents: Data("back".utf8))
        let inTheTrash = try directory.file("org.example.waiting", contents: Data("waiting".utf8))
        let wentBack = TrashedItem(
            originalURL: back, trashedURL: directory.url.appending(path: "org.example.back 2"), date: .now,
            identity: .init(ofItemAt: back)
        )
        let stayed = TrashedItem(
            originalURL: directory.url.appending(path: "org.example.waiting place"), trashedURL: inTheTrash, date: .now,
            identity: .init(ofItemAt: inTheTrash)
        )

        let unanswered = PrivilegedHelper.putBack([wentBack, stayed], left: nil)
        let answered = PrivilegedHelper.putBack([wentBack, stayed], left: [:])

        #expect(unanswered.request == .unanswered)
        #expect(unanswered.left == [nil, PrivilegedHelper.saidNothing])
        #expect(answered.request == .answered)
        #expect(answered.left == [nil, nil])
    }

    @Test func aPutBackTheHelperWasNeverAskedForSaysItIsNotAnswering() async {
        let helper = StandInHelper(answering: nil)
        defer { helper.stop() }
        let item = TrashedItem(
            originalURL: URL(filePath: "/Library/Application Support/org.example.item"),
            trashedURL: URL(filePath: "/Users/Shared/.Trash/org.example.item"), date: .now
        )

        let reply = await PrivilegedHelper.restore([item], connecting: helper.connecting, answerWait: 0.2)

        #expect(reply.request == .notSent)
        #expect(reply.left == [PrivilegedHelper.unavailable])
    }

    @Test func aRequestIsSentToTheHelperOfThisVersion() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion)
        defer { helper.stop() }

        let answer = await PrivilegedHelper.request(
            connecting: helper.connecting, answerWait: Self.anyWait, fallback: "unanswered", refused: "refused",
            approval: { Data() }
        ) { _, _, finish in
            finish("answered")
        }

        #expect(answer == "answered")
    }

    @Test func aRequestCarriesTheApprovalAskedForOnceTheHelperAnswers() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion)
        defer { helper.stop() }
        let approval = Data(repeating: 7, count: 32)

        let carried = await PrivilegedHelper.request(
            connecting: helper.connecting, answerWait: Self.anyWait, fallback: Data(), refused: Data(),
            approval: { approval }
        ) { _, carried, finish in
            finish(carried)
        }

        #expect(carried == approval)
    }

    @Test func nothingIsSentWithoutAnApproval() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion)
        defer { helper.stop() }
        let sent = Record(false)

        let answer = await PrivilegedHelper.request(
            connecting: helper.connecting, answerWait: Self.anyWait, fallback: "unanswered", refused: "refused",
            approval: { nil }
        ) { _, _, finish in
            sent.value.withLock { $0 = true }
            finish("answered")
        }

        #expect(answer == "refused")
        #expect(!sent.value.withLock { $0 })
    }

    @Test func nobodyIsAskedForAnApprovalWhenTheHelperDoesNotAnswer() async {
        let helper = StandInHelper(answering: nil)
        defer { helper.stop() }
        let asked = Record(false)

        let answer = await PrivilegedHelper.request(
            connecting: helper.connecting, answerWait: 0.2, fallback: "unanswered", refused: "refused",
            approval: {
                asked.value.withLock { $0 = true }
                return Data()
            }
        ) { _, _, finish in
            finish("answered")
        }

        #expect(answer == "unanswered")
        #expect(!asked.value.withLock { $0 })
    }

    @Test func theHelperIsAskedAtTheQualityOfItsWaitWhateverTheTaskThatAsks() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion)
        defer { helper.stop() }
        let connecting = helper.connecting
        let sentAt = Record<UInt32?>(nil)

        _ = await Task.detached(priority: .background) {
            await PrivilegedHelper.request(
                connecting: connecting, answerWait: Self.anyWait, fallback: false, refused: false, approval: { Data() }
            ) { _, _, finish in
                sentAt.value.withLock { $0 = qos_class_self().rawValue }
                finish(true)
            }
        }.value

        #expect((helper.handledAt.withLock { $0 } ?? 0) >= QOS_CLASS_USER_INITIATED.rawValue)
        #expect((sentAt.value.withLock { $0 } ?? 0) >= QOS_CLASS_USER_INITIATED.rawValue)
    }

    @Test func aHelperTurnedAwayIsWaitedForAtTheQualityOfItsWaitWhateverTheTaskThatAsks() async {
        let helper = StandInHelper(answering: HelperIdentity.protocolVersion, rejectingFirst: 1)
        defer { helper.stop() }
        let connecting = helper.connecting
        let lookedUpAt = Record<UInt32?>(nil)
        let watchedAt = Record<UInt32?>(nil)

        let answering = await Task.detached(priority: .background) {
            await PrivilegedHelper.isResponding(
                connecting: connecting, waitingAtMost: Self.anyWait,
                runningHelper: { _, _ in
                    lookedUpAt.value.withLock { $0 = qos_class_self().rawValue }
                    return getpid()
                },
                untilEnded: { _, _ in
                    watchedAt.value.withLock { $0 = qos_class_self().rawValue }
                    return true
                }
            )
        }.value

        #expect(answering)
        #expect((lookedUpAt.value.withLock { $0 } ?? 0) >= QOS_CLASS_USER_INITIATED.rawValue)
        #expect((watchedAt.value.withLock { $0 } ?? 0) >= QOS_CLASS_USER_INITIATED.rawValue)
    }
}
