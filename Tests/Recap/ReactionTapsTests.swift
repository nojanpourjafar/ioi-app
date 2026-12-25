import IOIWire
import XCTest
@testable import IOIApp

private struct Refused: Error {}

@MainActor
final class ReactionTapsTests: XCTestCase {
    func testATapShowsAtOnceAndAFailureRollsItBack() async {
        let taps = ReactionTaps()
        var worked: Bool?
        let task = taps.send("sam-1", .fire) { throw Refused() } done: { worked = $0 }
        XCTAssertEqual(taps.shown("sam-1", saved: nil), .fire)
        await task.value
        XCTAssertNil(taps.shown("sam-1", saved: nil))
        XCTAssertEqual(worked, false)
        // Kept for a screen that was left and opened again.
        XCTAssertTrue(taps.failed)
        await taps.send("sam-1", .clap) {}.value
        XCTAssertFalse(taps.failed)
    }

    func testCallsRunInTapOrderAndTheLastTapShows() async {
        let taps = ReactionTaps()
        var sent: [Reaction] = []
        taps.send("sam-1", .fire) {
            await Task.yield()
            sent.append(.fire)
        } done: { _ in }
        let last = taps.send("sam-1", .clap) { sent.append(.clap) } done: { _ in }
        XCTAssertEqual(taps.shown("sam-1", saved: nil), .clap)
        await last.value
        XCTAssertEqual(sent, [.fire, .clap])
        XCTAssertEqual(taps.shown("sam-1", saved: .clap), .clap)
    }

    func testAnEarlierFailureLeavesTheLaterTapShowing() async {
        let taps = ReactionTaps()
        let first = taps.send("sam-1", .fire) { throw Refused() } done: { _ in }
        var release: CheckedContinuation<Void, Never>?
        let second = taps.send("sam-1", nil) { await withCheckedContinuation { release = $0 } } done: { _ in }
        await first.value
        XCTAssertNil(taps.shown("sam-1", saved: .strong))
        while release == nil { await Task.yield() }
        release?.resume()
        await second.value
        XCTAssertEqual(taps.shown("sam-1", saved: .strong), .strong)
    }
}
