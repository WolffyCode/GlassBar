import XCTest
@testable import GlassBarCore

final class MoveQueueTests: XCTestCase {
    private let wechat = ItemKey(bundleID: "com.tencent.xinWeChat", slot: 0)
    private let qq = ItemKey(bundleID: "com.tencent.qq", slot: 0)
    private let magnet = ItemKey(bundleID: "com.crowdcafe.windowmagnet", slot: 0)

    func testRequestsRunOneAtATimeInTheOrderTheyWereMade() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        XCTAssertEqual(queue.startNext()?.key, wechat)
        XCTAssertNil(queue.startNext(), "a second move must wait for the first")
        XCTAssertEqual(queue.pendingMove(for: wechat), PendingMove(collapsed: true, phase: .moving))
        XCTAssertEqual(queue.pendingMove(for: qq), PendingMove(collapsed: true, phase: .queued))
        queue.finishRunning(interrupted: false)
        XCTAssertEqual(queue.startNext()?.key, qq)
        queue.finishRunning(interrupted: false)
        XCTAssertTrue(queue.isIdle)
    }

    func testAskingForWhereTheItemAlreadyIsDoesNothing() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: true)
        XCTAssertTrue(queue.isIdle)
    }

    func testTogglingAWaitingItemBackWithdrawsItsRequest() {
        var queue = MoveQueue()
        queue.request(magnet, collapsed: true, isCollapsedNow: false)
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        queue.request(wechat, collapsed: false, isCollapsedNow: false)
        XCTAssertNil(queue.pendingMove(for: wechat))
    }

    func testANewDirectionForAWaitingItemKeepsItsPlace() {
        var queue = MoveQueue()
        queue.request(magnet, collapsed: true, isCollapsedNow: nil)
        queue.request(wechat, collapsed: true, isCollapsedNow: nil)
        queue.request(qq, collapsed: true, isCollapsedNow: nil)
        queue.request(magnet, collapsed: false, isCollapsedNow: nil)
        XCTAssertEqual(queue.startNext(), MoveRequest(key: magnet, collapsed: false))
    }

    func testReversingARunningMoveQueuesTheWayBackAndRepeatingItIsIgnored() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        XCTAssertFalse(queue.hasWaiting)
        queue.request(wechat, collapsed: false, isCollapsedNow: false)
        XCTAssertEqual(queue.pendingMove(for: wechat), PendingMove(collapsed: false, phase: .queued))
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        XCTAssertFalse(queue.hasWaiting, "back to where the running move goes")
    }

    func testAnInterruptedMoveIsTriedOnceMoreBeforeTheOthers() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        XCTAssertTrue(queue.finishRunning(interrupted: true))
        XCTAssertEqual(queue.startNext(), MoveRequest(key: wechat, collapsed: true, attempt: 2))
        XCTAssertFalse(queue.finishRunning(interrupted: true), "the second interruption ends it")
        XCTAssertEqual(queue.startNext()?.key, qq)
    }

    func testAnInterruptedMoveIsNotRepeatedOverANewerRequest() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        queue.request(wechat, collapsed: false, isCollapsedNow: false)
        XCTAssertFalse(queue.finishRunning(interrupted: true))
        XCTAssertEqual(queue.startNext(), MoveRequest(key: wechat, collapsed: false))
    }

    func testProgressNamesTheRunningMoveAndCountsTheOnesBehindIt() {
        var queue = MoveQueue()
        XCTAssertNil(queue.progress)
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        queue.request(magnet, collapsed: false, isCollapsedNow: true)
        XCTAssertEqual(queue.progress, MoveProgress(current: MoveRequest(key: wechat, collapsed: true), isRunning: false,
                                                    queuedBehind: 2, cancellableCount: 3),
                       "before the series starts, the first request is next and can still be withdrawn")
        _ = queue.startNext()
        XCTAssertEqual(queue.progress, MoveProgress(current: MoveRequest(key: wechat, collapsed: true), isRunning: true,
                                                    queuedBehind: 2, cancellableCount: 2))
        queue.finishRunning(interrupted: false)
        _ = queue.startNext()
        queue.finishRunning(interrupted: false)
        _ = queue.startNext()
        queue.finishRunning(interrupted: false)
        XCTAssertNil(queue.progress)
    }

    func testTheProgressSummarySaysWhatMovesWhereAndHowManyWait() {
        let request = MoveRequest(key: wechat, collapsed: true)
        let alone = MoveProgress(current: request, isRunning: true, queuedBehind: 0, cancellableCount: 0)
        XCTAssertEqual(alone.summary(appName: "微信", destination: "收起到面板"), "正在移动「微信」→ 收起到面板")
        let followed = MoveProgress(current: request, isRunning: true, queuedBehind: 2, cancellableCount: 2)
        XCTAssertEqual(followed.summary(appName: "微信", destination: "收起到面板"), "正在移动「微信」→ 收起到面板 · 还有 2 个排队")
        let waiting = MoveProgress(current: request, isRunning: false, queuedBehind: 1, cancellableCount: 2)
        XCTAssertEqual(waiting.summary(appName: "微信", destination: "收起到面板"), "等待移动「微信」→ 收起到面板 · 还有 1 个排队")
        let again = MoveProgress(current: MoveRequest(key: wechat, collapsed: true, attempt: 2), isRunning: false,
                                 queuedBehind: 0, cancellableCount: 0)
        XCTAssertEqual(again.summary(appName: "微信", destination: "收起到面板"), "正在移动「微信」→ 收起到面板",
                       "between two attempts the move is still under way")
    }

    func testCancellingTheQueueKeepsTheMoveThatWasInterrupted() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        queue.finishRunning(interrupted: true)
        queue.removeNeverStarted()
        XCTAssertEqual(queue.progress, MoveProgress(current: MoveRequest(key: wechat, collapsed: true, attempt: 2),
                                                    isRunning: false, queuedBehind: 0, cancellableCount: 0))
        XCTAssertNil(queue.pendingMove(for: qq))
    }

    func testCancellingTheQueueLeavesTheRunningMove() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        queue.removeNeverStarted()
        XCTAssertEqual(queue.pendingMove(for: wechat), PendingMove(collapsed: true, phase: .moving))
        XCTAssertNil(queue.pendingMove(for: qq))
    }

    func testRemovingWaitingRequestsLeavesTheRunningOne() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        queue.removeWaiting()
        XCTAssertFalse(queue.hasWaiting)
        XCTAssertFalse(queue.isIdle)
        queue.finishRunning(interrupted: false)
        XCTAssertTrue(queue.isIdle)
    }
}

final class PlacedMoveQueueTests: XCTestCase {
    private let wechat = ItemKey(bundleID: "com.tencent.xinWeChat", slot: 0)
    private let qq = ItemKey(bundleID: "com.tencent.qq", slot: 0)
    private let magnet = ItemKey(bundleID: "com.crowdcafe.windowmagnet", slot: 0)

    func testAPlaceInTheSameGroupIsAMoveToo() {
        var queue = MoveQueue()
        let placement = MovePlacement(collapsed: false, anchor: .before(qq))
        queue.request(wechat, placement: placement, isCollapsedNow: false)
        XCTAssertEqual(queue.pendingMove(for: wechat), PendingMove(placement: placement, phase: .queued))
        XCTAssertEqual(queue.startNext()?.placement, placement)
    }

    func testALaterRequestReplacesTheWaitingOneAndKeepsItsTurn() {
        var queue = MoveQueue()
        queue.request(wechat, placement: MovePlacement(collapsed: true, anchor: .end), isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        let later = MovePlacement(collapsed: true, anchor: .before(magnet))
        queue.request(wechat, placement: later, isCollapsedNow: false)
        XCTAssertEqual(queue.startNext(), MoveRequest(key: wechat, placement: later))
    }

    func testTheEndOfTheItemsOwnGroupIsAParticularPlace() {
        var queue = MoveQueue()
        let hiddenEnd = MovePlacement(collapsed: true, anchor: .end)
        queue.request(wechat, placement: hiddenEnd, isCollapsedNow: true)
        let shownStart = MovePlacement(collapsed: false, anchor: .start)
        queue.request(qq, placement: shownStart, isCollapsedNow: false)
        XCTAssertEqual(queue.pendingRequests.map(\.placement), [hiddenEnd, shownStart])
    }

    func testAskingToWithdrawAWaitingReorderLeavesTheItemInItsGroup() {
        var queue = MoveQueue()
        let placement = MovePlacement(collapsed: true, anchor: .before(magnet))
        queue.request(wechat, placement: placement, isCollapsedNow: true)
        let state = ItemManagementState(isCollapsed: true, activity: .moving, pendingMove: queue.pendingMove(for: wechat))
        guard let withdrawal = state.withdrawalPlacement else { return XCTFail("a waiting move can be withdrawn") }
        queue.request(wechat, placement: withdrawal, isCollapsedNow: true)
        XCTAssertTrue(queue.isIdle)
    }

    func testOnlyAWaitingMoveWithAKnownGroupCanBeWithdrawn() {
        let running = PendingMove(collapsed: true, phase: .moving)
        XCTAssertNil(ItemManagementState(isCollapsed: false, activity: .moving, pendingMove: running).withdrawalPlacement)
        let queued = PendingMove(collapsed: true, phase: .queued)
        XCTAssertNil(ItemManagementState(isCollapsed: nil, activity: .moving, pendingMove: queued).withdrawalPlacement)
        XCTAssertNil(ItemManagementState(isCollapsed: false, activity: .idle).withdrawalPlacement)
    }

    func testAnInterruptedMoveKeepsItsPlaceForTheNextAttempt() {
        var queue = MoveQueue()
        let placement = MovePlacement(collapsed: true, anchor: .before(magnet))
        queue.request(wechat, placement: placement, isCollapsedNow: false)
        _ = queue.startNext()
        queue.finishRunning(interrupted: true)
        XCTAssertEqual(queue.startNext(), MoveRequest(key: wechat, placement: placement, attempt: 2))
    }

    func testPendingRequestsListTheRunningOneFirst() {
        var queue = MoveQueue()
        queue.request(wechat, collapsed: true, isCollapsedNow: false)
        queue.request(qq, collapsed: true, isCollapsedNow: false)
        _ = queue.startNext()
        XCTAssertEqual(queue.pendingRequests.map(\.key), [wechat, qq])
    }
}
