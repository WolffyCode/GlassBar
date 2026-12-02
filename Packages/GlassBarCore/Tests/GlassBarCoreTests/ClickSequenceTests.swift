import XCTest
@testable import GlassBarCore

final class ClickSequenceTests: XCTestCase {
    @MainActor
    func testConcurrentClickIsRejectedWhileFirstIsSuspended() async throws {
        let sequence = ClickSequence()
        var events: [String] = []
        var resume: CheckedContinuation<Void, Never>?
        let first = Task { @MainActor in
            try await sequence.perform(move: { events.append("move") }, down: { events.append("down") }, up: { events.append("up") }) { phase in
                if phase == .beforeDown {
                    await withCheckedContinuation { resume = $0 }
                }
            }
        }
        while resume == nil { await Task.yield() }
        let second = try await sequence.perform(move: { XCTFail("overlap") }, down: {}, up: {}, pause: { _ in })
        XCTAssertFalse(second)
        XCTAssertEqual(events, ["move"])
        resume?.resume()
        let didClick = try await first.value
        XCTAssertTrue(didClick)
        XCTAssertEqual(events, ["move", "down", "up"])
    }

    @MainActor
    func testFailureAfterMouseDownAlwaysReleasesButton() async {
        let sequence = ClickSequence()
        var events: [String] = []
        do {
            _ = try await sequence.perform(move: {}, down: { events.append("down") }, up: { events.append("up") }) { phase in
                if phase == .beforeUp { throw CancellationError() }
            }
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(events, ["down", "up"])
        XCTAssertFalse(sequence.isRunning)
    }
}
