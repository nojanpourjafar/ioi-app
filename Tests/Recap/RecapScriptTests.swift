import IOIWire
import XCTest
@testable import IOIApp

/// Expected values are worked out by hand from design/STYLE.md, "Recap".
final class RecapScriptTests: XCTestCase {
    func testOneApproach() throws {
        let script = try RecapDays.script(RecapDays.one)
        // 1.6 intro + 1.8 x 1.5 beat, 1.2 pull-back, then the 2.8 minimum hold.
        XCTAssertEqual(script.pull, 4.3, accuracy: 1e-9)
        XCTAssertEqual(script.total, 8.3, accuracy: 1e-9)
        XCTAssertEqual(script.summary, "Recap: 1 IOI, 1 approach, 4 points.")
        // The mark lands after 0.5 s of travel; the flood takes 0.35 s from there.
        XCTAssertNil(script.frame(at: 2.1).flood)
        XCTAssertEqual(try XCTUnwrap(script.frame(at: 2.45).flood).radius, 900, accuracy: 1e-6)
        func clock(_ t: Double) -> RecapText? {
            for case .text(let text) in script.frame(at: t).items where text.string.contains(":") { return text }
            return nil
        }
        XCTAssertEqual(clock(1.9)?.tabular, true)
        XCTAssertEqual(clock(2.2)?.tabular, false)
        let end = script.frame(at: script.total)
        XCTAssertEqual(end.flood?.ink, .accent)
        XCTAssertEqual(texts(end.flood?.items),
                       ["IOI", "sam.k · Thu 24 Dec", "1", "approach", "1 IOI · 4 points", "04", "16", "04"])
    }

    func testOneIOIEndsOnInkAndNeverMentionsApproaches() throws {
        let script = try RecapDays.script(RecapDays.oneQuiet)
        XCTAssertEqual(script.total, 8.0, accuracy: 1e-9)
        XCTAssertEqual(script.summary, "Recap: 1 IOI, 1 point.")
        let end = try XCTUnwrap(script.frame(at: script.total).flood)
        XCTAssertEqual(end.ink, .ink)
        XCTAssertEqual(texts(end.items), ["IOI", "sam.k · Thu 24 Dec", "1", "IOI", "1 point", "04", "16", "04"])
    }

    func testThreeEntries() throws {
        let script = try RecapDays.script(RecapDays.three)
        assertClose(script.beats.map(\.start), [1.6, 3.4, 6.1], accuracy: 1e-9)
        XCTAssertEqual(script.beats.map(\.lineY), [470, 560, 560])
        XCTAssertEqual(script.total, 12.8, accuracy: 1e-9)
        XCTAssertEqual(script.summary, "Recap: 3 IOIs, 2 approaches, 9 points.")
        // Consecutive approaches stay lit: no flashing.
        XCTAssertEqual(script.frame(at: 6.15).flood?.radius, 900)
        // Buttons start 0.4 s after the card settles at 10.0 and take 0.25 s.
        XCTAssertEqual(script.actionsOpacity(at: 10.4), 0, accuracy: 1e-9)
        XCTAssertEqual(script.actionsOpacity(at: 10.65), 1, accuracy: 1e-9)
    }

    func testTenEntries() throws {
        let script = try RecapDays.script(RecapDays.ten)
        // A second for each IOI and 1.5 for each approach: the film gets longer, not faster.
        XCTAssertEqual(script.pull, 13.6, accuracy: 1e-9)
        XCTAssertEqual(script.total, 17.6, accuracy: 1e-9)
        XCTAssertEqual(script.summary, "Recap: 10 IOIs, 4 approaches, 22 points.")
        // 196 + (hour - 12) x 14.4, then each pushed at least 20 past the one before.
        assertClose(RecapScript.spread(script.beats),
                       [83.2, 106, 139.6, 159.6, 182.08, 217.6, 237.6, 257.6, 277.6, 308.8], accuracy: 1e-9)
        // The second beat was added late.
        let late = script.frame(at: script.beats[1].land + 0.35)
        XCTAssertTrue(texts(late.items).contains("IOI, added late"))
        XCTAssertTrue(marks(late.items).contains { $0.dotted && $0.diameter > 90 })
    }

    func testTheLightIsNeverLeftWithoutWords() throws {
        let script = try RecapDays.script(RecapDays.three)
        for t in stride(from: script.pull, through: script.settled, by: 1.0 / 30) {
            let lit = try XCTUnwrap(script.frame(at: t).flood).items
            let strongest = lit.compactMap { item -> Double? in
                if case .text(let text) = item, text.size >= 28 { text.opacity } else { nil }
            }
            XCTAssertGreaterThan(strongest.max() ?? 0, 0.2, "at \(t)")
        }
    }

    func testTheClockWaitsForTheLineToMoveOutOfItsWay() throws {
        let script = try RecapDays.script(RecapDays.quiet)
        let beat = script.beats[1]
        func clock(_ t: Double) -> Double? {
            for case .text(let text) in script.frame(at: t).items where text.string.contains(":") { return text.opacity }
            return nil
        }
        XCTAssertEqual(try XCTUnwrap(clock(beat.start + beat.travel * 0.4)), 0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(clock(beat.land)), 1, accuracy: 1e-9)
    }

    func testTheLastClockIsGoneBeforeTheFigureIsSolid() throws {
        let script = try RecapDays.script(RecapDays.one)
        let lit = try XCTUnwrap(script.frame(at: script.pull + 0.31).flood).items
        XCTAssertFalse(texts(lit).contains("18:40"))
        XCTAssertTrue(texts(lit).contains("1"))
    }

    func testAMarkAMinuteEarlierDoesNotSitInsideTheBigOne() throws {
        let script = try RecapDays.script([("18:40", false, false), ("18:41", false, false)])
        // On the line at y 250; the other marks in the frame are along the bottom or are the ripple.
        let at = marks(script.frame(at: script.beats[1].land + 0.8).items).filter { $0.y == 250 }
        assertClose(at.map(\.diameter), [96], accuracy: 1e-3)
    }

    func testQuietDay() throws {
        let script = try RecapDays.script(RecapDays.quiet)
        XCTAssertEqual(script.total, 11, accuracy: 1e-9)
        XCTAssertEqual(script.summary, "Recap: 3 IOIs, 3 points.")
        for t in stride(from: 0, through: script.total, by: 0.1) {
            let frame = script.frame(at: t)
            XCTAssertNotEqual(frame.flood?.ink, .accent, "at \(t)")
            XCTAssertFalse(texts(frame.items + (frame.flood?.items ?? [])).contains { $0.contains("approach") })
        }
    }

    func testReduceMotionSnapsAndCrossFades() throws {
        let script = try RecapDays.script(RecapDays.three)
        let first = script.frame(at: 1.7, reduceMotion: true)
        XCTAssertEqual(first.opacity, 0.5, accuracy: 1e-9)
        // Full size at once, and no ripple.
        assertClose(marks(first.items).map(\.diameter).filter { $0 > 14 }, [96], accuracy: 1e-3)
        // No cross-fade between consecutive approaches.
        XCTAssertEqual(script.frame(at: 6.15, reduceMotion: true).opacity, 1)
    }

    func testExportNeverHasAPlaceForASelfie() throws {
        let script = try RecapDays.script(RecapDays.three)
        var playerHasOne = false
        for t in stride(from: 0, through: script.total, by: 0.05) {
            let exported = script.frame(at: t, exporting: true)
            XCTAssertFalse(hasSelfie(exported), "at \(t)")
            playerHasOne = playerHasOne || hasSelfie(script.frame(at: t))
        }
        XCTAssertTrue(playerHasOne)
    }

    func testCanvasStaysAboveTheButtons() {
        // A tall phone: full width, 44 down.
        let tall = RecapScript.layout(width: 393, height: 852, top: 44, foot: 96)
        XCTAssertEqual(tall.scale, 1, accuracy: 1e-9)
        XCTAssertEqual(tall.top, 44)
        // iPhone SE with both rows of buttons: the card shrinks and its last line clears them.
        let small = RecapScript.layout(width: 375, height: 667, top: 44, foot: 164)
        XCTAssertEqual(small.top, 0)
        XCTAssertEqual(small.scale, 503.0 / 645, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(645 * small.scale, 667 - 164 + 1e-9)
        XCTAssertEqual(small.left, (375 - 393 * small.scale) / 2, accuracy: 1e-9)
        // The exported file.
        XCTAssertEqual(RecapScript.layout(width: 1080, height: 1920, top: 0, foot: 0).scale,
                       1920.0 / 699, accuracy: 1e-9)
    }

    func testEntriesEitherSideOfTheDayBoundary() throws {
        // 04:00 opens the day; 00:30 and 03:59 close it.
        let day: [RecapDays.Sample] = [("03:59", false, false), ("00:30", false, false),
                                       ("04:00", false, false), ("23:59", false, false)]
        let script = try RecapDays.script(day)
        XCTAssertEqual(script.beats.map(\.id), ["2", "3", "1", "0"])
        let clocks = script.beats.map { beat in
            texts(script.frame(at: beat.land + 0.3).items).first { $0.contains(":") }
        }
        XCTAssertEqual(clocks, ["04:00", "23:59", "00:30", "03:59"])
    }

    func testEntriesSecondsApartStayCountable() throws {
        let entries = (0..<10).map {
            RecapEntry(id: "\($0)", occurredAt: 20811 * 86400 + 64_800 + $0,
                       utcOffset: 0, approached: false, late: false)
        }
        let script = try XCTUnwrap(RecapScript(entries: entries, date: "Thu 24 Dec", name: "sam.k"))
        XCTAssertEqual(script.total, 15.6, accuracy: 1e-9)
        let x = RecapScript.spread(script.beats)
        XCTAssertTrue(zip(x, x.dropFirst()).allSatisfy { $1 - $0 >= 20 - 1e-9 })
    }

    /// Phone and watch each allow ten a day, so an offline day can arrive with more.
    func testMoreThanADaysLimitStaysOnTheLine() throws {
        let script = try RecapDays.script(RecapDays.ten + RecapDays.ten)
        let x = RecapScript.spread(script.beats)
        // 23.2 is 04:00 itself.
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(x.first), 23)
        XCTAssertLessThanOrEqual(try XCTUnwrap(x.last), 369)
    }

    func testNothingToPlay() {
        XCTAssertNil(RecapScript(entries: [], date: "Thu 24 Dec", name: "sam.k"))
    }

    func testBuildsFromSharedEntries() throws {
        // Thu 24 Dec 2026, 18:40 at UTC+1, logged 11 minutes later.
        let at = 1_798_134_000
        let shared = SharedIOI(id: IOIID(raw: "a"), occurredAt: at, loggedAt: at + 660,
                               utcOffset: 3600, approached: true, posted: false)
        let script = try XCTUnwrap(RecapScript(entries: [shared], day: 20811, name: "sam.k"))
        XCTAssertEqual(script.date, "Thu 24 Dec")
        XCTAssertEqual(script.beats[0].hour, 14 + 40.0 / 60, accuracy: 1e-9)
        XCTAssertTrue(script.beats[0].late)
        XCTAssertTrue(script.beats[0].approached)
    }

    func testTheLineAboutIOIIsInTheFileAndNotInTheApp() throws {
        let week = try XCTUnwrap(RecapScript(week: 20801, date: "d", name: "n", mine: [
            RecapDated(day: 20801, entry: RecapEntry(id: "a", occurredAt: 20801 * 86400 + 43_200, utcOffset: 0,
                                                     approached: true, late: false)),
        ]))
        for script in [try RecapDays.script(RecapDays.oneQuiet), try RecapDays.script(RecapDays.three), week] {
            for reduceMotion in [false, true] {
                for t in stride(from: 0, through: script.total, by: 0.1) {
                    let shown = script.frame(at: t, reduceMotion: reduceMotion)
                    XCTAssertFalse(texts(shown.items + (shown.flood?.items ?? [])).contains(RecapScript.about))
                    // Only the end card carries it.
                    let file = script.frame(at: t, exporting: true, reduceMotion: reduceMotion)
                    if t < script.pull {
                        XCTAssertFalse(texts(file.items + (file.flood?.items ?? [])).contains(RecapScript.about))
                    }
                }
                let end = script.frame(at: script.total, exporting: true, reduceMotion: reduceMotion)
                XCTAssertTrue(texts(end.flood?.items).contains(RecapScript.about))
            }
        }
    }

    private func texts(_ items: [RecapItem]?) -> [String] {
        (items ?? []).compactMap { if case .text(let text) = $0 { text.string } else { nil } }
    }

    private func marks(_ items: [RecapItem]) -> [RecapMark] {
        items.compactMap { if case .mark(let mark) = $0 { mark } else { nil } }
    }

    private func hasSelfie(_ frame: RecapFrame) -> Bool {
        (frame.items + (frame.flood?.items ?? [])).contains { if case .selfie = $0 { true } else { false } }
    }
}

private func assertClose(_ a: [Double], _ b: [Double], accuracy: Double,
                            file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}

/// The sample days of design/recap.html.
enum RecapDays {
    typealias Sample = (time: String, approached: Bool, late: Bool)

    static let one: [Sample] = [("18:40", true, false)]
    static let oneQuiet: [Sample] = [("12:05", false, false)]
    static let three: [Sample] = [("12:05", false, false), ("18:40", true, false), ("21:14", true, false)]
    static let ten: [Sample] = [
        ("08:10", false, false), ("09:45", false, true), ("12:05", true, false), ("13:20", false, false),
        ("15:02", false, false), ("17:30", true, false), ("18:40", true, false), ("19:05", false, false),
        ("21:14", false, false), ("23:50", true, false),
    ]
    static let quiet: [Sample] = [("12:05", false, false), ("15:30", false, false), ("21:14", false, false)]

    static func script(_ samples: [Sample]) throws -> RecapScript {
        let entries = samples.enumerated().map { index, sample in
            let parts = sample.time.split(separator: ":").map { Int($0)! }
            return RecapEntry(id: "\(index)", occurredAt: 20811 * 86400 + parts[0] * 3600 + parts[1] * 60,
                              utcOffset: 0, approached: sample.approached, late: sample.late)
        }
        return try XCTUnwrap(RecapScript(entries: entries, date: "Thu 24 Dec", name: "sam.k"))
    }
}
